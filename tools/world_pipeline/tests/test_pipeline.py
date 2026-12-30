#!/usr/bin/env python3
"""Synthetic-fixture tests for the world pipeline (Ticket 006 section 11).

Run: python3 -m unittest discover -s tools/world_pipeline/tests -v
The real Harare package is validated by validate_package.py + CI.
"""
import copy, gzip, hashlib, json, math, shutil, struct, sys, tempfile, unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import build_package as bp
import validate_package as vp

CFG = json.loads((HERE.parent / "config.json").read_text())

class FakeSampler:
    """Analytic terrain: 1400 + 0.01*x + 0.005*y, no no-data."""
    def sample_local(self, x, y):
        return 1400.0 + 0.01 * x + 0.005 * y

def synthetic_snapshot():
    """Small grid around lon 31.000-31.008, lat -17.850..-17.842 with a
    junction, one-way street, bridge crossing, roundabout, restriction,
    buildings of each height-provenance class and a mapped crossing."""
    nodes = {}
    def N(nid, lon, lat, tags=None):
        e = [nid, lon, lat]
        if tags: e.append(tags)
        nodes[nid] = e
    # EW road (way 1001) west->east at lat -17.846; NS road (1002) south->north at lon 31.004
    N(1, 31.000, -17.846); N(2, 31.002, -17.846); N(3, 31.004, -17.846)  # junction node 3
    N(4, 31.006, -17.846); N(5, 31.008, -17.846)
    N(6, 31.004, -17.850); N(7, 31.004, -17.848); N(8, 31.004, -17.844); N(9, 31.004, -17.842)
    ew = {"id": 1001, "nodes": [1, 2, 3, 4, 5], "tags": {"highway": "residential", "name": "East West"}}
    ns = {"id": 1002, "nodes": [6, 7, 3, 8, 9], "tags": {"highway": "primary", "name": "North South", "width": "10"}}
    # One-way street (1003): nodes ordered southward, oneway=yes
    N(10, 31.007, -17.842); N(11, 31.007, -17.845); N(12, 31.007, -17.848)
    ow = {"id": 1003, "nodes": [10, 11, 12], "tags": {"highway": "service", "oneway": "yes"}}
    # Bridge (1004) EW at lat -17.8435 crossing NS extension line at its own node 14 (same coords as node 8 area, distinct node)
    N(13, 31.001, -17.8435); N(14, 31.004, -17.8435); N(15, 31.007, -17.8435)
    br = {"id": 1004, "nodes": [13, 14, 15], "tags": {"highway": "secondary", "bridge": "yes", "layer": "1"}}
    # Roundabout (1005): octagon centre (31.0065,-17.8485) r~0.0009 deg, CLOCKWISE in EN plane
    # (start north, then east...): angles 90,45,0,-45,-90,-135,180,135 degrees
    import math as _m
    ring_ids = []
    clon, clat = 31.0065, -17.8485
    for i, deg in enumerate([90, 45, 0, -45, -90, -135, 180, 135]):
        nid = 20 + i
        lon = clon + 0.0009 * _m.cos(_m.radians(deg))
        lat = clat + 0.0009 * _m.sin(_m.radians(deg))
        N(nid, round(lon, 7), round(lat, 7)); ring_ids.append(nid)
    ring = {"id": 1005, "nodes": ring_ids + ring_ids[:1],
            "tags": {"highway": "tertiary", "junction": "roundabout", "oneway": "yes"}}
    # Entry road from west into ring node 27 (west point, i=6 -> id 26? angles list index6 = 180deg id 26)
    N(30, 31.0035, -17.8485)
    entry = {"id": 1006, "nodes": [30, 26], "tags": {"highway": "residential"}}
    # Buildings: source height / levels / typology
    def bld_way(wid, base_lon, base_lat, tags):
        ids = []
        for j, (dlon, dlat) in enumerate([(0, 0), (0.0004, 0), (0.0004, 0.0003), (0, 0.0003)]):
            nid = wid * 10 + j
            N(nid, base_lon + dlon, base_lat + dlat); ids.append(nid)
        return {"id": wid, "nodes": ids + ids[:1], "tags": tags}
    b1 = bld_way(2001, 31.0010, -17.8480, {"building": "commercial", "height": "7.5"})
    b2 = bld_way(2002, 31.0010, -17.8440, {"building": "apartments", "building:levels": "2"})
    b3 = bld_way(2003, 31.0055, -17.8495, {"building": "house"})
    # mapped crossing node near junction
    N(40, 31.0035, -17.846, {"highway": "crossing"})
    ways = [ew, ns, ow, br, ring, entry, b1, b2, b3]
    relations = [{"id": 3001,
                  "members": [{"type": "w", "ref": 1001, "role": "from"},
                              {"type": "n", "ref": 3, "role": "via"},
                              {"type": "w", "ref": 1002, "role": "to"}],
                  "tags": {"type": "restriction", "restriction": "no_left_turn"}}]
    return {"nodes": [nodes[k] for k in sorted(nodes)], "ways": ways, "relations": relations}

def synth_cfg():
    cfg = copy.deepcopy(CFG)
    cfg["slice"]["bbox_wgs84"] = {"west": 31.0, "south": -17.851, "east": 31.008, "north": -17.841}
    cfg["sources"]["clipped_snapshot"]["sha256"] = "synthetic"
    return cfg

class TestCRS(unittest.TestCase):
    def test_known_point_and_roundtrip(self):
        crs = bp.CRS(CFG)
        e, n = crs.to_proj.transform(31.033, -17.825)
        self.assertAlmostEqual(e, 291530.290, delta=0.01)
        self.assertAlmostEqual(n, 8028079.896, delta=0.01)
        lon, lat = crs.from_proj.transform(e, n)
        self.assertAlmostEqual(lon, 31.033, delta=1e-9)
        self.assertAlmostEqual(lat, -17.825, delta=1e-9)
        # local origin is the projected SW corner, no degree/metre confusion
        self.assertEqual(crs.to_local(31.01, -17.848), (0.0, 0.0))

class TestHGT(unittest.TestCase):
    def test_bilinear_and_nodata(self):
        # 3x3 grid, west=31 south=-18 east=32 north=-17 (spacing irrelevant to sampler math)
        vals = [100, 110, 120, 130, 140, 150, 160, 170, -32768]
        g = bp.HGTGrid("T", 31, -18, 32, -17, vals, 3)
        self.assertEqual(g.sample(31.5, -17.5), 140.0)          # centre node exact
        self.assertAlmostEqual(g.sample(31.25, -17.25), 120.0, delta=1e-9)
        self.assertIsNone(g.sample(31.9, -17.9))                 # touches no-data corner cell

class TestSyntheticPackage(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp(prefix="rd-world-test-"))
        cls.manifest, cls.counts, cls.tiles = bp.build_package(synth_cfg(), synthetic_snapshot(), FakeSampler(), cls.tmp / "pkg")
        # finalize manifest like main() does (without validation_summary) then validate
        man = cls.manifest
        files = {}
        for p in sorted((cls.tmp / "pkg").rglob("*")):
            if p.is_file():
                files[str(p.relative_to(cls.tmp / "pkg"))] = hashlib.sha256(p.read_bytes()).hexdigest()
        man["files"] = [{"path": p, "sha256": files[p]} for p in sorted(files)]
        man["validation_summary"] = {"status": "pending"}
        (cls.tmp / "pkg" / "manifest.json").write_bytes(bp.dump_json(man))
        cls.report = vp.validate_package_dir(cls.tmp / "pkg")
        cls.all_lanes = [l for t in cls.tiles.values() for l in t["lanes"]]
        cls.all_segs = [s for t in cls.tiles.values() for s in t["segments"]]
        cls.all_conns = [c for t in cls.tiles.values() for c in t["connectors"]]
        cls.all_blds = [b for t in cls.tiles.values() for b in t["buildings"]]

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def test_validator_passes(self):
        self.assertEqual(self.report["status"], "pass", self.report["errors"][:10])

    def test_left_hand_offsets(self):
        ew_lanes = [l for l in self.all_lanes if l["source_way_id"] == 1001]
        self.assertTrue(any(l["direction"] == "forward" for l in ew_lanes))
        for l in ew_lanes:
            if l["direction"] == "forward": self.assertGreater(l["offset_m"], 0)
            else: self.assertLess(l["offset_m"], 0)

    def test_oneway_respected(self):
        ow_lanes = [l for l in self.all_lanes if l["source_way_id"] == 1003]
        self.assertTrue(ow_lanes)
        self.assertTrue(all(l["direction"] == "forward" for l in ow_lanes))  # way order = canonical

    def test_bridge_no_atgrade_junction(self):
        seg = [s for s in self.all_segs if s["source_way_ids"] == [1004]][0]
        self.assertEqual(seg["level"], 1)
        bridge_lane_ids = {l["id"] for l in self.all_lanes if l["source_way_id"] == 1004}
        for c in self.all_conns:
            self.assertFalse(c["from_lane"] in bridge_lane_ids and c["to_lane"] not in bridge_lane_ids)
            self.assertFalse(c["to_lane"] in bridge_lane_ids and c["from_lane"] not in bridge_lane_ids)

    def test_roundabout_entry_exit_not_direct(self):
        ring_seg_ids = {s["id"] for s in self.all_segs if s["is_roundabout"]}
        ring_nodes = {c["node_id"] for c in self.all_conns}
        for c in self.all_conns:
            if c["node_id"] in ring_nodes and c["from_segment"] not in ring_seg_ids and c["to_segment"] not in ring_seg_ids:
                # direct entry->exit at any ring node must never exist
                self.assertFalse(any(s["is_roundabout"] for s in self.all_segs
                                     if s["start_node"] == c["node_id"] or s["end_node"] == c["node_id"]),
                                 f"direct entry-exit connector {c['id']}")
        entries = [c for c in self.all_conns if c["kind"] == "roundabout_entry"]
        self.assertTrue(entries, "expected at least one roundabout entry connector")

    def test_turn_restriction_applied(self):
        # EW(1001) -> NS(1002) via node 3 forbidden
        self.assertTrue(any(r.get("effect") == "forbidden" and r["from_way"] == 1001 and r["to_way"] == 1002
                            for r in self.manifest["turn_restrictions"]))

    def test_building_heights(self):
        by_id = {b["id"]: b for b in self.all_blds}
        b1 = by_id["bld:way:2001"]; self.assertEqual((b1["height_m"], b1["height_provenance"]), (7.5, "source_height"))
        b2 = by_id["bld:way:2002"]; self.assertEqual((b2["height_m"], b2["height_provenance"]), (6.0, "levels_estimate"))
        b3 = by_id["bld:way:2003"]; self.assertEqual(b3["height_provenance"], "typology_estimate")

    def test_directed_route_exists(self):
        self.assertGreater(self.report["summary"]["example_directed_route_hops"], 0)

    def test_determinism(self):
        tmp2 = Path(tempfile.mkdtemp(prefix="rd-world-test2-"))
        try:
            bp.build_package(synth_cfg(), synthetic_snapshot(), FakeSampler(), tmp2 / "pkg")
            def hashes(root):
                return {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
                        for p in sorted(root.rglob("*")) if p.is_file() and p.name != "manifest.json"}
            h1 = hashes(self.tmp / "pkg"); h2 = hashes(tmp2 / "pkg")
            self.assertEqual(h1, h2)
        finally:
            shutil.rmtree(tmp2, ignore_errors=True)

    def test_corrupt_package_fails_safely(self):
        bad = self.tmp / "bad"
        shutil.copytree(self.tmp / "pkg", bad)
        tile = next(bad.glob("tiles/*.json"))
        data = tile.read_bytes(); tile.write_bytes(data[: max(10, len(data)//2)])
        rep = vp.validate_package_dir(bad)
        self.assertEqual(rep["status"], "fail")

class TestSourceGate(unittest.TestCase):
    def test_hash_mismatch_fails(self):
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "S18E031.hgt.gz"
            p.write_bytes(gzip.compress(b"\x00\x00" * 4))
            cfg = synth_cfg()
            crs = bp.CRS(cfg)
            with self.assertRaises(Exception):
                bp.load_sampler(cfg, crs, Path(td))

    def test_missing_licence_metadata_fails(self):
        # validator must reject a package whose manifest lacks source provenance
        with tempfile.TemporaryDirectory() as td:
            root = Path(td); (root / "manifest.json").write_text(json.dumps(
                {"schema_version": "1.0.0", "files": [], "sources": {}}))
            pkg = vp.load_package  # noqa - exercise via validate dir
            rep = vp.validate_package_dir(root)
            self.assertEqual(rep["status"], "fail")

if __name__ == "__main__":
    unittest.main()
