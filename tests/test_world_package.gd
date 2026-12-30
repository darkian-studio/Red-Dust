extends GutTest
## Ticket 006: the Godot-side reader (scripts/world_package_reader.gd) must
## load the generated Harare package through the shared schema contract.

var _reader: WorldPackageReader


func before_each() -> void:
	_reader = WorldPackageReader.new()
	assert_true(_reader.load_package("res://world_data/harare_slice_v1"), _reader.load_error)


func test_manifest_schema_recognised() -> void:
	assert_eq(str(_reader.manifest.get("schema_version", "")), "1.0.0")
	assert_true(_reader.manifest.has("sources"), "manifest must carry source provenance")
	assert_true(str(_reader.manifest.get("attribution", {}).get("osm", "")).contains("OpenStreetMap"))


func test_real_slice_counts() -> void:
	assert_gt(_reader.segments_by_id.size(), 500, "segments")
	assert_gt(_reader.lanes_by_id.size(), _reader.segments_by_id.size(), "lanes > segments")
	assert_gt(_reader.connectors.size(), 100, "connectors")
	assert_gt(_reader.buildings.size(), 500, "buildings")
	assert_gt(_reader.graph_nodes_by_id.size(), 500, "graph nodes")


func test_terrain_height_at_cbd() -> void:
	var h := _reader.height_at_local(2411.3, 2571.6)
	assert_false(is_nan(h), "CBD sample must be finite")
	assert_between(h, 1400.0, 1560.0)
	# Pinned against the SRTM source sample at the same lon/lat (1488 m at
	# 31.033E,-17.825) and the Python validator's height_at (1487.84 m).
	assert_almost_eq(h, 1487.84, 1.5)


func test_left_hand_offsets_and_oneway() -> void:
	var checked := 0
	for lane in _reader.lanes_by_id.values():
		var seg: Dictionary = _reader.segments_by_id.get(str(lane.get("segment_id", "")), {})
		var off := float(lane.get("offset_m", 0.0))
		if str(seg.get("oneway", "none")) == "none":
			if bool(lane.get("centre_lane", false)):
				continue
			if str(lane.get("direction", "")) == "forward":
				assert_gt(off, 0.0, "forward lane must be on traveller's left")
			else:
				assert_lt(off, 0.0, "reverse lane must be on traveller's left")
			checked += 1
		else:
			var want := 1 if str(seg.get("oneway", "")) == "forward" else -1
			assert_eq(int(lane.get("travel_sign", 0)), want, "one-way direction respected")
	assert_gt(checked, 100, "two-way lanes checked")


func test_connector_reciprocity() -> void:
	var succ := {}
	for c in _reader.connectors:
		var from_id := str(c.get("from_lane", ""))
		var to_id := str(c.get("to_lane", ""))
		assert_true(_reader.lanes_by_id.has(from_id), "connector from-lane exists")
		assert_true(_reader.lanes_by_id.has(to_id), "connector to-lane exists")
		if not succ.has(from_id):
			succ[from_id] = []
		(succ[from_id] as Array).append(to_id)
	for lane_id in succ.keys():
		var lane: Dictionary = _reader.lanes_by_id[lane_id]
		assert_eq(PackedStringArray(lane.get("successors", [])).size(), PackedStringArray(succ[lane_id]).size())
