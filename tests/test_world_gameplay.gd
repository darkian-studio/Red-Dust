extends GutTest
## Ticket 007: gameplay integration logic — deterministic spawn search
## lands the player on supported terrain outside buildings, the vehicle on
## a valid left-hand lane, and safe-exit candidates validate. (Scene-level
## walk/drive/respawn behaviour is covered by the --world-* headless modes
## in dev_capture.gd; this file covers the pure placement logic in GUT.)

const PKG := "res://world_data/harare_slice_v1"

var _runtime: HarareWorldRuntime
var _reader: WorldPackageReader


func before_each() -> void:
	_reader = WorldPackageReader.new()
	assert_true(_reader.load_index(PKG), _reader.load_error)
	_runtime = HarareWorldRuntime.new()
	_runtime.reader = _reader
	_runtime.network = WorldNetworkAccess.new(_reader)


func after_each() -> void:
	if is_instance_valid(_runtime):
		_runtime.free()


func test_spawn_search_finds_safe_player_and_vehicle() -> void:
	assert_true(_runtime._find_spawn(), str(_runtime.boot_failures))
	assert_ne(_runtime.spawn_lane_id, "", "spawn lane recorded")
	var pen := Vector2(_runtime.spawn_player_position.x, -_runtime.spawn_player_position.z)
	var ph := _reader.height_at_local(pen.x, pen.y)
	assert_false(is_nan(ph), "player spawn supported by terrain")
	assert_false(_runtime.is_point_in_building_en(pen.x, pen.y), "player spawn outside buildings")
	# Walk corridor north is clear (the harness runs 5 s north on foot).
	assert_true(_runtime._corridor_clear_en(pen, Vector2(0, 1), 55.0, 5.0), "55 m walk corridor clear")
	# Vehicle on its lane, heading aligned with lane travel.
	var ven := Vector2(_runtime.spawn_vehicle_transform.origin.x, -_runtime.spawn_vehicle_transform.origin.z)
	var lane := _runtime.network.get_lane(_runtime.spawn_lane_id)
	assert_false(lane.is_empty())
	var lane_hw := float(lane.get("width_m", 3.4)) * 0.5
	assert_lte(_runtime.distance_to_lane_en(_runtime.spawn_lane_id, ven), lane_hw + 0.5, "vehicle within its lane width")
	var fwd_g := -_runtime.spawn_vehicle_transform.basis.z
	var fwd_en := Vector2(fwd_g.x, -fwd_g.z).normalized()
	var pts := _runtime.network.lane_geometry_travel_order(_runtime.spawn_lane_id)
	var best_dot := -2.0
	for i in range(pts.size() - 1):
		var a := Vector2(float(pts[i][0]), float(pts[i][1]))
		var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
		if b.distance_to(ven) < ven.distance_to(a) + 500.0:
			best_dot = maxf(best_dot, fwd_en.dot((b - a).normalized()))
	assert_gt(best_dot, 0.98, "vehicle heading follows lane travel direction")


func test_spawn_lane_is_left_hand() -> void:
	assert_true(_runtime._find_spawn(), str(_runtime.boot_failures))
	var lane := _runtime.network.get_lane(_runtime.spawn_lane_id)
	var seg := _runtime.network.get_segment(str(lane.get("segment_id", "")))
	assert_false(seg.is_empty())
	if str(seg.get("oneway", "none")) == "none" and not bool(lane.get("centre_lane", false)):
		var off := float(lane.get("offset_m", 0.0))
		if str(lane.get("direction", "")) == "forward":
			assert_gt(off, 0.0, "forward spawn lane is on the traveller's left (LH traffic)")
		else:
			assert_lt(off, 0.0, "reverse spawn lane is on the traveller's left (LH traffic)")
	else:
		assert_eq(int(lane.get("travel_sign", 0)), 1 if str(seg.get("oneway", "")) == "forward" else -1, "one-way spawn lane travels legally")


func test_heli_spot_clear() -> void:
	assert_true(_runtime._find_spawn(), str(_runtime.boot_failures))
	var hen := Vector2(_runtime.spawn_heli_position.x, -_runtime.spawn_heli_position.z)
	assert_false(is_nan(_reader.height_at_local(hen.x, hen.y)), "heli spot has terrain")
	assert_false(_runtime.is_point_in_building_en(hen.x, hen.y), "heli spot outside buildings")
	assert_true(_runtime._area_clear_en(hen, 5.0), "heli pad area clear")


func test_safe_exit_candidate_validates() -> void:
	assert_true(_runtime._find_spawn(), str(_runtime.boot_failures))
	var mock := Node3D.new()
	add_child_autofree(mock)
	mock.global_transform = _runtime.spawn_vehicle_transform
	var pos := _runtime.find_safe_exit_position(mock)
	var en := Vector2(pos.x, -pos.z)
	assert_false(is_nan(_reader.height_at_local(en.x, en.y)), "exit candidate on terrain")
	assert_false(_runtime.is_point_in_building_en(en.x, en.y), "exit candidate outside buildings")
	assert_gt(_runtime.spawn_vehicle_transform.origin.distance_to(pos), 1.5, "exit steps clear of the vehicle")
	assert_lt(_runtime.spawn_vehicle_transform.origin.distance_to(pos), 12.0, "exit stays beside the vehicle")


func test_spawn_is_deterministic() -> void:
	assert_true(_runtime._find_spawn())
	var lane1 := _runtime.spawn_lane_id
	var player1 := _runtime.spawn_player_position
	# A second runtime over a fresh reader must choose identically.
	var r2 := WorldPackageReader.new()
	assert_true(r2.load_index(PKG), r2.load_error)
	var rt2 := HarareWorldRuntime.new()
	rt2.reader = r2
	rt2.network = WorldNetworkAccess.new(r2)
	assert_true(rt2._find_spawn())
	assert_eq(rt2.spawn_lane_id, lane1, "same lane chosen deterministically")
	assert_almost_eq(rt2.spawn_player_position.x, player1.x, 0.01)
	assert_almost_eq(rt2.spawn_player_position.z, player1.z, 0.01)
	rt2.free()
