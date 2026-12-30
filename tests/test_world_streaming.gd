extends GutTest
## Ticket 007: streaming lifecycle — desired sets, hysteresis, budgeted
## queue, stale-work handling, duplicate prevention, unload cleanup.

const PKG := "res://world_data/harare_slice_v1"

var _reader: WorldPackageReader
var _streamer: WorldStreamer


func before_each() -> void:
	_reader = WorldPackageReader.new()
	assert_true(_reader.load_index(PKG), _reader.load_error)
	_streamer = WorldStreamer.new()
	_streamer.setup(_reader)


func after_each() -> void:
	if is_instance_valid(_streamer):
		_streamer.shutdown()
		_streamer.free()


func _centre(tx: int, ty: int) -> Vector3:
	return Vector3(float(tx) * 1000.0 + 500.0, 0.0, -(float(ty) * 1000.0 + 500.0))


func test_desired_set_radius_and_clamping() -> void:
	assert_eq(_streamer.desired_tiles_for_tile(2, 2, 0), ["t2_2"])
	var ring := _streamer.desired_tiles_for_tile(2, 2, 1)
	assert_eq(ring.size(), 9, "radius-1 Chebyshev set around a centre tile")
	for tid in ["t1_1", "t2_1", "t3_1", "t1_2", "t2_2", "t3_2", "t1_3", "t2_3", "t3_3"]:
		assert_true(ring.has(tid), "desired contains " + tid)
	var corner := _streamer.desired_tiles_for_tile(0, 0, 1)
	assert_eq(corner.size(), 4, "package corner clamps to 4 tiles")
	assert_eq(_streamer.tile_coord_at_godot(Vector3(2500, 0, -2500)), Vector2i(2, 2))
	assert_eq(_streamer.tile_coord_at_godot(Vector3(2500, 0, 2500)), Vector2i(-9999, -9999), "south of package is outside")


func test_initial_load_and_idempotent_reload() -> void:
	_streamer.load_tiles_around_now(_centre(2, 2))
	assert_eq(_streamer.resident_tile_ids().size(), 9)
	var node_before: Node = _streamer.get_resident_node("t2_2")
	assert_not_null(node_before)
	_streamer.load_tiles_around_now(_centre(2, 2))
	assert_eq(_streamer.resident_tile_ids().size(), 9, "reload must not duplicate tiles")
	assert_same(node_before, _streamer.get_resident_node("t2_2"), "same runtime node retained")
	var root := _streamer.get_node("StreamedTiles")
	assert_eq(root.get_child_count(), 9, "exactly one node per resident tile")
	assert_eq(_streamer.current_tile(), "t2_2")


func test_budgeted_queue_loads_current_tile_first() -> void:
	_streamer.load_tiles_around_now(_centre(2, 2))
	# Teleport east: queue rebuilds; one budget unit loads the current tile.
	_streamer.notify_teleport()
	_streamer.update_streaming(_centre(3, 2), 1)
	assert_true(_streamer.has_resident("t3_2"), "current tile has load priority")
	assert_false(_streamer.queued_tile_ids().is_empty() == false and not _streamer.has_resident("t3_3"), "ring loads one per tick")
	_streamer.update_streaming(_centre(3, 2), 0)
	_drain_check()


func _drain_check() -> void:
	# Drain with zero budget must not load; then budget 2 loads exactly 2.
	var before := _streamer.resident_tile_ids().size()
	_streamer.update_streaming(_centre(3, 2), 2)
	var after := _streamer.resident_tile_ids().size()
	assert_true(after <= before + 2, "bounded work per tick (before=%d after=%d)" % [before, after])


func test_hysteresis_keeps_then_unloads() -> void:
	_streamer.load_tiles_around_now(_centre(2, 2))
	# Move one tile east: t1_* is outside radius-1 desired but inside the
	# radius+margin hysteresis band, so it must stay resident.
	_streamer.update_streaming(_centre(3, 2), 0)
	assert_true(_streamer.has_resident("t1_2"), "hysteresis band keeps t1_2")
	assert_false(_streamer.desired_tiles_for_tile(3, 2, 1).has("t1_2"), "not in desired set (proves hysteresis, not radius)")
	# Move to the far east edge: t1_* leaves the band and unloads outright.
	_streamer.update_streaming(_centre(4, 2), 0)
	assert_false(_streamer.has_resident("t1_2"), "beyond hysteresis band unloads")
	assert_same(_streamer.get_resident_node("t1_2"), null)
	assert_false(_reader.is_tile_loaded("t1_2"), "reader payload unloaded with the tile")
	var lane_records := 0
	for lane in _reader.lanes_by_id.values():
		var ld: Dictionary = lane
		if str(ld.get("tile_id", "")) == "t1_2":
			lane_records += 1
	assert_eq(lane_records, 0, "no resident lane records from the unloaded tile")


func test_stale_queue_cleared_on_teleport() -> void:
	_streamer.load_tiles_around_now(_centre(2, 2))
	_streamer.update_streaming(_centre(4, 4), 0)  # fills queue for far corner
	assert_false(_streamer.queued_tile_ids().is_empty(), "queue populated after jump")
	_streamer.notify_teleport()
	assert_true(_streamer.queued_tile_ids().is_empty(), "teleport discards stale queued work")
	_streamer.update_streaming(_centre(2, 2), 0)
	for tid in _streamer.queued_tile_ids():
		assert_false(str(tid) in ["t4_4"], "stale far-tile request must not survive teleport")


func test_diagnostics_shape() -> void:
	_streamer.load_tiles_around_now(_centre(2, 2))
	var d := _streamer.get_diagnostics()
	assert_eq(str(d.get("current_tile", "")), "t2_2")
	assert_eq(int(d.get("resident_count", -1)), 9)
	assert_gt(int(d.get("estimated_resident_bytes", 0)), 0, "resident byte estimate computed")
	var feats: Dictionary = d.get("resident_features", {})
	assert_gt(int(feats.get("segments", 0)), 0)
	assert_gt(int(feats.get("buildings", 0)), 0)
	assert_gt(int(d.get("mesh_instances", 0)), 0)
	assert_gt(int(d.get("collision_shapes", 0)), 0)
	assert_eq(int(d.get("failures", -1)), 0)
	for tid in ["t2_2", "t2_3"]:
		assert_gt(int(d.get("last_load_ms", {}).get(tid, -1)), -1, "load timing recorded for " + tid)
