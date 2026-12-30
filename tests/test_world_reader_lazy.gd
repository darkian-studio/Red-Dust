extends GutTest
## Ticket 007: lazy package reader/index — manifest validation, tile index,
## on-demand load/unload, duplicate idempotence, corrupt/missing handling,
## cross-tile ID resolution, terrain orientation + no-data semantics.

const PKG := "res://world_data/harare_slice_v1"

var _reader: WorldPackageReader


func before_each() -> void:
	_reader = WorldPackageReader.new()


func test_index_loads_without_tile_payloads() -> void:
	assert_true(_reader.load_index(PKG), _reader.load_error)
	assert_eq(str(_reader.manifest.get("schema_version", "")), "1.0.0")
	assert_eq(_reader.tile_index.size(), 25, "5x5 tiles indexed")
	assert_true(_reader.tiles.is_empty(), "index must not retain tile payloads")
	assert_true(_reader.segments_by_id.is_empty(), "no resident records after index")
	assert_gt(_reader.lane_summaries.size(), 5000, "lane summaries indexed package-wide")
	assert_gt(_reader.segment_summaries.size(), 2000, "segment summaries indexed")
	assert_gt(_reader.building_summaries.size(), 4000, "building summaries indexed")
	assert_gt(_reader.node_summaries.size(), 1500, "node summaries indexed")
	# Manifest counts must match the index exactly.
	var counts: Dictionary = _reader.manifest.get("feature_counts", {})
	assert_eq(_reader.segment_summaries.size(), int(counts.get("segments", -1)))
	assert_eq(_reader.lane_summaries.size(), int(counts.get("lanes", -1)))
	assert_eq(_reader.building_summaries.size(), int(counts.get("buildings", -1)))
	assert_eq(_reader.node_summaries.size(), int(counts.get("graph_nodes", -1)))
	var connector_count := 0
	for k in _reader.feature_owner.keys():
		if str(k).begins_with("c"):
			connector_count += 1
	assert_eq(connector_count, int(counts.get("connectors", -1)))


func test_tile_index_neighbours_and_bounds() -> void:
	assert_true(_reader.load_index(PKG), _reader.load_error)
	var centre: Dictionary = _reader.tile_index["t2_2"]
	assert_eq(int(centre.get("tx", -1)), 2)
	assert_eq(int(centre.get("ty", -1)), 2)
	var neighbours: Dictionary = centre.get("neighbours", {})
	assert_eq(str(neighbours.get("east", "")), "t3_2")
	assert_eq(str(neighbours.get("north", "")), "t2_3")
	assert_eq(str(neighbours.get("south", "")), "t2_1")
	assert_eq(str(neighbours.get("west", "")), "t1_2")
	var corner: Dictionary = _reader.tile_index["t0_0"]
	var cneigh: Dictionary = corner.get("neighbours", {})
	assert_eq(cneigh.get("west", "x"), null, "west of package is null")
	assert_eq(cneigh.get("south", "x"), null, "south of package is null")


func test_lazy_load_unload_and_duplicate_idempotence() -> void:
	assert_true(_reader.load_index(PKG), _reader.load_error)
	assert_true(_reader.load_tile("t2_2"))
	assert_true(_reader.is_tile_loaded("t2_2"))
	var lane_count := _reader.lanes_by_id.size()
	assert_gt(lane_count, 0)
	var loaded_at := _reader.stat_tile_loads
	assert_true(_reader.load_tile("t2_2"), "second load must be idempotent-ok")
	assert_eq(_reader.stat_tile_loads, loaded_at, "duplicate request must not reload")
	assert_gt(_reader.stat_duplicate_requests, 0, "duplicate request counted")
	assert_eq(_reader.lanes_by_id.size(), lane_count)
	# Unload drops payloads but index identity survives.
	var some_lane := str(_reader.lanes_by_id.keys()[0])
	assert_true(_reader.unload_tile("t2_2"))
	assert_false(_reader.is_tile_loaded("t2_2"))
	assert_false(_reader.lanes_by_id.has(some_lane), "resident lane record dropped on unload")
	assert_false(is_nan(_reader.height_at_local(2500.0, 2500.0)) == false, "height NaN while unloaded")
	assert_eq(_reader.feature_tile(some_lane), "t2_2", "ownership survives unload")
	assert_false(_reader.unload_tile("t2_2"), "second unload is a no-op false")


func test_missing_tile_and_feature_fail_explicitly() -> void:
	assert_true(_reader.load_index(PKG), _reader.load_error)
	assert_false(_reader.load_tile("t9_9"), "unknown tile must fail")
	assert_ne(_reader.load_error, "", "failure must set load_error")
	assert_eq(_reader.feature_tile("no_such_feature"), "")
	assert_true(_reader.get_lane_rec("no_such_feature").is_empty())
	var bad := WorldPackageReader.new()
	assert_false(bad.load_index("res://world_data/does_not_exist"), "missing manifest must fail index")
	assert_ne(bad.load_error, "")


func test_corrupt_terrain_size_rejected() -> void:
	# Minimal user:// fixture: valid manifest+tile JSON, truncated terrain.
	var base := "user://wd_corrupt_fixture"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(base))
	var f := FileAccess.open(base + "/manifest.json", FileAccess.WRITE)
	assert_not_null(f)
	f.store_string(JSON.stringify({
		"schema_version": "1.0.0",
		"tile_size_m": 1000,
		"package_id": "corrupt_fixture",
		"local_frame": {"package_extent_local_m": {"width": 1000, "height": 1000}},
		"tiles": [{"tile_id": "t0_0", "tx": 0, "ty": 0, "bounds_local": {}, "neighbours": {}}],
	}))
	f.close()
	DirAccess.make_dir_recursive_absolute(base + "/tiles")
	DirAccess.make_dir_recursive_absolute(base + "/terrain")
	var tf := FileAccess.open(base + "/tiles/t0_0.json", FileAccess.WRITE)
	tf.store_string(JSON.stringify({
		"tile_id": "t0_0", "tx": 0, "ty": 0,
		"terrain": {"samples_x": 101, "samples_y": 101,
			"file": "terrain/t0_0.heightfield.f32bin", "nodata_file": "terrain/t0_0.nodata.u8bin"},
		"segments": [], "lanes": [], "connectors": [], "buildings": [], "graph_nodes": [], "pedestrian": [],
	}))
	tf.close()
	var vf := FileAccess.open(base + "/terrain/t0_0.heightfield.f32bin", FileAccess.WRITE)
	vf.store_buffer(PackedByteArray([1, 2, 3]))  # truncated: must be 101*101*4
	vf.close()
	var mf := FileAccess.open(base + "/terrain/t0_0.nodata.u8bin", FileAccess.WRITE)
	mf.store_buffer(PackedByteArray([0, 0, 0]))
	mf.close()
	var r := WorldPackageReader.new()
	assert_true(r.load_index(base), r.load_error)
	assert_false(r.load_tile("t0_0"), "truncated terrain must be rejected")
	assert_true(r.load_error.contains("size mismatch"), "error names the problem: " + r.load_error)
	assert_false(r.is_tile_loaded("t0_0"), "failed tile must not become resident")


func test_cross_tile_id_resolution() -> void:
	assert_true(_reader.load_index(PKG), _reader.load_error)
	assert_true(_reader.load_tile("t2_2"))
	var network := WorldNetworkAccess.new(_reader)
	# Find a connector in t2_2 whose to-lane is owned by another tile.
	var found := ""
	var found_lane := ""
	for c in _reader.connectors:
		var cd: Dictionary = c
		var tl := str(cd.get("to_lane", ""))
		if _reader.feature_tile(tl) != "" and _reader.feature_tile(tl) != "t2_2":
			found = str(cd.get("id", ""))
			found_lane = tl
			break
	assert_ne(found, "", "expected a cross-tile connector in t2_2")
	assert_false(_reader.lanes_by_id.has(found_lane), "to-lane must start unloaded")
	var lane := network.get_lane(found_lane)
	assert_false(lane.is_empty(), "network access resolves cross-tile lane")
	assert_eq(str(lane.get("id", "")), found_lane)
	var conn := network.get_connector(found)
	assert_eq(str(conn.get("to_lane", "")), found_lane)
	# Legal connectors via index, successors reciprocal with lane records.
	var from_lane := str(conn.get("from_lane", ""))
	assert_true((network.legal_connectors_from_lane(from_lane) as Array).has(found))
	assert_gt(network.lane_successors(from_lane).size(), 0)


func test_terrain_orientation_known_point_and_nodata() -> void:
	assert_true(_reader.load_index(PKG), _reader.load_error)
	# CBD point lives in t2_2; unloaded -> explicit NAN (never invented 0).
	assert_true(is_nan(_reader.height_at_local(2411.3, 2571.6)), "unloaded tile height must be NAN")
	var h := _reader.ensure_height_at_local(2411.3, 2571.6)
	assert_false(is_nan(h))
	assert_almost_eq(h, 1487.84, 1.5, "pinned Python-validator height at CBD point")
	# Outside the package -> NAN, both directions.
	assert_true(is_nan(_reader.height_at_local(-50.0, 2500.0)))
	assert_true(is_nan(_reader.height_at_local(2500.0, 6000.0)))
	# Exact package-max edge resolves to the last tile's edge sample.
	var edge := _reader.ensure_height_at_local(5000.0, 2500.0)
	assert_false(is_nan(edge), "package east edge must sample the last tile")


func test_deterministic_tile_order() -> void:
	assert_true(_reader.load_index(PKG), _reader.load_error)
	_reader.load_tile("t3_1")
	_reader.load_tile("t0_0")
	_reader.load_tile("t2_2")
	assert_eq(_reader.loaded_tile_ids(), ["t0_0", "t3_1", "t2_2"], "(ty,tx) deterministic order")
	assert_eq(_reader.tile_id_at_local(2500.0, 2500.0), "t2_2")
	assert_eq(_reader.tile_id_at_godot(Vector3(2500.0, 0.0, -2500.0)), "t2_2", "+Z is south")
	assert_eq(_reader.tile_id_at_local(5000.0, 5000.0), "t4_4")
	assert_eq(_reader.tile_id_at_local(-1.0, 100.0), "", "outside west")
