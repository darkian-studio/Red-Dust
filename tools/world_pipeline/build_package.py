#!/usr/bin/env python3
"""Build the Red Dust Harare world-tile package (schema 1.0.0).

Input: deterministic clipped OSM snapshot (clip_source.py output) +
pinned SRTM .hgt.gz tile(s). Output: world_data/harare_slice_v1/ (see
docs/world-data/SCHEMA.md). Left-hand traffic is structural: lane
offsets are derived from travel direction, see SCHEMA.md section 4.
"""
import argparse, copy, gzip, hashlib, json, math, re, struct, sys
from pathlib import Path

from shapely.geometry import LineString, MultiLineString, Polygon, MultiPolygon, box
from shapely.ops import orient
from shapely.geometry import GeometryCollection

HERE = Path(__file__).resolve().parent

def r3(x):
    v = round(float(x), 3)
    return 0.0 if v == 0 else v

def pt(p):
    return [r3(p[0]), r3(p[1])]

def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()

def dump_json(obj) -> bytes:
    return (json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False) + "\n").encode()

# ---------------------------------------------------------------- CRS
class CRS:
    def __init__(self, cfg):
        from pyproj import Transformer
        self.cfg = cfg
        bb = cfg["slice"]["bbox_wgs84"]
        self.to_proj = Transformer.from_crs(cfg["crs"]["source"], cfg["crs"]["projected"], always_xy=True)
        self.from_proj = Transformer.from_crs(cfg["crs"]["projected"], cfg["crs"]["source"], always_xy=True)
        e0, n0 = self.to_proj.transform(bb["west"], bb["south"])
        e1, n1 = self.to_proj.transform(bb["east"], bb["north"])
        # NE corner easting at the north latitude differs slightly; use span maxima.
        e_ne, _ = self.to_proj.transform(bb["east"], bb["south"])
        _, n_nw = self.to_proj.transform(bb["west"], bb["north"])
        self.E0, self.N0 = e0, n0
        self.W = max(e1, e_ne) - e0
        self.H = max(n1, n_nw) - n0
        ts = cfg["tile_size_m"]
        self.Wp = math.ceil(self.W / ts) * ts
        self.Hp = math.ceil(self.H / ts) * ts
        self.origin_lonlat = [bb["west"], bb["south"]]
        self.origin_utm = [r3(e0), r3(n0)]

    def to_local(self, lon, lat):
        e, n = self.to_proj.transform(lon, lat)
        return (e - self.E0, n - self.N0)

    def to_lonlat(self, x, y):
        lon, lat = self.from_proj.transform(self.E0 + x, self.N0 + y)
        return (lon, lat)

# ---------------------------------------------------------------- terrain
class HGTGrid:
    """SRTM .hgt.gz: int16 big-endian, row 0 = north edge, 1-arcsecond grid (or n x n in tests)."""
    def __init__(self, name, west, south, east, north, values, n):
        self.name, self.west, self.south, self.east, self.north = name, west, south, east, north
        self.values, self.n = values, n

    @classmethod
    def load(cls, path: Path, name, west, south, east, north):
        raw = gzip.open(path, "rb").read()
        n = int(math.isqrt(len(raw) // 2))
        if n * n * 2 != len(raw):
            raise ValueError(f"{path}: unexpected HGT size {len(raw)}")
        vals = struct.unpack(f">{n*n}h", raw)
        return cls(name, west, south, east, north, vals, n)

    def sample(self, lon, lat):
        # Bilinear; any no-data corner (-32768) -> None (documented, no substitution)
        fx = (lon - self.west) / (self.east - self.west) * (self.n - 1)
        fy = (self.north - lat) / (self.north - self.south) * (self.n - 1)
        if fx < -1e-9 or fy < -1e-9 or fx > self.n - 1 + 1e-9 or fy > self.n - 1 + 1e-9:
            return None
        fx = min(max(fx, 0.0), self.n - 1); fy = min(max(fy, 0.0), self.n - 1)
        x0, y0 = int(math.floor(fx)), int(math.floor(fy))
        x1, y1 = min(x0 + 1, self.n - 1), min(y0 + 1, self.n - 1)
        tx, ty = fx - x0, fy - y0
        def v(r, c): return self.values[r * self.n + c]
        a, b, c, d = v(y0, x0), v(y0, x1), v(y1, x0), v(y1, x1)
        terms = [(a, (1 - tx) * (1 - ty)), (b, tx * (1 - ty)), (c, (1 - tx) * ty), (d, tx * ty)]
        if any(val == -32768 and w > 0 for val, w in terms):
            return None
        return sum(val * w for val, w in terms)

class TerrainSampler:
    def __init__(self, crs: CRS, grids):
        self.crs, self.grids = crs, grids
    def sample_lonlat(self, lon, lat):
        for g in self.grids:
            if g.west <= lon <= g.east and g.south <= lat <= g.north:
                return g.sample(lon, lat)
        return None
    def sample_local(self, x, y):
        lon, lat = self.crs.to_lonlat(x, y)
        return self.sample_lonlat(lon, lat)

def load_sampler(cfg, crs: CRS, hgt_dir: Path) -> TerrainSampler:
    grids = []
    for t in cfg["sources"]["elevation"]["tiles"]:
        p = hgt_dir / f"{t['name']}.hgt.gz"
        if not p.exists():
            raise FileNotFoundError(f"pinned elevation tile missing: {p} (see build_harare.sh)")
        digest = sha256_file(p)
        if digest != t["sha256"]:
            raise ValueError(f"elevation {t['name']} SHA-256 mismatch: got {digest}, pinned {t['sha256']}")
        cov = t["coverage_wgs84"]
        grids.append(HGTGrid.load(p, t["name"], cov["west"], cov["south"], cov["east"], cov["north"]))
    return TerrainSampler(crs, grids)

# ---------------------------------------------------------------- geometry helpers
def offset_polyline(points, offset, closed=False):
    """Offset by signed distance along left normal (EN plane, CCW).
    Per-vertex direction = normalized bisector of adjacent segments."""
    n = len(points)
    if n == 0: return []
    out = []
    for i, (x, y) in enumerate(points):
        if closed:
            px, py = points[i - 1]; nx, ny = points[(i + 1) % n]
        elif i == 0:
            px, py = points[0]; nx, ny = points[1]
        elif i == n - 1:
            px, py = points[n - 2]; nx, ny = points[n - 1]
        else:
            px, py = points[i - 1]; nx, ny = points[i + 1]
        dx, dy = nx - px, ny - py
        L = math.hypot(dx, dy)
        if L == 0:
            out.append((x, y)); continue
        dx, dy = dx / L, dy / L
        # left normal in EN plane
        out.append((x + offset * (-dy), y + offset * dx))
    return out

def bezier(p0, p3, d0, d1, samples=9):
    dist = math.hypot(p3[0] - p0[0], p3[1] - p0[1])
    c = 0.35 * dist
    p1 = (p0[0] + d0[0] * c, p0[1] + d0[1] * c)
    p2 = (p3[0] - d1[0] * c, p3[1] - d1[1] * c)
    pts = []
    for i in range(samples):
        t = i / (samples - 1)
        mt = 1 - t
        x = mt**3 * p0[0] + 3 * mt**2 * t * p1[0] + 3 * mt * t**2 * p2[0] + t**3 * p3[0]
        y = mt**3 * p0[1] + 3 * mt**2 * t * p1[1] + 3 * mt * t**2 * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts

def unit(p, q):
    dx, dy = q[0] - p[0], q[1] - p[1]
    L = math.hypot(dx, dy)
    return (dx / L, dy / L) if L else (0.0, 0.0)

def poly_len(points):
    return sum(math.hypot(points[i+1][0]-points[i][0], points[i+1][1]-points[i][1]) for i in range(len(points)-1))

def level_of(tags):
    try: layer = int(tags.get("layer", "0"))
    except ValueError: layer = 0
    if tags.get("tunnel") in ("yes", "true", "1") or tags.get("building") == "tunnel":
        return layer if layer else -1
    if tags.get("bridge") in ("yes", "true", "1", "viaduct") or tags.get("covered") == "yes":
        return layer if layer else 1
    return layer

def level_token(level):
    return str(level).replace("-", "m")

def parse_float(s):
    if s is None: return None
    m = re.match(r"^\s*(-?\d+(?:\.\d+)?)", str(s))
    return float(m.group(1)) if m else None

def parse_int(s):
    if s is None: return None
    m = re.match(r"^\s*(\d+)", str(s))
    return int(m.group(1)) if m else None

# ---------------------------------------------------------------- core build
def build_package(cfg, snapshot, sampler: TerrainSampler, outdir: Path):
    outdir = Path(outdir)
    crs = CRS(cfg)
    ts = cfg["tile_size_m"]
    stats = {"excluded_access": 0, "excluded_non_drivable_way": 0, "missing_node_gap_runs": 0,
             "turn_restriction_via_way_unresolved": 0, "building_invalid_dropped": 0,
             "building_repaired_buffer0": 0, "building_clipped": 0, "building_missing_nodes": 0,
             "one_way_segments": 0, "two_way_segments": 0, "uturn_connectors_excluded": 0,
             "restriction_forbidden_connectors": 0, "roundabout_entry_exit_direct_excluded": 0,
             "roundabout_segments": 0}
    applied_restrictions = []

    nodes = {}       # osm id -> (lon, lat, tags)
    for entry in snapshot["nodes"]:
        nodes[entry[0]] = (entry[1], entry[2], entry[3] if len(entry) > 3 else {})
    ways = {w["id"]: w for w in snapshot["ways"]}
    relations = snapshot.get("relations", [])

    local = {}
    for nid, (lon, lat, _t) in nodes.items():
        local[nid] = crs.to_local(lon, lat)
    coord_to_ref = {}
    for nid, (x, y) in local.items():
        coord_to_ref.setdefault((round(x, 3), round(y, 3)), nid)

    clip_box = box(0, 0, crs.W, crs.H)

    def clip_parts(points_xy):
        if len(points_xy) < 2: return []
        line = LineString(points_xy)
        if line.length == 0: return []
        inter = line.intersection(clip_box)
        out = []
        geoms = []
        if isinstance(inter, LineString): geoms = [inter]
        elif isinstance(inter, (MultiLineString, GeometryCollection)):
            geoms = [g for g in inter.geoms if isinstance(g, LineString)]
        for g in geoms:
            coords = list(g.coords)
            if len(coords) >= 2:
                out.append([(c[0], c[1]) for c in coords])
        return out

    def refs_for_part(way_id, coords_xy):
        pts = []
        for (x, y) in coords_xy:
            ref = coord_to_ref.get((round(x, 3), round(y, 3)))
            if ref is None:
                ref = f"w{way_id}:{x:.3f}:{y:.3f}"
            pts.append((ref, x, y))
        return pts

    # ----- road parts
    drivable = set(cfg["drivable_highways"])
    parts = []  # {way_id, tags, level, way_sign, points:[(ref,x,y)]}
    for w in snapshot["ways"]:
        tags = w["tags"]; hw = tags.get("highway")
        if hw is None: continue
        base = hw[:-5] if hw.endswith("_link") else hw
        if hw not in drivable and base not in drivable:
            stats["excluded_non_drivable_way"] += 1
            continue
        if tags.get("access") == "no" or tags.get("motor_vehicle") == "no":
            stats["excluded_access"] += 1
            continue
        level = level_of(tags)
        # runs of consecutive present nodes
        runs, cur = [], []
        for ref in w["nodes"]:
            if ref in local:
                cur.append(ref)
            else:
                if cur: runs.append(cur); cur = []
                stats["missing_node_gap_runs"] += 1
        if cur: runs.append(cur)
        for run in runs:
            if len(run) < 2: continue
            run_index = {ref: i for i, ref in enumerate(run)}
            for coords in clip_parts([local[r] for r in run]):
                pts = refs_for_part(w["id"], coords)
                matched = [(run_index[r], r) for (r, _x, _y) in pts if isinstance(r, int) and r in run_index]
                sign = 1
                if len(matched) >= 2 and matched[-1][0] < matched[0][0]:
                    sign = -1
                parts.append({"way_id": w["id"], "tags": tags, "level": level,
                              "way_sign": sign, "points": pts})
    parts.sort(key=lambda p: (p["way_id"], p["points"][0][2], p["points"][0][1]))

    # ----- graph nodes & segment splitting
    part_ref_count = {}
    for p in parts:
        seen = set()
        for (ref, _x, _y) in p["points"]:
            if isinstance(ref, int) and (ref, p["level"]) not in seen:
                part_ref_count[(ref, p["level"])] = part_ref_count.get((ref, p["level"]), 0) + 1
                seen.add((ref, p["level"]))

    graph_nodes = {}  # (ref, level) -> record
    def graph_node(ref, level, x, y):
        key = (ref, level)
        if key in graph_nodes: return graph_nodes[key]
        if isinstance(ref, int):
            nid = f"n{ref}" + (f"_l{level_token(level)}" if level != 0 else "")
            lonlat = list(nodes[ref][:2]) if ref in nodes else list(crs.to_lonlat(x, y))
            rec = {"id": nid, "osm_node_id": ref, "position_local": pt((x, y)),
                   "lonlat": [round(lonlat[0], 7), round(lonlat[1], 7)], "level": level,
                   "source_ref": str(ref)}
        else:
            h = hashlib.sha256(f"{ref}|{level}".encode()).hexdigest()[:12]
            lon, lat = crs.to_lonlat(x, y)
            rec = {"id": f"b{h}", "osm_node_id": None, "position_local": pt((x, y)),
                   "lonlat": [round(lon, 7), round(lat, 7)], "level": level, "source_ref": ref}
        graph_nodes[key] = rec
        return rec

    segments = []  # internal records
    defaults = cfg["road_defaults"]
    for p in parts:
        pts = p["points"]; level = p["level"]
        split_idx = [0]
        for i in range(1, len(pts) - 1):
            ref = pts[i][0]
            if isinstance(ref, int) and part_ref_count.get((ref, level), 0) >= 2:
                split_idx.append(i)
        split_idx.append(len(pts) - 1)
        for a, b in zip(split_idx, split_idx[1:]):
            sub = pts[a:b+1]
            if len(sub) < 2: continue
            coords = [(x, y) for (_r, x, y) in sub]
            if poly_len(coords) < 0.01: continue
            closed = (sub[0][0] == sub[-1][0] and len(sub) > 2)
            start = graph_node(sub[0][0], level, sub[0][1], sub[0][2])
            end = graph_node(sub[-1][0], level, sub[-1][1], sub[-1][2])
            segments.append({"way_id": p["way_id"], "tags": p["tags"], "level": level,
                             "way_sign": p["way_sign"], "coords": coords,
                             "start": start, "end": end, "closed": closed})

    # ----- lanes
    lanes = []
    lane_by_id = {}
    seg_records = []
    for seg in segments:
        tags = seg["tags"]; hw_raw = tags.get("highway", "")
        base = hw_raw[:-5] if hw_raw.endswith("_link") else hw_raw
        dflt = defaults.get(base, defaults.get("unclassified"))
        width_src = parse_float(tags.get("width"))
        lanes_src = parse_int(tags.get("lanes"))
        prov_w = prov_l = None
        if width_src and lanes_src:
            width, nlanes = width_src, lanes_src; prov_w, prov_l = "source", "source"
        elif width_src:
            width = width_src; nlanes = max(1, round(width / 3.4)); prov_w, prov_l = "source", "inferred_from_width"
        elif lanes_src:
            nlanes = lanes_src; width = nlanes * 3.4; prov_w, prov_l = "default_lane_width", "source"
        else:
            width, nlanes = dflt["width_m"], dflt["lanes"]; prov_w, prov_l = "class_default", "class_default"
        width = min(max(width, 2.5), 25.0); nlanes = min(max(nlanes, 1), 8)

        ow = (tags.get("oneway") or "").strip().lower()
        is_roundabout = tags.get("junction") == "roundabout"
        ambiguous = False
        if ow in ("yes", "true", "1"):
            oneway, travel_sign = "forward" if seg["way_sign"] > 0 else "reverse", seg["way_sign"]
            prov_ow = "source"
        elif ow == "-1":
            oneway, travel_sign = ("reverse" if seg["way_sign"] > 0 else "forward"), -seg["way_sign"]
            prov_ow = "source"
        elif is_roundabout:
            oneway, travel_sign = ("forward" if seg["way_sign"] > 0 else "reverse"), seg["way_sign"]
            prov_ow = "inferred_roundabout_direction"
        else:
            oneway, travel_sign = "none", 0; prov_ow = "source"
        stats["one_way_segments" if oneway != "none" else "two_way_segments"] += 1
        if is_roundabout: stats["roundabout_segments"] += 1

        if oneway != "none":
            groups = [(travel_sign, nlanes)]
        else:
            if nlanes < 2: nlanes = 2
            nf = (nlanes + 1) // 2; nr = nlanes - nf
            if nlanes % 2 == 1: ambiguous = True
            groups = [(1, nf), (-1, nr)]
        total = sum(n for _s, n in groups)
        lane_w = width / total
        seg_id = f"s{seg['way_id']}_{seg['start']['id']}_{seg['end']['id']}"
        rec = {"id": seg_id, "source_way_ids": [seg["way_id"]],
               "road_class": base, "source_highway": hw_raw, "name": tags.get("name"),
               "oneway": oneway, "oneway_relative_to_canonical": oneway,
               "width_m": r3(width), "lanes_total": total,
               "speed_limit_kmh": parse_int(tags.get("maxspeed")),
               "access": tags.get("access"), "level": seg["level"],
               "surface": tags.get("surface"), "is_roundabout": is_roundabout,
               "geometry_local": [pt(c) for c in seg["coords"]],
               "start_node": seg["start"]["id"], "end_node": seg["end"]["id"],
               "width_provenance": prov_w, "lanes_provenance": prov_l,
               "oneway_provenance": prov_ow, "ambiguous_lanes": ambiguous,
               "tags_subset": {k: tags[k] for k in sorted(tags) if k in
                               ("name", "ref", "oneway", "lanes", "width", "maxspeed",
                                "layer", "bridge", "tunnel", "junction", "sidewalk",
                                "sidewalk:left", "sidewalk:right")}}
        seg_records.append(rec)
        seg_lane_groups = []
        for (tsign, count) in groups:
            group = []
            for idx in range(count):
                # index 0 = leftmost in travel direction.
                # Forward traveller's left = canonical left (+); reverse traveller's left = canonical right (-).
                if tsign > 0:
                    offset = width / 2 - lane_w / 2 - idx * lane_w if oneway == "none" else width / 2 - lane_w / 2 - idx * lane_w
                else:
                    offset = -(width / 2 - lane_w / 2 - idx * lane_w) if oneway == "none" else -(width / 2 - lane_w / 2 - idx * lane_w)
                geom = offset_polyline(seg["coords"], offset, closed=seg["closed"])
                lid = f"{seg_id}/{'F' if tsign > 0 else 'R'}{idx}"
                lane = {"id": lid, "segment_id": seg_id, "source_way_id": seg["way_id"],
                        "direction": "forward" if tsign > 0 else "reverse",
                        "travel_sign": tsign, "lane_index": idx,
                        "offset_m": r3(offset), "width_m": r3(lane_w),
                        "geometry_local": [pt(c) for c in geom],
                        "start_node": seg["end"]["id"] if tsign < 0 else seg["start"]["id"],
                        "end_node": seg["start"]["id"] if tsign < 0 else seg["end"]["id"],
                        "left_lane_id": None, "right_lane_id": None,
                        "predecessors": [], "successors": [],
                        "centre_lane": (abs(offset) < 1e-9 and oneway == "none"),
                        "is_roundabout": is_roundabout}
                lanes.append(lane); lane_by_id[lid] = lane; group.append(lane)
            seg_lane_groups.append(group)
        for group in seg_lane_groups:
            for i, lane in enumerate(group):
                # left neighbour = index-1 (closer to left edge); right = index+1
                lane["left_lane_id"] = group[i-1]["id"] if i > 0 else None
                lane["right_lane_id"] = group[i+1]["id"] if i + 1 < len(group) else None
        rec["_group_lanes"] = seg_lane_groups

    seg_by_id = {r["id"]: r for r in seg_records}

    # ----- turn restrictions
    forbid = {}; only_map = {}
    for rel in relations:
        t = rel["tags"]
        if t.get("type") != "restriction": continue
        frm = [m["ref"] for m in rel["members"] if m["type"] == "w" and m["role"] == "from"]
        to = [m["ref"] for m in rel["members"] if m["type"] == "w" and m["role"] == "to"]
        via_n = [m["ref"] for m in rel["members"] if m["type"] == "n" and m["role"] == "via"]
        via_w = [m["ref"] for m in rel["members"] if m["type"] == "w" and m["role"] == "via"]
        if via_w and not via_n:
            stats["turn_restriction_via_way_unresolved"] += 1; continue
        if not (frm and to and via_n): continue
        restr = t.get("restriction", "")
        for fw in frm:
            for tw in to:
                if restr.startswith("only_"):
                    only_map.setdefault((via_n[0], fw), set()).add((tw, rel["id"]))
                elif restr.startswith("no_"):
                    forbid[(via_n[0], fw, tw)] = (rel["id"], restr)
    only_by_from = only_map

    # ----- connectors
    incoming = {}; outgoing = {}
    for lane in lanes:
        incoming.setdefault(lane["end_node"], []).append(lane)
        outgoing.setdefault(lane["start_node"], []).append(lane)
    node_by_id = {rec["id"]: rec for rec in graph_nodes.values()}
    connectors = []
    def travel_geom(lane):
        g = [(c[0], c[1]) for c in lane["geometry_local"]]
        return g if lane["direction"] == "forward" else list(reversed(g))

    seen_forbidden = set()
    def add_connector(node, li, lo, kind):
        g_in = travel_geom(li)
        g_out = travel_geom(lo)
        d0 = unit(g_in[-2], g_in[-1]); d1 = unit(g_out[0], g_out[1])
        pts = bezier(g_in[-1], g_out[0], d0, d1, samples=9)
        cid = f"c{len(connectors):06d}"
        conn = {"id": cid, "node_id": node["id"], "from_lane": li["id"], "to_lane": lo["id"],
                "from_segment": li["segment_id"], "to_segment": lo["segment_id"],
                "kind": kind, "geometry_local": [pt(c) for c in pts],
                "length_m": r3(poly_len(pts))}
        connectors.append(conn)
        li["successors"].append(lo["id"]); lo["predecessors"].append(li["id"])
        return conn

    for node_id in sorted(incoming):
        if node_id not in outgoing: continue
        node = node_by_id[node_id]
        via_osm = node.get("osm_node_id")
        for li in sorted(incoming[node_id], key=lambda l: l["id"]):
            for lo in sorted(outgoing[node_id], key=lambda l: l["id"]):
                if li["segment_id"] == lo["segment_id"]:
                    stats["uturn_connectors_excluded"] += 1; continue
                fw, tw = li["source_way_id"], lo["source_way_id"]
                if via_osm is not None and (via_osm, fw, tw) in forbid:
                    stats["restriction_forbidden_connectors"] += 1
                    rid, restr = forbid[(via_osm, fw, tw)]
                    key = (rid, via_osm, fw, tw)
                    if key not in seen_forbidden:
                        seen_forbidden.add(key)
                        applied_restrictions.append({"relation_id": rid, "restriction": restr,
                            "effect": "forbidden", "via_osm_node": via_osm, "from_way": fw, "to_way": tw})
                    continue
                if via_osm is not None and (via_osm, fw) in only_by_from and tw not in {t for (t, _r) in only_by_from[(via_osm, fw)]}:
                    stats["restriction_forbidden_connectors"] += 1
                    continue
                ring_in = seg_by_id[li["segment_id"]]["is_roundabout"]
                ring_out = seg_by_id[lo["segment_id"]]["is_roundabout"]
                # entry->exit at a ring node (both non-ring but node has ring segments) forbidden:
                node_has_ring = any(seg_by_id[l["segment_id"]]["is_roundabout"]
                                      for l in incoming[node_id] + outgoing[node_id])
                if node_has_ring and not ring_in and not ring_out:
                    stats["roundabout_entry_exit_direct_excluded"] += 1; continue
                if ring_in and ring_out: kind = "ring"
                elif ring_out and not ring_in: kind = "roundabout_entry"
                elif ring_in and not ring_out: kind = "roundabout_exit"
                else:
                    gi = travel_geom(li); go = travel_geom(lo)
                    d0 = unit(gi[-2], gi[-1]); d1 = unit(go[0], go[1])
                    cross = d0[0]*d1[1] - d0[1]*d1[0]
                    dot = d0[0]*d1[0] + d0[1]*d1[1]
                    ang = math.degrees(math.acos(max(-1, min(1, dot))))
                    kind = "straight" if ang < 25 else ("left" if cross > 0 else "right")
                add_connector(node, li, lo, kind)
    for lane in lanes:
        lane["successors"] = sorted(set(lane["successors"]))
        lane["predecessors"] = sorted(set(lane["predecessors"]))
    applied_restrictions = sorted(applied_restrictions,
        key=lambda r: (r["relation_id"], r["from_way"], r["to_way"]))
    # only_* applied records (allowed pairs actually emitted)
    for (via, fw), tos in sorted(only_by_from.items()):
        for (tw, rid) in sorted(tos):
            applied_restrictions.append({"effect": "only_allow", "via_osm_node": via,
                                         "from_way": fw, "to_way": tw, "relation_id": rid,
                                         "restriction": "only_*"})

    # ----- pedestrian (mapped only in v1)
    pedestrian = []
    def add_ped_line(kind, coords, prov, source_id):
        for j, coords_part in enumerate(clip_parts(coords)):
            pedestrian.append({"id": f"ped:{source_id}#{j}", "kind": kind,
                               "provenance": prov, "source_id": source_id,
                               "geometry_local": [pt(c) for c in coords_part]})
    for w in snapshot["ways"]:
        tags = w["tags"]; hw = tags.get("highway")
        if hw not in ("sidewalk", "crossing"): continue
        coords = [local[r] for r in w["nodes"] if r in local]
        add_ped_line("sidewalk" if hw == "sidewalk" else "crossing", coords, "mapped_way", w["id"])
    for nid, (lon, lat, tags) in nodes.items():
        if tags.get("highway") == "crossing" and nid in local:
            x, y = local[nid]
            if 0 <= x <= crs.W and 0 <= y <= crs.H:
                pedestrian.append({"id": f"ped:node{nid}", "kind": "crossing",
                                   "provenance": "mapped_node", "source_id": nid,
                                   "geometry_local": [pt((x, y))], "point_local": pt((x, y))})
    for rec in seg_records:
        t = rec["tags_subset"]
        sw = t.get("sidewalk")
        sides = []
        if sw in ("both", "yes", "separate"): sides = ["left", "right"] if sw != "separate" else []
        if t.get("sidewalk:left") in ("yes", "both"): sides.append("left")
        if t.get("sidewalk:right") in ("yes", "both"): sides.append("right")
        coords = [(c[0], c[1]) for c in rec["geometry_local"]]
        for side in sides:
            off = (rec["width_m"] / 2 + 1.0) * (1 if side == "left" else -1)
            geom = offset_polyline(coords, off)
            pedestrian.append({"id": f"ped:{rec['id']}:sidewalk_{side}", "kind": "sidewalk",
                               "provenance": "mapped_sidewalk_tag", "source_segment": rec["id"],
                               "geometry_local": [pt(c) for c in geom]})
    pedestrian.sort(key=lambda p: p["id"])

    # ----- buildings
    def way_coords(way_id):
        w = ways.get(way_id)
        if not w: return None
        pts = []
        for ref in w["nodes"]:
            if ref not in local: return None
            pts.append(local[ref])
        return pts

    def assemble_ring(way_ids):
        seqs = []
        for wid in way_ids:
            c = way_coords(wid)
            if c and len(c) >= 2: seqs.append(c)
        if not seqs: return None
        ring = list(seqs[0]); rest = seqs[1:]
        while rest:
            end = ring[-1]; joined = False
            for i, s in enumerate(rest):
                if (round(s[0][0],3), round(s[0][1],3)) == (round(end[0],3), round(end[1],3)):
                    ring.extend(s[1:]); rest.pop(i); joined = True; break
                if (round(s[-1][0],3), round(s[-1][1],3)) == (round(end[0],3), round(end[1],3)):
                    ring.extend(list(reversed(s))[1:]); rest.pop(i); joined = True; break
            if not joined:
                # close if endpoints near; else fail deterministically
                if math.hypot(ring[-1][0]-seqs[0][0][0], ring[-1][1]-seqs[0][0][1]) < 0.01:
                    break
                return None
        return ring

    def height_for(tags):
        h = parse_float(tags.get("height"))
        if h and h > 0: return r3(h), "source_height", "high"
        lv = parse_float(tags.get("building:levels"))
        if lv and lv > 0: return r3(lv * cfg["building_height"]["metres_per_level"]), "levels_estimate", "medium"
        cls = tags.get("building", "default")
        table = cfg["building_height"]["typology_fallback_m"]
        return r3(table.get(cls, table["default"])), "typology_estimate", "low"

    buildings = []
    bld_sources = []
    for w in snapshot["ways"]:
        if "building" in w["tags"]:
            bld_sources.append(("way", w["id"], w["tags"], [w["id"]]))
    for rel in relations:
        if rel["tags"].get("type") == "multipolygon" and "building" in rel["tags"]:
            way_members = [m["ref"] for m in rel["members"] if m["type"] == "w"]
            bld_sources.append(("rel", rel["id"], rel["tags"], way_members))
    rel_member_ways = {mid for (typ, _i, _t, members) in bld_sources if typ == "rel" for mid in members}

    def emit_building(source_type, source_id, tags, polygon, extra_ids):
        nonlocal_poly = polygon
        inter = nonlocal_poly.intersection(clip_box)
        if inter.is_empty: return
        clipped = inter.area < nonlocal_poly.area - 0.01
        if clipped: stats["building_clipped"] += 1
        polys = []
        if isinstance(inter, Polygon): polys = [inter]
        elif isinstance(inter, MultiPolygon): polys = list(inter.geoms)
        elif isinstance(inter, GeometryCollection):
            polys = [g for g in inter.geoms if isinstance(g, (Polygon, MultiPolygon))]
            flat = []
            for g in polys:
                flat.extend(list(g.geoms) if isinstance(g, MultiPolygon) else [g])
            polys = flat
        for pi, poly in enumerate(polys):
            if poly.area <= 0: continue
            poly = orient(poly, sign=1.0)
            height, prov, conf = height_for(tags)
            centroid = (poly.centroid.x, poly.centroid.y)
            elev = sampler.sample_local(centroid[0], centroid[1])
            bid = f"bld:{source_type}:{source_id}" + (f"#p{pi}" if len(polys) > 1 else "")
            buildings.append({
                "id": bid, "source_type": source_type, "source_ids": extra_ids,
                "building_class": tags.get("building"),
                "footprint_local": [pt(c) for c in poly.exterior.coords],
                "holes_local": [[pt(c) for c in ring.coords] for ring in poly.interiors],
                "area_m2": r3(poly.area), "centroid_local": pt(centroid),
                "base_elevation_m": (r3(elev) if elev is not None else None),
                "height_m": height, "height_provenance": prov, "height_confidence": conf,
                "levels_source": parse_float(tags.get("building:levels")),
                "clipped": clipped,
                "source_tags": {k: tags[k] for k in sorted(tags) if k in
                                ("building", "building:levels", "height", "roof:height",
                                 "min_height", "name", "building:part")}
            })

    for (stype, sid, tags, members) in bld_sources:
        if stype == "way":
            if sid in rel_member_ways: continue
            coords = way_coords(sid)
            if not coords or len(coords) < 4:
                stats["building_missing_nodes"] += 1; continue
            poly = Polygon(coords)
        else:
            outers = [m["ref"] for m in next(r for r in relations if r["id"] == sid)["members"]
                      if m["type"] == "w" and m["role"] in ("outer", "", "inner") and m["role"] != "inner"]
            inners = [m["ref"] for m in next(r for r in relations if r["id"] == sid)["members"]
                      if m["type"] == "w" and m["role"] == "inner"]
            outer_coords = assemble_ring(outers)
            if not outer_coords:
                stats["building_missing_nodes"] += 1; continue
            holes = []
            for iw in inners:
                ic = assemble_ring([iw])
                if ic: holes.append(ic)
            try: poly = Polygon(outer_coords, holes)
            except Exception:
                stats["building_invalid_dropped"] += 1; continue
        if not poly.is_valid:
            fixed = poly.buffer(0)
            if fixed.is_empty:
                stats["building_invalid_dropped"] += 1; continue
            stats["building_repaired_buffer0"] += 1
            poly = fixed
        emit_building(stype, sid, tags, poly, members if stype == "rel" else [sid])
    buildings.sort(key=lambda b: b["id"])

    # ----- elevations for graph nodes, tiles
    for rec in graph_nodes.values():
        x, y = rec["position_local"]
        elev = sampler.sample_local(x, y)
        rec["elevation_m"] = r3(elev) if elev is not None else None
        rec["elevation_status"] = "sampled" if elev is not None else "nodata"
        rec["junction_kind"] = ("roundabout" if any(s["start"]["id"] == rec["id"] and s["tags"].get("junction") == "roundabout"
                                                   or s["end"]["id"] == rec["id"] and s["tags"].get("junction") == "roundabout"
                                                   for s in segments) else "standard")
    node_records = sorted(graph_nodes.values(), key=lambda r: r["id"])

    def tile_id_for(x, y):
        tx = min(max(int(x // ts), 0), int(crs.Wp // ts) - 1)
        ty = min(max(int(y // ts), 0), int(crs.Hp // ts) - 1)
        return f"t{tx}_{ty}", tx, ty

    seg_records.sort(key=lambda r: r["id"])
    for rec in seg_records:
        pts = rec["geometry_local"]
        mid = pts[len(pts) // 2]
        rec["tile_id"] = tile_id_for(mid[0], mid[1])[0]
        rec.pop("_group_lanes", None)
    lanes.sort(key=lambda l: l["id"])
    for lane in lanes:
        lane["tile_id"] = seg_by_id[lane["segment_id"]]["tile_id"]
    connectors.sort(key=lambda c: c["id"])
    node_tile = {}
    for rec in node_records:
        rec["tile_id"] = tile_id_for(rec["position_local"][0], rec["position_local"][1])[0]
        node_tile[rec["id"]] = rec["tile_id"]
    for c in connectors:
        c["tile_id"] = node_tile.get(c["node_id"])
    for b in buildings:
        b["tile_id"] = tile_id_for(b["centroid_local"][0], b["centroid_local"][1])[0]
    for p in pedestrian:
        g = p.get("geometry_local") or []
        if g:
            p["tile_id"] = tile_id_for(g[0][0], g[0][1])[0]

    ntx, nty = int(crs.Wp // ts), int(crs.Hp // ts)
    tiles = {}
    for ty in range(nty):
        for tx in range(ntx):
            tid = f"t{tx}_{ty}"
            tiles[tid] = {
                "tile_id": tid, "tx": tx, "ty": ty,
                "bounds_local": {"xmin": tx*ts, "ymin": ty*ts, "xmax": (tx+1)*ts, "ymax": (ty+1)*ts},
                "bounds_lonlat_note": "convert via manifest origin/CRS",
                "neighbours": {"east": f"t{tx+1}_{ty}" if tx+1 < ntx else None,
                               "west": f"t{tx-1}_{ty}" if tx > 0 else None,
                               "north": f"t{tx}_{ty+1}" if ty+1 < nty else None,
                               "south": f"t{tx}_{ty-1}" if ty > 0 else None},
                "graph_nodes": [r for r in node_records if r["tile_id"] == tid],
                "segments": [r for r in seg_records if r["tile_id"] == tid],
                "lanes": [l for l in lanes if l["tile_id"] == tid],
                "connectors": [c for c in connectors if c["tile_id"] == tid],
                "buildings": [b for b in buildings if b["tile_id"] == tid],
                "pedestrian": [p for p in pedestrian if p.get("tile_id") == tid],
                "terrain": {"file": f"terrain/{tid}.heightfield.f32bin",
                            "nodata_file": f"terrain/{tid}.nodata.u8bin",
                            "samples_x": 101, "samples_y": 101, "spacing_m": 10,
                            "encoding": "float32 little-endian row-major, row 0 = north edge; NaN = no-data",
                            "nodata_encoding": "uint8 row-major, 1 = no-data (authoritative)"},
            }

    # terrain grids
    terrain_files = {}  # relpath -> bytes
    nodata_total = 0; sample_total = 0; elev_min = None; elev_max = None
    for tid, tile in tiles.items():
        tx, ty = tile["tx"], tile["ty"]
        floats = []; mask = bytearray()
        for r in range(101):
            y = ty * ts + (100 - r) * 10
            for cix in range(101):
                x = tx * ts + cix * 10
                v = sampler.sample_local(x, y)
                sample_total += 1
                if v is None:
                    floats.append(float("nan")); mask.append(1); nodata_total += 1
                else:
                    floats.append(float(v)); mask.append(0)
                    elev_min = v if elev_min is None else min(elev_min, v)
                    elev_max = v if elev_max is None else max(elev_max, v)
        terrain_files[f"terrain/{tid}.heightfield.f32bin"] = struct.pack(f"<{len(floats)}f", *floats)
        terrain_files[f"terrain/{tid}.nodata.u8bin"] = bytes(mask)

    # debug GeoJSON (lon/lat)
    def ll(points):
        out = []
        for (x, y) in points:
            lon, lat = crs.to_lonlat(x, y)
            out.append([round(lon, 7), round(lat, 7)])
        return out
    def feature(geom, props):
        return {"type": "Feature", "geometry": geom, "properties": props}
    debug = {
        "roads.geojson": {"type": "FeatureCollection", "features": [
            feature({"type": "LineString", "coordinates": ll(r["geometry_local"])},
                    {"id": r["id"], "source_way_ids": r["source_way_ids"], "class": r["road_class"]})
            for r in seg_records]},
        "lanes.geojson": {"type": "FeatureCollection", "features": [
            feature({"type": "LineString", "coordinates": ll(l["geometry_local"])},
                    {"id": l["id"], "segment": l["segment_id"], "direction": l["direction"],
                     "offset_m": l["offset_m"]})
            for l in lanes]},
        "connectors.geojson": {"type": "FeatureCollection", "features": [
            feature({"type": "LineString", "coordinates": ll(c["geometry_local"])},
                    {"id": c["id"], "node": c["node_id"], "from_lane": c["from_lane"], "to_lane": c["to_lane"], "kind": c["kind"]})
            for c in connectors]},
        "buildings.geojson": {"type": "FeatureCollection", "features": [
            feature({"type": "Polygon", "coordinates": [ll(b["footprint_local"])] + [ll(h) for h in b["holes_local"]]},
                    {"id": b["id"], "height_m": b["height_m"], "height_provenance": b["height_provenance"]})
            for b in buildings]},
    }

    counts = {
        "graph_nodes": len(node_records), "segments": len(seg_records), "lanes": len(lanes),
        "connectors": len(connectors), "buildings": len(buildings), "pedestrian_features": len(pedestrian),
        "tiles": len(tiles), "terrain_samples": sample_total, "terrain_nodata_samples": nodata_total,
        "terrain_elevation_min_m": (r3(elev_min) if elev_min is not None else None),
        "terrain_elevation_max_m": (r3(elev_max) if elev_max is not None else None),
        "junction_nodes": sum(1 for nd in incoming if nd in outgoing),
        "roundabout_junction_nodes": sum(1 for r in node_records if r.get("junction_kind") == "roundabout"),
        "turn_restrictions_applied": len(applied_restrictions),
        "builder_stats": stats,
    }

    manifest = {
        "schema_version": cfg["schema_version"],
        "pipeline_version": cfg["pipeline_version"],
        "package_id": cfg["package_id"],
        "slice": {"name": cfg["slice"]["name"], "bbox_wgs84": cfg["slice"]["bbox_wgs84"],
                  "selection_rationale_ref": "docs/world-data/PROVENANCE.md section 3"},
        "crs": cfg["crs"],
        "local_frame": {
            "origin_lonlat": [cfg["slice"]["bbox_wgs84"]["west"], cfg["slice"]["bbox_wgs84"]["south"]],
            "origin_utm_epsg32736": crs.origin_utm,
            "definition": "x = Easting - E0 (east), y = Northing - N0 (north), metres; (E0,N0) = projected SW slice corner",
            "godot_mapping": "GodotX = x, GodotY = elevation_m, GodotZ = -y (+Z south, -Z north)",
            "geographic_extent_local_m": {"width": r3(crs.W), "height": r3(crs.H)},
            "package_extent_local_m": {"width": crs.Wp, "height": crs.Hp,
                                       "note": "tiles padded to full 1000 m tiles east/north"},
        },
        "tile_size_m": ts,
        "tiles": [{"tile_id": t["tile_id"], "tx": t["tx"], "ty": t["ty"],
                   "bounds_local": t["bounds_local"], "neighbours": t["neighbours"]} for t in tiles.values()],
        "layers": [
            {"name": "graph_nodes_segments_lanes_connectors_buildings_pedestrian",
             "encoding": "JSON per tile (tiles/t*_*.json)", "files": [f"tiles/{t}.json" for t in sorted(tiles)]},
            {"name": "terrain_heightfield", "encoding": "float32 LE binary + uint8 nodata mask per tile (SCHEMA.md section 6)",
             "files": sorted(terrain_files)},
            {"name": "debug_geojson", "encoding": "GeoJSON in WGS84 lon/lat (debug only)",
             "files": [f"debug/{k}" for k in sorted(debug)]},
        ],
        "sources": json.loads(json.dumps(cfg["sources"])),
        "attribution": {
            "osm": "© OpenStreetMap contributors, available under the Open Database License (ODbL 1.0).",
            "elevation": "Global GMTED2010 and SRTM terrain data courtesy of the U.S. Geological Survey.",
            "provenance_ref": "docs/world-data/PROVENANCE.md",
            "schema_ref": "docs/world-data/SCHEMA.md",
        },
        "feature_counts": counts,
        "turn_restrictions": applied_restrictions,
        "validation_summary": {"status": "pending"},
        "files": [],
    }
    if "clipped_snapshot" in manifest["sources"]:
        manifest["sources"]["clipped_snapshot"]["sha256"] = cfg["sources"]["clipped_snapshot"].get("sha256")

    outdir.mkdir(parents=True, exist_ok=True)
    (outdir / "tiles").mkdir(exist_ok=True)
    (outdir / "terrain").mkdir(exist_ok=True)
    (outdir / "debug").mkdir(exist_ok=True)
    written = {}
    for tid in sorted(tiles):
        data = dump_json(tiles[tid])
        (outdir / "tiles" / f"{tid}.json").write_bytes(data)
        written[f"tiles/{tid}.json"] = sha256_bytes(data)
    for rel, data in sorted(terrain_files.items()):
        (outdir / rel).write_bytes(data)
        written[rel] = sha256_bytes(data)
    for name, obj in sorted(debug.items()):
        data = dump_json(obj)
        (outdir / "debug" / name).write_bytes(data)
        written[f"debug/{name}"] = sha256_bytes(data)
    manifest["files"] = [{"path": p, "sha256": written[p]} for p in sorted(written)]
    return manifest, counts, tiles

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", default=str(HERE / "config.json"))
    ap.add_argument("--snapshot", required=True, help="clipped snapshot .json.gz (hash pinned in config)")
    ap.add_argument("--hgt-dir", required=True, help="dir containing pinned S18E031.hgt.gz (hash-verified)")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    cfg = json.loads(Path(args.config).read_text())
    snap_path = Path(args.snapshot)
    pinned = cfg.get("sources", {}).get("clipped_snapshot", {}).get("sha256")
    if pinned and pinned != "TO_BE_FILLED_BY_CLIP":
        digest = sha256_file(snap_path)
        if digest != pinned:
            print(f"FAIL: clipped snapshot SHA-256 mismatch: got {digest}, pinned {pinned}", file=sys.stderr)
            return 1
    cfg["sources"]["clipped_snapshot"]["sha256"] = sha256_file(snap_path)
    with gzip.open(snap_path, "rt") as f:
        snapshot = json.load(f)
    crs = CRS(cfg)
    sampler = load_sampler(cfg, crs, Path(args.hgt_dir))
    out = Path(args.out)
    manifest, counts, _tiles = build_package(cfg, snapshot, sampler, out)
    (out / "manifest.json").write_bytes(dump_json(manifest))

    sys.path.insert(0, str(HERE))
    from validate_package import validate_package_dir
    report = validate_package_dir(out)
    (out / "validation_report.json").write_bytes(dump_json(report))
    # add validation_report.json hash to manifest, then re-validate final state
    manifest["validation_summary"] = {"status": report["status"],
        "errors": report["counts"]["errors"], "warnings": report["counts"]["warnings"],
        "checks": report["counts"]["checks"]}
    files = {f["path"]: f["sha256"] for f in manifest["files"]}
    files["validation_report.json"] = sha256_bytes((out / "validation_report.json").read_bytes())
    manifest["files"] = [{"path": p, "sha256": files[p]} for p in sorted(files)]
    (out / "manifest.json").write_bytes(dump_json(manifest))
    report2 = validate_package_dir(out)
    if report2["status"] != "pass":
        print("FAIL: package validation failed:", file=sys.stderr)
        for e in report2["errors"][:20]: print(" ", e, file=sys.stderr)
        return 1
    print(json.dumps({"out": str(out), "counts": counts, "validation": "pass"}, sort_keys=True))
    return 0

if __name__ == "__main__":
    sys.exit(main())
