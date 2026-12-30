#!/usr/bin/env python3
"""Clip the pinned Zimbabwe OSM PBF to the Harare slice (+buffer).

Deterministic: output ordering is by numeric OSM id, coordinates are
rounded to 7 decimal places (~11 mm), gzip header mtime is fixed to 0.
Fails loudly on source hash mismatch. See docs/world-data/PROVENANCE.md.
"""
import argparse, gzip, hashlib, json, sys
from pathlib import Path

def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", default=str(Path(__file__).parent / "config.json"))
    ap.add_argument("--pbf", required=True, help="pinned PBF path (hash-verified against config)")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    cfg = json.loads(Path(args.config).read_text())
    src = cfg["sources"]["osm"]
    pbf = Path(args.pbf)
    if not pbf.exists():
        print(f"FAIL: pinned PBF not found: {pbf}", file=sys.stderr); return 1
    digest = sha256_file(pbf)
    if digest != src["sha256"]:
        print(f"FAIL: PBF SHA-256 mismatch: got {digest}, pinned {src['sha256']}", file=sys.stderr); return 1

    import osmium
    bb = cfg["slice"]["bbox_wgs84"]; buf = cfg["slice"]["clip_buffer_deg"]
    west, east = bb["west"] - buf, bb["east"] + buf
    south, north = bb["south"] - buf, bb["north"] + buf

    def tag_dict(obj):
        return {t.k: t.v for t in obj.tags}

    nodes = {}   # id -> [lon, lat]
    ways = []    # dicts
    relations = []
    way_ids = set()

    class H(osmium.SimpleHandler):
        def node(self, n):
            lon, lat = n.location.lon, n.location.lat
            if west <= lon <= east and south <= lat <= north:
                # Keep node tags when present (e.g. highway=crossing); most nodes have none.
                tags = dict(sorted(tag_dict(n).items()))
                nodes[n.id] = [round(lon, 7), round(lat, 7)] + ([tags] if tags else [])
        def way(self, w):
            refs = [nd.ref for nd in w.nodes]
            keep = False
            for nd in w.nodes:
                if west <= nd.location.lon <= east and south <= nd.location.lat <= north:
                    keep = True; break
            if keep:
                way_ids.add(w.id)
                ways.append({"id": w.id, "nodes": refs,
                             "tags": dict(sorted(tag_dict(w).items()))})
        def relation(self, r):
            member_ways = [m.ref for m in r.members if m.type == "w"]
            member_nodes = [m.ref for m in r.members if m.type == "n"]
            if any(i in way_ids for i in member_ways) or any(i in nodes for i in member_nodes):
                relations.append({"id": r.id,
                                  "members": [{"type": m.type, "ref": m.ref, "role": m.role} for m in r.members],
                                  "tags": dict(sorted(tag_dict(r).items()))})

    H().apply_file(str(pbf), locations=True)
    ways.sort(key=lambda w: w["id"])
    relations.sort(key=lambda r: r["id"])
    # Only nodes actually referenced by kept ways (plus relation nodes) are needed;
    # keep all in-buffer nodes referenced by kept ways to preserve topology, drop the rest
    # deterministically. (Unreferenced in-buffer nodes carry no graph/building meaning.)
    referenced = set()
    for w in ways: referenced.update(w["nodes"])
    for r in relations:
        for m in r["members"]:
            if m["type"] == "n": referenced.add(m["ref"])
    nodes_out = [[nid] + nodes[nid] for nid in sorted(nodes) if nid in referenced]
    doc = {
        "source": {"snapshot_id": src["snapshot_id"], "url": src["url"],
                   "sha256": src["sha256"], "bytes": src["bytes"]},
        "clip_bbox_wgs84": {"west": west, "south": south, "east": east, "north": north},
        "nodes": nodes_out, "ways": ways, "relations": relations,
    }
    payload = json.dumps(doc, sort_keys=True, separators=(",", ":"), ensure_ascii=True).encode()
    out = Path(args.out); out.parent.mkdir(parents=True, exist_ok=True)
    with gzip.GzipFile(filename="", mode="wb", fileobj=out.open("wb"), mtime=0, compresslevel=9) as gz:
        gz.write(payload)
    digest_out = sha256_file(out)
    print(json.dumps({"out": str(out), "sha256": digest_out, "bytes": out.stat().st_size,
                      "nodes": len(nodes_out), "ways": len(ways), "relations": len(relations)}, sort_keys=True))
    return 0

if __name__ == "__main__":
    sys.exit(main())
