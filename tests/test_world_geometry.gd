extends GutTest
## Ticket 007: runtime geometry — terrain continuity/winding, road widths
## and junction surfacing, level separation, building hole preservation
## (bridged earcut with Delaunay fallback), wall/roof sanity.

const PKG := "res://world_data/harare_slice_v1"

var _reader: WorldPackageReader


func before_each() -> void:
	_reader = WorldPackageReader.new()
	assert_true(_reader.load_index(PKG), _reader.load_error)


func _ring(raw: Array) -> Array:
	return WorldTileBuilder._ring_points(raw)


func test_terrain_adjacent_edge_agreement_raw() -> void:
	assert_true(_reader.load_tile("t2_2"))
	assert_true(_reader.load_tile("t3_2"))
	assert_true(_reader.load_tile("t2_3"))
	for r in range(101):
		var a := _reader.sample_height_raw("t2_2", r, 100)
		var b := _reader.sample_height_raw("t3_2", r, 0)
		assert_almost_eq(a, b, 0.001, "east edge row %d" % r)
		var c := _reader.sample_height_raw("t2_2", 0, r)
		var d := _reader.sample_height_raw("t2_3", 100, r)
		assert_almost_eq(c, d, 0.001, "north edge col %d" % r)


func test_terrain_mesh_winding_and_counts() -> void:
	assert_true(_reader.load_tile("t2_2"))
	var g := WorldTileBuilder.build_geometry(_reader, "t2_2")
	var tris: PackedVector3Array = g["terrain_tris"]
	assert_eq(tris.size(), 20000 * 3, "100x100 quads x2 tris on a full tile")
	assert_eq(int(g["terrain_nodata_count"]), 0, "shipped slice has no no-data samples")
	assert_eq((g["terrain_map_data"] as PackedFloat32Array).size(), 10201, "heightmap data complete")
	# Every terrain triangle winds upward (+Y normal in Godot space).
	var bad := 0
	for i in range(0, tris.size(), 3):
		var n := (tris[i + 1] - tris[i]).cross(tris[i + 2] - tris[i])
		if n.y <= 0.0:
			bad += 1
	assert_eq(bad, 0, "all terrain triangles wind +Y")
	var diag: Dictionary = g["diagnostics"]
	assert_eq(int(diag.get("terrain_quads", -1)), 10000)
	assert_eq(int(diag.get("terrain_skipped_nodata", -1)), 0)


func test_road_geometry_counts_and_widths() -> void:
	assert_true(_reader.load_tile("t2_2"))
	var g := WorldTileBuilder.build_geometry(_reader, "t2_2")
	var diag: Dictionary = g["diagnostics"]
	assert_eq(int(diag.get("road_segments", -1)), 129, "t2_2 segment count from package")
	assert_gt(int(diag.get("junction_count", 0)), 0, "junction fans built")
	assert_gt((g["road_tris"] as PackedVector3Array).size(), 0)
	# Collision ribbons mirror visual ribbons/fans triangle-for-triangle.
	assert_eq((g["road_collision_tris"] as PackedVector3Array).size(), (g["road_tris"] as PackedVector3Array).size())
	# Width spot-check: first segment's ribbon extents must match width_m.
	var tile: Dictionary = _reader.tiles["t2_2"]
	var seg: Dictionary = {}
	for s in tile.get("segments", []):
		var sd: Dictionary = s
		var spts: Array = sd.get("geometry_local", [])
		if spts.size() != 2 or float(sd.get("width_m", 0.0)) <= 2.0:
			continue
		# Both points must lie inside this tile so terrain heights exist
		# without loading neighbours (otherwise the ribbon is skipped).
		var inside := true
		for sp in spts:
			var sa: Array = sp
			if float(sa[0]) < 2000.0 or float(sa[0]) >= 3000.0 or float(sa[1]) < 2000.0 or float(sa[1]) >= 3000.0:
				inside = false
		if inside:
			seg = sd
			break
	assert_false(seg.is_empty(), "found a 2-point straight segment to measure")
	var pts: Array = seg.get("geometry_local", [])
	var a := Vector2(float(pts[0][0]), float(pts[0][1]))
	var b := Vector2(float(pts[1][0]), float(pts[1][1]))
	var dir := (b - a).normalized()
	var nrm := Vector2(-dir.y, dir.x)
	var hw := float(seg.get("width_m", 0.0)) * 0.5
	# Expected ribbon corners in tile-local Godot coords.
	var tx := 2
	var ty := 2
	var corners := [
		Vector3(a.x + nrm.x * hw - float(tx) * 1000.0, 0, -(a.y + nrm.y * hw - float(ty) * 1000.0)),
		Vector3(a.x - nrm.x * hw - float(tx) * 1000.0, 0, -(a.y - nrm.y * hw - float(ty) * 1000.0)),
	]
	# The ribbon's first quad must contain both expected corners (XZ match;
	# heights are terrain-conformed so we compare XZ only).
	var tris: PackedVector3Array = g["road_tris"]
	var found_corners := 0
	for corner in corners:
		var cv: Vector3 = corner
		for v in tris:
			if absf(v.x - cv.x) < 0.01 and absf(v.z - cv.z) < 0.01:
				found_corners += 1
				break
	assert_eq(found_corners, 2, "ribbon corners match source centreline +/- width/2 (segment %s)" % str(seg.get("id", "")))


func test_junction_fans_respect_levels() -> void:
	assert_true(_reader.load_tile("t2_2"))
	# Fabricate two level groups at one 2D node: bridge (level 1) must get
	# its own fan, never merged into the ground (level 0) junction.
	var junctions := {}
	var centre := Vector2(2500.0, 2500.0)
	for level in [0, 1]:
		var key := "nX|%d" % level
		junctions[key] = {"node_id": "nX", "level": level, "pos": centre, "incidents": [
			{"away": Vector2.RIGHT, "hw": 5.0},
			{"away": Vector2.UP, "hw": 5.0},
			{"away": Vector2.LEFT, "hw": 5.0},
		]}
	var out := {"junction_fans": [], "diagnostics": {"junction_count": 0}}
	var tris := PackedVector3Array()
	var colors := PackedColorArray()
	var ctris := PackedVector3Array()
	WorldTileBuilder._build_junction_fans(_reader, junctions, 2, 2, out, tris, colors, ctris)
	assert_eq((out["junction_fans"] as Array).size(), 2, "one fan per level at the same 2D node")
	var levels := []
	for fan in out["junction_fans"]:
		levels.append(int((fan as Dictionary).get("level", -9)))
	levels.sort()
	assert_eq(levels, [0, 1])
	assert_eq(tris.size(), ctris.size(), "visual/collision fan triangles match")


func test_no_connector_crosses_levels() -> void:
	assert_true(_reader.load_tile("t2_2"))
	var tile: Dictionary = _reader.tiles["t2_2"]
	var checked := 0
	for c in tile.get("connectors", []):
		var cd: Dictionary = c
		var from_seg := str(cd.get("from_segment", ""))
		var to_seg := str(cd.get("to_segment", ""))
		var fs: Dictionary = _reader.segment_summaries.get(from_seg, {})
		var ts2: Dictionary = _reader.segment_summaries.get(to_seg, {})
		if fs.is_empty() or ts2.is_empty():
			continue
		assert_eq(int(fs.get("level", 0)), int(ts2.get("level", 0)), "connector %s joins one level only" % str(cd.get("id", "")))
		checked += 1
	assert_gt(checked, 100, "connectors checked")


func test_synthetic_hole_triangulation_area() -> void:
	var outer := [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]
	var hole := [Vector2(4, 4), Vector2(4, 6), Vector2(6, 6), Vector2(6, 4)]  # CW in EN
	var tri := WorldTileBuilder.triangulate_polygon_with_holes(outer, [hole])
	assert_ne(str(tri.get("method", "none")), "none", "synthetic hole must triangulate")
	var pts: Array = tri["points"]
	var idx: PackedInt32Array = tri["indices"]
	assert_gt(idx.size(), 0)
	var area := 0.0
	var hole_packed := PackedVector2Array(hole)
	for t in range(0, idx.size(), 3):
		var pa: Vector2 = pts[idx[t]]
		var pb: Vector2 = pts[idx[t + 1]]
		var pc: Vector2 = pts[idx[t + 2]]
		area += absf((pb.x - pa.x) * (pc.y - pa.y) - (pb.y - pa.y) * (pc.x - pa.x)) * 0.5
		var centroid := (pa + pb + pc) / 3.0
		assert_false(Geometry2D.is_point_in_polygon(centroid, hole_packed), "no roof triangle centroid inside the hole")
	assert_almost_eq(area, 96.0, 0.6, "roof area = outer 100 - hole 4 (hole preserved, not filled)")


func test_real_hole_building_roof_and_walls() -> void:
	assert_true(_reader.load_tile("t2_2"))
	var rec := _reader.get_building_rec("bld:rel:6105039")
	assert_false(rec.is_empty(), "known hole building resolves")
	var outer := _ring(rec.get("footprint_local", []))
	var holes: Array = []
	for h in rec.get("holes_local", []):
		holes.append(_ring(h))
	assert_gt(holes.size(), 0, "building has a courtyard hole in source data")
	var tri := WorldTileBuilder.triangulate_polygon_with_holes(outer, holes)
	assert_ne(str(tri.get("method", "none")), "none", "hole roof triangulates (method=%s)" % str(tri.get("method", "")))
	var pts: Array = tri["points"]
	var idx: PackedInt32Array = tri["indices"]
	var hole_packeds: Array = []
	for h in holes:
		hole_packeds.append(PackedVector2Array(h))
	for t in range(0, idx.size(), 3):
		var centroid: Vector2 = ((pts[idx[t]] as Vector2) + (pts[idx[t + 1]] as Vector2) + (pts[idx[t + 2]] as Vector2)) / 3.0
		for hp in hole_packeds:
			assert_false(Geometry2D.is_point_in_polygon(centroid, hp), "roof triangle inside courtyard hole")
	# Full-tile geometry: hole buildings present, walls vertical, collision present.
	var g := WorldTileBuilder.build_geometry(_reader, "t2_2")
	var diag: Dictionary = g["diagnostics"]
	assert_gt(int(diag.get("buildings_with_holes", 0)), 0, "tile geometry keeps hole buildings")
	assert_eq(str(rec.get("height_provenance", "")), "typology_estimate", "provenance preserved (estimate, not survey)")
	assert_gt((g["building_wall_tris"] as PackedVector3Array).size(), 0)
	assert_gt((g["building_collision_tris"] as PackedVector3Array).size(), 0)
	var walls: PackedVector3Array = g["building_wall_tris"]
	for i in range(0, mini(walls.size(), 3000), 3):
		var n := (walls[i + 1] - walls[i]).cross(walls[i + 2] - walls[i])
		assert_true(n.length() > 0.001, "wall triangles non-degenerate")
		assert_true(absf(n.normalized().y) < 0.99, "wall triangles are vertical quads")
