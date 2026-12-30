#!/usr/bin/env python3
"""Independent validator/reader for Red Dust world-tile packages (schema 1.x).

This is the engine-independent contract checker: it imports nothing from
build_package.py, so pipeline and Godot viewer share one schema rather
than duplicating rules. Exit 0 iff no errors. See docs/world-data/SCHEMA.md.
"""
import argparse, hashlib, json, math, struct, sys
from pathlib import Path
from collections import defaultdict, deque

class PackageError(Exception):
    pass

def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def load_package(root: Path):
    """Load + structurally verify a package. Raises PackageError on any
    corruption (missing/truncated/hash-mismatched manifest layers)."""
    root = Path(root)
    mpath = root / "manifest.json"
    if not mpath.exists(): raise PackageError("manifest.json missing")
    try:
        manifest = json.loads(mpath.read_text())
    except Exception as e:
        raise PackageError(f"manifest.json unreadable: {e}")
    ver = manifest.get("schema_version", "")
    if not str(ver).startswith("1."):
        raise PackageError(f"unrecognised schema_version: {ver!r}")
    for f in manifest.get("files", []):
        p = root / f["path"]
        if not p.exists(): raise PackageError(f"listed file missing: {f['path']}")
        if sha256_file(p) != f["sha256"]:
            raise PackageError(f"SHA-256 mismatch for {f['path']} (corrupt/truncated package)")
    src = manifest.get("sources", {})
    osm = src.get("osm")
    if not osm or not osm.get("sha256") or not osm.get("url"):
        raise PackageError("missing source provenance for osm")
    elev = src.get("elevation") or {}
    etiles = elev.get("tiles") or []
    if elev.get("sha256"):  # single-tile shorthand
        etiles = [elev]
    if not etiles or any(not t.get("sha256") or not t.get("url") for t in etiles):
        raise PackageError("missing source provenance for elevation")
    tiles = {}
    for t in manifest.get("tiles", []):
        p = root / "tiles" / f"{t['tile_id']}.json"
        if not p.exists(): raise PackageError(f"tile file missing: {p.name}")
        try:
            tiles[t["tile_id"]] = json.loads(p.read_text())
        except Exception as e:
            raise PackageError(f"tile {t['tile_id']} unreadable: {e}")
    terrain = {}
    for tid, tile in tiles.items():
        tr = tile["terrain"]
        hb = (root / tr["file"]).read_bytes(); mb = (root / tr["nodata_file"]).read_bytes()
        n = tr["samples_x"] * tr["samples_y"]
        if len(hb) != n * 4: raise PackageError(f"{tid} heightfield size {len(hb)} != {n*4}")
        if len(mb) != n: raise PackageError(f"{tid} nodata mask size {len(mb)} != {n}")
        terrain[tid] = (struct.unpack(f"<{n}f", hb), mb)
    return manifest, tiles, terrain

def height_at(manifest, tiles, terrain, x, y):
    """Bilinear height query per SCHEMA.md section 6. None = no-data/outside."""
    ts = manifest["tile_size_m"]
    tx, ty = math.floor(x / ts), math.floor(y / ts)
    tid = f"t{tx}_{ty}"
    if tid not in tiles: return None
    vals, mask = terrain[tid]
    fx = (x - tx * ts) / 10.0; fy_from_south = (y - ty * ts) / 10.0
    col = fx; row = 100 - fy_from_south  # row 0 = north
    if col < 0 or row < 0 or col > 100 or row > 100: return None
    c0, r0 = int(math.floor(col)), int(math.floor(row))
    c1, r1 = min(c0 + 1, 100), min(r0 + 1, 100)
    if r0 > 100 or c0 > 100: return None
    idx = [(r0, c0), (r0, c1), (r1, c0), (r1, c1)]
    if any(mask[r * 101 + c] for (r, c) in idx): return None
    tx_frac, ty_frac = col - c0, row - r0
    a = vals[r0 * 101 + c0]; b = vals[r0 * 101 + c1]; c = vals[r1 * 101 + c0]; d = vals[r1 * 101 + c1]
    if any(math.isnan(v) for v in (a, b, c, d)): return None
    return a * (1 - tx_frac) * (1 - ty_frac) + b * tx_frac * (1 - ty_frac) + c * (1 - tx_frac) * ty_frac + d * tx_frac * ty_frac

def _finite_pt(p):
    return len(p) == 2 and all(isinstance(v, (int, float)) and math.isfinite(v) for v in p)

def validate_package_dir(root: Path):
    errors, warnings = [], []
    def err(msg): errors.append(msg)
    def warn(msg): warnings.append(msg)
    try:
        manifest, tiles, terrain = load_package(root)
    except PackageError as e:
        return {"status": "fail", "errors": [str(e)], "warnings": [],
                "counts": {"errors": 1, "warnings": 0, "checks": 1}, "summary": {}}
    nodes, segs, lanes, conns, blds, peds = {}, {}, {}, {}, {}, []
    for tid, tile in tiles.items():
        for rec in tile.get("graph_nodes", []):
            if rec["id"] in nodes: err(f"duplicate graph node {rec['id']}")
            nodes[rec["id"]] = rec
        for rec in tile.get("segments", []):
            if rec["id"] in segs: err(f"duplicate segment {rec['id']}")
            segs[rec["id"]] = rec
        for rec in tile.get("lanes", []):
            if rec["id"] in lanes: err(f"duplicate lane {rec['id']}")
            lanes[rec["id"]] = rec
        for rec in tile.get("connectors", []):
            if rec["id"] in conns: err(f"duplicate connector {rec['id']}")
            conns[rec["id"]] = rec
        for rec in tile.get("buildings", []):
            blds[rec["id"]] = rec
        peds.extend(tile.get("pedestrian", []))
    checks = 0
    def check(cond, msg):
        nonlocal checks; checks += 1
        if not cond: err(msg)

    # finite coordinates + bounds
    W = manifest["local_frame"]["geographic_extent_local_m"]["width"]
    H = manifest["local_frame"]["geographic_extent_local_m"]["height"]
    for coll, name in ((nodes, "node"), (segs, "segment"), (lanes, "lane"), (conns, "connector")):
        for rid, rec in coll.items():
            pts = rec.get("geometry_local") or ([rec["position_local"]] if "position_local" in rec else [])
            for p in pts:
                checks += 1
                if not _finite_pt(p): err(f"{name} {rid} non-finite coordinate {p}")
    for b in blds.values():
        checks += 1
        if not all(_finite_pt(p) for p in b["footprint_local"]): err(f"building {b['id']} non-finite footprint")
        check(b["height_m"] is not None and math.isfinite(b["height_m"]) and b["height_m"] > 0,
              f"building {b['id']} bad height")
        check(b["height_provenance"] in ("source_height", "levels_estimate", "typology_estimate"),
              f"building {b['id']} bad height provenance")
        # footprint inside geographic slice (1 mm tolerance + clip margin)
        for (x, y) in b["footprint_local"]:
            checks += 1
            if not (-0.01 <= x <= W + 0.01 and -0.01 <= y <= H + 0.01):
                err(f"building {b['id']} footprint outside slice at {(x,y)}"); break

    # shapely validity for buildings (builder dependency is allowed here: validator is offline tooling)
    try:
        from shapely.geometry import Polygon, LineString
        for b in blds.values():
            poly = Polygon(b["footprint_local"], [[tuple(p) for p in h] for h in b["holes_local"]])
            checks += 1
            if not poly.is_valid: err(f"building {b['id']} invalid polygon")
        building_polys = [Polygon(b["footprint_local"]) for b in blds.values()]
    except ImportError:
        building_polys = []

    # lane -> segment/node references, handedness, one-way
    for lane in lanes.values():
        checks += 1
        if lane["segment_id"] not in segs: err(f"lane {lane['id']} references missing segment"); continue
        seg = segs[lane["segment_id"]]
        if lane["start_node"] not in nodes or lane["end_node"] not in nodes:
            err(f"lane {lane['id']} references missing node")
        if seg["oneway"] != "none":
            want = 1 if seg["oneway"] == "forward" else -1
            if lane["travel_sign"] != want: err(f"one-way violation: lane {lane['id']}")
        else:
            checks += 1
            if lane["direction"] == "forward" and not (lane["offset_m"] > 0 or lane.get("centre_lane")):
                err(f"left-hand violation: forward lane {lane['id']} offset {lane['offset_m']}")
            if lane["direction"] == "reverse" and not (lane["offset_m"] < 0 or lane.get("centre_lane")):
                err(f"left-hand violation: reverse lane {lane['id']} offset {lane['offset_m']}")
        for nb in (lane.get("left_lane_id"), lane.get("right_lane_id")):
            if nb is not None and nb not in lanes: err(f"lane {lane['id']} missing neighbour {nb}")

    # connectors: endpoints, reciprocity, U-turn, restrictions, buildings
    succ = defaultdict(set); pred = defaultdict(set)
    for c in conns.values():
        checks += 1
        if c["from_lane"] not in lanes or c["to_lane"] not in lanes:
            err(f"connector {c['id']} dangling lane ref"); continue
        if c["from_segment"] == c["to_segment"]:
            err(f"connector {c['id']} is a U-turn on one segment")
        li, lo = lanes[c["from_lane"]], lanes[c["to_lane"]]
        if li["end_node"] != c["node_id"] or lo["start_node"] != c["node_id"]:
            err(f"connector {c['id']} node mismatch")
        g = [(p[0], p[1]) for p in c["geometry_local"]]
        if g:
            checks += 1
            def travel_ends(lane):
                gg = lane["geometry_local"]
                return (gg[-1], gg[0]) if lane["direction"] == "forward" else (gg[0], gg[-1])
            in_end, _ = travel_ends(li); _, out_start = travel_ends(lo)
            if math.hypot(g[0][0]-in_end[0], g[0][1]-in_end[1]) > 0.01 or \
               math.hypot(g[-1][0]-out_start[0], g[-1][1]-out_start[1]) > 0.01:
                err(f"connector {c['id']} endpoints do not match lane endpoints")
        succ[c["from_lane"]].add(c["to_lane"]); pred[c["to_lane"]].add(c["from_lane"])
    recip = 0
    for lid, lane in lanes.items():
        checks += 1
        if set(lane["successors"]) != succ.get(lid, set()): err(f"lane {lid} successors not reciprocal with connectors")
        if set(lane["predecessors"]) != pred.get(lid, set()): err(f"lane {lid} predecessors not reciprocal with connectors")
        recip += 1
    # turn restrictions: forbidden pairs must have no connector
    for tr in manifest.get("turn_restrictions", []):
        if tr.get("effect") != "forbidden": continue
        checks += 1
        for c in conns.values():
            li, lo = lanes.get(c["from_lane"]), lanes.get(c["to_lane"])
            if li and lo and li["source_way_id"] == tr["from_way"] and lo["source_way_id"] == tr["to_way"] \
               and nodes.get(c["node_id"], {}).get("osm_node_id") == tr["via_osm_node"]:
                err(f"turn restriction violated by connector {c['id']}")
    # connectors through buildings
    conn_building_hits = 0
    if building_polys:
        from shapely.strtree import STRtree
        tree = STRtree(building_polys)
        for c in conns.values():
            checks += 1
            line = LineString([(p[0], p[1]) for p in c["geometry_local"]])
            for idx in tree.query(line):
                poly = building_polys[int(idx)]
                if line.crosses(poly) or line.within(poly):
                    conn_building_hits += 1
                    break
        if conn_building_hits:
            warn(f"{conn_building_hits} connector(s) cross a building footprint (unresolved topology)")

    # roundabout circulation (mapped, EN plane): ring way polygons should be clockwise for LH
    ring_ways = defaultdict(list)
    for seg in segs.values():
        if seg.get("is_roundabout"): ring_ways[tuple(seg["source_way_ids"])].append(seg)
    ccw_rings = 0
    for way_ids, rsegs in ring_ways.items():
        # Circulation test in the EN plane: at each ring segment midpoint, compare
        # the lane travel direction with the clockwise tangent about the ring
        # centroid. Left-hand roundabouts circulate clockwise (EN plane).
        pts = []
        for s in rsegs:
            pts.append((sum(p[0] for p in s["geometry_local"]) / len(s["geometry_local"]),
                        sum(p[1] for p in s["geometry_local"]) / len(s["geometry_local"])))
        if not pts: continue
        cx = sum(p[0] for p in pts) / len(pts); cy = sum(p[1] for p in pts) / len(pts)
        score = 0.0; seen = 0
        for s in rsegs:
            for lane in lanes.values():
                if lane["segment_id"] != s["id"]: continue
                g = lane["geometry_local"]; mid = len(g) // 2
                if mid == 0 or mid >= len(g): continue
                dx, dy = g[mid][0] - g[mid-1][0], g[mid][1] - g[mid-1][1]
                L = math.hypot(dx, dy)
                if not L: continue
                dx, dy = dx / L, dy / L
                if lane["direction"] == "reverse": dx, dy = -dx, -dy
                rx, ry = g[mid][0] - cx, g[mid][1] - cy
                # clockwise tangent (EN, CCW positive) = (ry, -rx) normalised
                rl = math.hypot(rx, ry)
                if not rl: continue
                score += dx * (ry / rl) + dy * (-rx / rl); seen += 1
        checks += 1
        if seen and score / seen < 0:
            ccw_rings += 1
            warn(f"roundabout way {list(way_ids)} circulates counter-clockwise in EN plane (source anomaly for LH traffic)")
    if ring_ways:
        warn(f"roundabout ways present ({len(ring_ways)}); ccw-flagged: {ccw_rings}")

    # layer separation: same OSM node split by level must not share connectors
    osm_levels = defaultdict(set)
    for rec in nodes.values():
        if rec.get("osm_node_id") is not None: osm_levels[rec["osm_node_id"]].add(rec["level"])
    split_nodes = {k: v for k, v in osm_levels.items() if len(v) > 1}
    for c in conns.values():
        checks += 1
        li = lanes.get(c["from_lane"]); lo = lanes.get(c["to_lane"])
        if li and lo:
            sl = segs[li["segment_id"]]["level"]; so = segs[lo["segment_id"]]["level"]
            if sl != so: err(f"connector {c['id']} joins different levels")

    # directed traversal: BFS over lane->connector->lane from smallest lane in largest weakly component
    adj_undirected = defaultdict(set)
    for c in conns.values():
        adj_undirected[c["from_lane"]].add(c["to_lane"]); adj_undirected[c["to_lane"]].add(c["from_lane"])
    for seg in segs.values():
        ls = [l for l in lanes.values() if l["segment_id"] == seg["id"]]
        # lanes on same segment are not directly connected (connectors only at nodes)
    visited_all = set(); largest = set()
    for lid in sorted(adj_undirected):
        if lid in visited_all: continue
        stack = [lid]; comp = set()
        while stack:
            u = stack.pop()
            if u in comp: continue
            comp.add(u); stack.extend(sorted(adj_undirected[u] - comp))
        visited_all |= comp
        if len(comp) > len(largest): largest = comp
    route_hops = 0
    if largest:
        start = sorted(largest)[0]
        # directed BFS (lane successors) for a deterministic example route length (max hops reachable capped)
        dist = {start: 0}; dq = deque([start]); far = start
        while dq:
            u = dq.popleft()
            for v in sorted(succ.get(u, ())):
                if v not in dist:
                    dist[v] = dist[u] + 1; far = v; dq.append(v)
        route_hops = dist.get(far, 0)
        checks += 1
        if route_hops == 0: err("no directed lane route found in largest component")

    # terrain sanity
    elevs = []
    mask_nodata = 0
    for tid, (vals, mask) in terrain.items():
        for v, m in zip(vals, mask):
            if m:
                mask_nodata += 1
                checks += 1
                if not math.isnan(v): err(f"terrain {tid}: masked sample is not NaN")
            else:
                checks += 1
                if not math.isfinite(v): err(f"terrain {tid}: unmasked non-finite sample")
                else: elevs.append(v)
    ped_prov = sorted({p.get("provenance") for p in peds})
    summary = {
        "graph_nodes": len(nodes), "segments": len(segs), "lanes": len(lanes),
        "connectors": len(conns), "buildings": len(blds), "pedestrian_features": len(peds),
        "pedestrian_provenance": ped_prov,
        "largest_lane_component": len(largest),
        "example_directed_route_hops": route_hops,
        "split_level_nodes": len(split_nodes),
        "roundabout_ways": len(ring_ways),
        "roundabout_ccw_signed_area_ways": ccw_rings,
        "connectors_crossing_buildings": conn_building_hits,
        "terrain_nodata_samples": mask_nodata,
        "terrain_elevation_min_m": (round(min(elevs), 3) if elevs else None),
        "terrain_elevation_max_m": (round(max(elevs), 3) if elevs else None),
        "applied_turn_restrictions": manifest.get("turn_restrictions", []),
    }
    status = "pass" if not errors else "fail"
    return {"status": status, "errors": errors, "warnings": warnings,
            "counts": {"errors": len(errors), "warnings": len(warnings), "checks": checks},
            "summary": summary}

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("package")
    ap.add_argument("--report", default=None, help="write JSON report here")
    args = ap.parse_args()
    report = validate_package_dir(Path(args.package))
    if args.report:
        Path(args.report).write_text(json.dumps(report, sort_keys=True, indent=1) + "\n")
    print(json.dumps({"status": report["status"], "counts": report["counts"],
                      "summary": report["summary"]}, sort_keys=True))
    for w in report["warnings"]: print(f"WARN: {w}", file=sys.stderr)
    for e in report["errors"][:50]: print(f"ERROR: {e}", file=sys.stderr)
    return 0 if report["status"] == "pass" else 1

if __name__ == "__main__":
    sys.exit(main())
