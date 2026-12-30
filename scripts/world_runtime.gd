class_name HarareWorldRuntime
extends Node3D
## Ticket 007 production Harare world runtime (in group "harare_world").
## Owns the package reader/streamer lifecycle for the production scene
## (scenes/world.tscn), chooses and applies safe spawns on the real
## geographic slice, places the helicopter, builds package-edge boundary
## collision, and exposes the services gameplay integration needs:
## safe vehicle-exit placement, player respawn, building point tests and
## runtime validation for the headless checks.
##
## Spawn selection is a deterministic search over the package-wide lane
## index (no hard-coded grid coordinates): a northbound lane segment that
## crosses a horizontal tile boundary, is straight enough for the
## existing drive assertions, and passes terrain/building corridor
## checks for player walk, vehicle drive/boost and helicopter placement.
## The chosen lane ID and transforms are printed at boot and recorded in
## diagnostics. If no candidate passes, boot fails loudly (exit path via
## validation failures) rather than falling back to grid coordinates.

const HELI_SCRIPT := preload("res://scripts/heli.gd")

@export var player_path: NodePath = "../Player"
@export var car_path: NodePath = "../Car"
@export var pickup_path: NodePath = "../Pickup"
@export var kombi_path: NodePath = "../Kombi"
@export var truck_path: NodePath = "../Truck"
@export var spawn_helicopter := true
@export var spawn_roster := true

var reader: WorldPackageReader
var streamer: WorldStreamer
var network: WorldNetworkAccess

var spawn_lane_id := ""
var spawn_vehicle_transform := Transform3D.IDENTITY
var spawn_player_position := Vector3.ZERO
var spawn_heli_position := Vector3.ZERO
## Ticket 008: category id -> lane transform for pickup/kombi/truck.
var roster_spawn_transforms: Dictionary = {}
var roster_spawn_lanes: Dictionary = {}
var roster_fallback_used := false
var heli: Node = null
var ready_ok := false
var boot_failures: Array[String] = []

var _player: Node3D
var _car: Node3D


func _ready() -> void:
	add_to_group("harare_world")
	reader = WorldPackageReader.new()
	var t0 := Time.get_ticks_msec()
	if not reader.load_index(streamer_package_dir()):
		boot_failures.append("package index failed: " + reader.load_error)
		push_error("HarareWorld: " + reader.load_error)
		return
	var index_ms := Time.get_ticks_msec() - t0
	network = WorldNetworkAccess.new(reader)
	streamer = $WorldStreamer as WorldStreamer
	if streamer == null:
		streamer = WorldStreamer.new()
		streamer.name = "WorldStreamer"
		add_child(streamer)
	streamer.setup(reader)
	# Deterministic spawn search over the real lane graph.
	if not _find_spawn():
		push_error("HarareWorld: no safe spawn candidate passed corridor checks")
		return
	# Ticket 008: distinct nearby lanes for pickup/kombi/truck (sedan keeps
	# the Ticket 007 lane/corridor exactly as the regression baseline).
	if spawn_roster and not _find_roster_spawns():
		push_error("HarareWorld: roster spawn search failed: %s" % str(boot_failures))
		return
	_player = get_node_or_null(player_path) as Node3D
	_car = get_node_or_null(car_path) as Node3D
	# Synchronous initial neighbourhood so spawns rest on real collision.
	streamer.load_tiles_around_now(spawn_player_position)
	_apply_spawns()
	_build_package_boundary()
	_cleanup_stray_tiles()
	ready_ok = true
	print("HARAREWORLD boot ok index_ms=%d lane=%s player=%v vehicle=%v heli=%v resident=%s" % [
		index_ms, spawn_lane_id, spawn_player_position, spawn_vehicle_transform.origin,
		spawn_heli_position, str(streamer.resident_tile_ids())])
	streamer.print_diagnostics()


func streamer_package_dir() -> String:
	# The streamer node carries the package path export; default matches
	# the shipped package. (Reader is created before streamer setup, so
	# read the export off the tscn-configured child if present.)
	var s := get_node_or_null("WorldStreamer") as WorldStreamer
	if s != null and s.package_dir != "":
		return s.package_dir
	return "res://world_data/harare_slice_v1"


func _apply_spawns() -> void:
	if _car != null:
		_car.global_transform = spawn_vehicle_transform
		# car.gd captures its spawn transform in its own _ready, whose
		# sibling order vs this node is not guaranteed; pin it explicitly
		# so respawn returns to the Harare lane, never grid coordinates.
		_car.set("_spawn_transform", spawn_vehicle_transform)
	for path in [pickup_path, kombi_path, truck_path]:
		var node := get_node_or_null(path) as Node3D
		if node == null:
			continue
		var vid := ""
		if node is ControllableVehicleBody:
			vid = (node as ControllableVehicleBody).vehicle_type_id
		if vid != "" and roster_spawn_transforms.has(vid):
			var tf: Transform3D = roster_spawn_transforms[vid]
			node.global_transform = tf
			node.set("_spawn_transform", tf)
	if _player != null:
		_player.global_position = spawn_player_position
		_player.set("velocity", Vector3.ZERO)
	if spawn_helicopter:
		# The world root is still setting up its children during this
		# node's _ready, so adding a sibling now fails. Create + add the
		# helicopter in a deferred call (creating it there too means a
		# freed-before-idle runtime leaks no orphan node). The helicopter
		# contract defaults to inactive, so game.gd's vehicle-scan timing
		# does not matter.
		call_deferred("_spawn_heli_deferred")


func _spawn_heli_deferred() -> void:
	if get_parent() == null:
		return
	heli = HELI_SCRIPT.new()
	heli.name = "Heli"
	(heli as Node3D).position = spawn_heli_position
	(heli as Node3D).rotation.y = 0.0  # nose north (-Z world), fly-test facing
	get_parent().add_child(heli)


func _cleanup_stray_tiles() -> void:
	# Spawn search may have loaded payloads outside the resident streamed
	# set; unload those (nodes were never built for them).
	for tid in reader.loaded_tile_ids():
		if not streamer.has_resident(str(tid)):
			reader.unload_tile(str(tid))


func _build_package_boundary() -> void:
	# Package-edge collision (invisible): the slice is a boundary, not an
	# infinite world (Ticket 007 §12.7). Walls sit just OUTSIDE the extent
	# so no traversable ground is removed.
	var ext := reader.package_extent_m()
	var body := StaticBody3D.new()
	body.name = "PackageBoundary"
	var mid_y := 1500.0
	var wall_h := 400.0
	var specs := [
		[Vector3(-2.0, mid_y, -ext.y * 0.5), Vector3(4.0, wall_h, ext.y + 8.0)],
		[Vector3(ext.x + 2.0, mid_y, -ext.y * 0.5), Vector3(4.0, wall_h, ext.y + 8.0)],
		[Vector3(ext.x * 0.5, mid_y, 2.0), Vector3(ext.x + 8.0, wall_h, 4.0)],
		[Vector3(ext.x * 0.5, mid_y, -ext.y - 2.0), Vector3(ext.x + 8.0, wall_h, 4.0)],
	]
	for spec in specs:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = spec[1]
		cs.shape = box
		cs.position = spec[0]
		body.add_child(cs)
	add_child(body)


# --- deterministic spawn search ------------------------------------------------

func _find_spawn() -> bool:
	var candidates: Array = []
	for lane_id in reader.lane_summaries.keys():
		var s: Dictionary = reader.lane_summaries[lane_id]
		var seg: Dictionary = reader.segment_summaries.get(str(s.get("segment_id", "")), {})
		if not (str(seg.get("road_class", "")) in ["trunk", "primary", "secondary", "tertiary", "residential"]):
			continue
		var from_pt: Array = s.get("from_local", [])
		var to_pt: Array = s.get("to_local", [])
		if from_pt.size() < 2 or to_pt.size() < 2:
			continue
		var d := Vector2(float(to_pt[0]) - float(from_pt[0]), float(to_pt[1]) - float(from_pt[1]))
		var length := float(s.get("length_m", 0.0))
		if length < 70.0:
			continue
		# Travel must be near-north so the unchanged drive harness's
		# world -Z expectation and cross-axis bounds hold (straightness
		# and local heading are checked precisely on geometry below).
		var ratio := absf(d.x) / maxf(length, 1.0)
		if d.y <= 0.0 or ratio > 0.08:
			continue
		var boundary := -1.0
		for b in [1000.0, 2000.0, 3000.0, 4000.0]:
			if float(from_pt[1]) < b and float(to_pt[1]) >= b:
				boundary = b
				break
		if boundary < 0.0:
			continue
		candidates.append({"lane_id": str(lane_id), "length": length, "boundary": boundary, "ratio": ratio})
	# Straightest-heading candidates first (drive-harness cross-axis),
	# then longest, then lane ID — fully deterministic.
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["ratio"]), float(b["ratio"])):
			return float(a["ratio"]) < float(b["ratio"])
		if not is_equal_approx(float(a["length"]), float(b["length"])):
			return float(a["length"]) > float(b["length"])
		return str(a["lane_id"]) < str(b["lane_id"]))
	for cand in candidates:
		if _try_candidate(str(cand["lane_id"]), float(cand["boundary"])):
			return true
	boot_failures.append("spawn search: %d boundary-crossing northbound candidates, none passed corridor checks" % candidates.size())
	return false


func _try_candidate(lane_id: String, boundary_y: float) -> bool:
	var lane := network.get_lane(lane_id)
	if lane.is_empty():
		print("spawn cand %s: lane unresolved" % lane_id)
		return false
	var pts := network.lane_geometry_travel_order(lane_id)
	if pts.size() < 2:
		print("spawn cand %s: no geometry" % lane_id)
		return false
	# Straightness: every geometry point within 2.0 m of the start->end line.
	var p0 := Vector2(float(pts[0][0]), float(pts[0][1]))
	var p1 := Vector2(float(pts[pts.size() - 1][0]), float(pts[pts.size() - 1][1]))
	var axis := (p1 - p0)
	if axis.length() < 1.0:
		print("spawn cand %s: degenerate" % lane_id)
		return false
	axis = axis.normalized()
	var perp := Vector2(-axis.y, axis.x)
	for p in pts:
		var pv := Vector2(float(p[0]), float(p[1]))
		if absf((pv - p0).dot(perp)) > 3.0:
			print("spawn cand %s: not straight (dev %.2f)" % [lane_id, absf((pv - p0).dot(perp))])
			return false
	# Arc-length positions: boundary crossing, spawn 35 m before it.
	var total := 0.0
	var s_cross := -1.0
	for i in range(pts.size() - 1):
		var a := Vector2(float(pts[i][0]), float(pts[i][1]))
		var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
		var seg_len := a.distance_to(b)
		if s_cross < 0.0 and a.y < boundary_y and b.y >= boundary_y and seg_len > 0.0:
			s_cross = total + seg_len * (boundary_y - a.y) / (b.y - a.y)
		total += seg_len
	var s_spawn_early := maxf(3.0, s_cross - 35.0)
	if s_cross - s_spawn_early < 8.0:
		print("spawn cand %s: crossing too soon %.1f" % [lane_id, s_cross])
		return false
	var t_spawn := clampf(s_spawn_early / total, 0.0, 1.0)
	# Local heading at the spawn arc position must be near-north too: the
	# drive harness holds only throttle (no steering), so launch heading
	# deviation becomes cross-axis drift.
	var s_spawn := s_spawn_early
	var acc2 := 0.0
	var local_ok := false
	for i in range(pts.size() - 1):
		var a2 := Vector2(float(pts[i][0]), float(pts[i][1]))
		var b2 := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
		var sl := a2.distance_to(b2)
		if acc2 + sl >= s_spawn and sl > 0.0:
			var ld := (b2 - a2) / sl
			local_ok = ld.y > 0.0 and absf(ld.x) < 0.03
			break
		acc2 += sl
	if not local_ok:
		print("spawn cand %s: local heading not near-north" % lane_id)
		return false
	var v_tf := network.place_on_lane(lane_id, t_spawn, 0.6)
	if is_nan(v_tf.origin.y):
		print("spawn cand %s: vehicle height NaN" % lane_id)
		return false
	spawn_lane_id = lane_id
	spawn_vehicle_transform = v_tf
	var v_en := Vector2(v_tf.origin.x, -v_tf.origin.z)
	# Drive/boost corridor: straight along the vehicle's launch heading
	# 280 m from the vehicle centre (the harness holds only throttle).
	var fwd_g := -v_tf.basis.z
	var corridor_dir := Vector2(fwd_g.x, -fwd_g.z).normalized()
	if not _corridor_clear_en(v_en, corridor_dir, 280.0, 5.0):
		print("spawn cand %s: drive corridor blocked" % lane_id)
		return false
	# Player spawn: roadside offsets beside the vehicle, need own 55 m
	# northward walk corridor + a nearby clear helicopter spot.
	var right := v_tf.basis.x
	right.y = 0.0
	right = right.normalized()
	var offsets := [-5.0, 5.0, -8.0, 8.0, -11.0, 11.0]
	for off in offsets:
		var cand_pos: Vector3 = v_tf.origin + right * float(off)
		var en := Vector2(cand_pos.x, -cand_pos.z)
		var h := reader.ensure_height_at_local(en.x, en.y)
		if is_nan(h):
			continue
		if is_point_in_building_en(en.x, en.y):
			continue
		if not _corridor_clear_en(en, Vector2(0, 1), 55.0, 5.0):
			continue
		var heli_en := en + Vector2(14.0, 4.0)
		var hh := reader.ensure_height_at_local(heli_en.x, heli_en.y)
		if is_nan(hh) or not _area_clear_en(heli_en, 5.0):
			continue
		spawn_player_position = Vector3(en.x, h + 0.4, -en.y)
		spawn_heli_position = Vector3(heli_en.x, hh + 1.2, -heli_en.y)
		return true
	return false


## Ticket 008 roster spawns: one distinct nearby northbound lane per extra
## category (pickup/kombi/truck), sorted by distance from the player spawn
## then straightness then lane ID (deterministic). Each placement must
## pass terrain/building corridor checks along its launch heading and sit
## clear of the sedan spawn and the other roster vehicles. Fallback (only
## if the lane search exhausts): same-lane slots ahead of the sedan —
## flagged in diagnostics because that blocks the sedan corridor.
func _find_roster_spawns() -> bool:
	roster_spawn_transforms.clear()
	roster_spawn_lanes.clear()
	var spawn_lane := network.get_lane(spawn_lane_id)
	var spawn_segment := str(spawn_lane.get("segment_id", ""))
	var player_en := Vector2(spawn_player_position.x, -spawn_player_position.z)
	var candidates: Array = []
	for lane_id in reader.lane_summaries.keys():
		var s: Dictionary = reader.lane_summaries[lane_id]
		var seg: Dictionary = reader.segment_summaries.get(str(s.get("segment_id", "")), {})
		if not (str(seg.get("road_class", "")) in ["trunk", "primary", "secondary", "tertiary", "residential"]):
			continue
		if str(s.get("segment_id", "")) == spawn_segment or str(lane_id) == spawn_lane_id:
			continue
		var from_pt: Array = s.get("from_local", [])
		var to_pt: Array = s.get("to_local", [])
		if from_pt.size() < 2 or to_pt.size() < 2:
			continue
		var d := Vector2(float(to_pt[0]) - float(from_pt[0]), float(to_pt[1]) - float(from_pt[1]))
		var length := float(s.get("length_m", 0.0))
		if length < 50.0 or d.y <= 0.0 or absf(d.x) / maxf(length, 1.0) > 0.12:
			continue
		var start_en := Vector2(float(from_pt[0]), float(from_pt[1]))
		candidates.append({"lane_id": str(lane_id), "segment_id": str(s.get("segment_id", "")),
			"ratio": absf(d.x) / maxf(length, 1.0), "dist": start_en.distance_to(player_en)})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["dist"]), float(b["dist"])):
			return float(a["dist"]) < float(b["dist"])
		if not is_equal_approx(float(a["ratio"]), float(b["ratio"])):
			return float(a["ratio"]) < float(b["ratio"])
		return str(a["lane_id"]) < str(b["lane_id"]))
	var used_segments := {spawn_segment: true}
	for vid in ["pickup", "kombi", "truck"]:
		var placed := false
		for cand in candidates:
			if used_segments.has(str(cand["segment_id"])):
				continue
			var tf := _roster_lane_transform(str(cand["lane_id"]))
			if is_nan(tf.origin.x):
				continue
			if tf.origin.distance_to(spawn_vehicle_transform.origin) < 15.0:
				continue
			var clash := false
			for other_tf_v in roster_spawn_transforms.values():
				if tf.origin.distance_to((other_tf_v as Transform3D).origin) < 12.0:
					clash = true
					break
			if clash:
				continue
			roster_spawn_transforms[vid] = tf
			roster_spawn_lanes[vid] = str(cand["lane_id"])
			used_segments[str(cand["segment_id"])] = true
			placed = true
			break
		if not placed:
			boot_failures.append("roster spawn: no lane found for %s" % vid)
	if roster_spawn_transforms.size() == 3:
		print("HARAREWORLD roster spawns: %s" % str(roster_spawn_lanes))
		return true
	# Fallback: slots ahead of the sedan on the spawn lane (flagged).
	roster_fallback_used = true
	var pts := network.lane_geometry_travel_order(spawn_lane_id)
	var total := 0.0
	for i in range(pts.size() - 1):
		total += Vector2(float(pts[i][0]), float(pts[i][1])).distance_to(Vector2(float(pts[i + 1][0]), float(pts[i + 1][1])))
	var sedan_en := Vector2(spawn_vehicle_transform.origin.x, -spawn_vehicle_transform.origin.z)
	var s_sedan := _arc_position_of_point_en(pts, sedan_en)
	var slot := 1
	for vid in ["pickup", "kombi", "truck"]:
		if roster_spawn_transforms.has(vid):
			continue
		var s := s_sedan + 14.0 * float(slot)
		slot += 1
		if s > total - 5.0:
			continue
		var tf2 := network.place_on_lane(spawn_lane_id, clampf(s / maxf(total, 1.0), 0.0, 1.0), 0.6)
		if not is_nan(tf2.origin.x):
			roster_spawn_transforms[vid] = tf2
			roster_spawn_lanes[vid] = spawn_lane_id
	if roster_spawn_transforms.size() == 3:
		print("HARAREWORLD roster spawns (fallback same-lane): %s" % str(roster_spawn_lanes))
		return true
	return false


func _roster_lane_transform(lane_id: String) -> Transform3D:
	var pts := network.lane_geometry_travel_order(lane_id)
	if pts.size() < 2:
		return Transform3D(Basis.IDENTITY, Vector3(NAN, NAN, NAN))
	var p0 := Vector2(float(pts[0][0]), float(pts[0][1]))
	var p1 := Vector2(float(pts[pts.size() - 1][0]), float(pts[pts.size() - 1][1]))
	var axis := (p1 - p0)
	if axis.length() < 1.0:
		return Transform3D(Basis.IDENTITY, Vector3(NAN, NAN, NAN))
	axis = axis.normalized()
	var perp := Vector2(-axis.y, axis.x)
	for p in pts:
		var pv := Vector2(float(p[0]), float(p[1]))
		if absf((pv - p0).dot(perp)) > 3.0:
			return Transform3D(Basis.IDENTITY, Vector3(NAN, NAN, NAN))
	var total := 0.0
	for i in range(pts.size() - 1):
		total += Vector2(float(pts[i][0]), float(pts[i][1])).distance_to(Vector2(float(pts[i + 1][0]), float(pts[i + 1][1])))
	if total < 20.0:
		return Transform3D(Basis.IDENTITY, Vector3(NAN, NAN, NAN))
	var s := clampf(25.0, 8.0, total - 8.0)
	var tf := network.place_on_lane(lane_id, s / total, 0.6)
	if is_nan(tf.origin.x):
		return tf
	var fwd_g := -tf.basis.z
	var dir_en := Vector2(fwd_g.x, -fwd_g.z).normalized()
	if dir_en.y < 0.9:
		return Transform3D(Basis.IDENTITY, Vector3(NAN, NAN, NAN))
	var en := Vector2(tf.origin.x, -tf.origin.z)
	if not _corridor_clear_en(en, dir_en, 70.0, 5.0) or not _area_clear_en(en, 2.5):
		return Transform3D(Basis.IDENTITY, Vector3(NAN, NAN, NAN))
	return tf


static func _arc_position_of_point_en(pts: Array, point_en: Vector2) -> float:
	var total := 0.0
	var best := INF
	var best_s := 0.0
	for i in range(pts.size() - 1):
		var a := Vector2(float(pts[i][0]), float(pts[i][1]))
		var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
		var seg_len := a.distance_to(b)
		var ab := b - a
		var t := 0.0
		if ab.length_squared() > 0.0:
			t = clampf((point_en - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var d := point_en.distance_to(a + ab * t)
		if d < best:
			best = d
			best_s = total + seg_len * t
		total += seg_len
	return best_s


func _corridor_clear_en(start_en: Vector2, dir_en: Vector2, length: float, step: float) -> bool:
	var n := int(length / step)
	for i in range(n + 1):
		var p := start_en + dir_en * (float(i) * step)
		if is_nan(reader.ensure_height_at_local(p.x, p.y)):
			return false
		if is_point_in_building_en(p.x, p.y):
			return false
	return true


func _area_clear_en(centre_en: Vector2, radius: float) -> bool:
	for dx in [-radius, 0.0, radius]:
		for dy in [-radius, 0.0, radius]:
			var p := centre_en + Vector2(dx, dy)
			if is_nan(reader.ensure_height_at_local(p.x, p.y)):
				return false
			if is_point_in_building_en(p.x, p.y):
				return false
	return true


## Precise point-in-building test (EN metres) over loaded building payloads.
## Index bounds pre-filter every building; exact footprint/hole rings decide.
func is_point_in_building_en(x: float, y: float) -> bool:
	# Ensure the owning tile payload is resident so its buildings are seen.
	var tid := reader.tile_id_at_local(x, y)
	if tid != "" and not reader.is_tile_loaded(tid):
		reader.load_tile(tid)
	# Bounds prefilter from the package index summaries (precise rings
	# decide only inside a candidate's bounds rect).
	var rect_hits: Dictionary = {}
	for bid in reader.building_summaries.keys():
		var bs: Dictionary = reader.building_summaries[bid]
		var bb: Array = bs.get("bounds_local", [])
		if bb.size() == 4 and x >= float(bb[0]) and x <= float(bb[2]) and y >= float(bb[1]) and y <= float(bb[3]):
			rect_hits[str(bid)] = true
	for rec in reader.buildings:
		var bd: Dictionary = rec
		if not rect_hits.has(str(bd.get("id", ""))):
			continue
		var fp: Array = bd.get("footprint_local", [])
		if fp.size() < 3:
			continue
		if not _point_in_ring(Vector2(x, y), fp):
			continue
		var in_hole := false
		for h in bd.get("holes_local", []):
			if _point_in_ring(Vector2(x, y), h):
				in_hole = true
				break
		if not in_hole:
			return true
	return false


static func _point_in_ring(pt: Vector2, ring: Array) -> bool:
	var packed := PackedVector2Array()
	for p in ring:
		var pa: Array = p
		if pa.size() >= 2:
			packed.append(Vector2(float(pa[0]), float(pa[1])))
	if packed.size() >= 2 and packed[0].distance_to(packed[packed.size() - 1]) < 0.001:
		packed.remove_at(packed.size() - 1)
	if packed.size() < 3:
		return false
	return Geometry2D.is_point_in_polygon(pt, packed)


func distance_to_lane_en(lane_id: String, en: Vector2) -> float:
	var pts := network.lane_geometry_travel_order(lane_id)
	var best := INF
	for i in range(pts.size() - 1):
		var a := Vector2(float(pts[i][0]), float(pts[i][1]))
		var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
		best = minf(best, _point_segment_distance(en, a, b))
	return best


static func _point_segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := 0.0
	if ab.length_squared() > 0.0:
		t = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)


# --- gameplay services ---------------------------------------------------------

func respawn_player() -> bool:
	if _player == null or not ready_ok:
		return false
	_player.global_position = spawn_player_position
	if _player is OnFootPlayer:
		(_player as OnFootPlayer).reset_locomotion()
	else:
		_player.set("velocity", Vector3.ZERO)
	streamer.notify_teleport()
	streamer.load_tiles_around_now(spawn_player_position)
	return true


## Collision/terrain-aware vehicle exit position (game.gd calls this).
## Ticket 008: candidates come from the vehicle's roster config (driver
## side first — RHD for Zimbabwe LHT — offsets scaled to its collision
## proxy). Pass 1 is strict: finite terrain, outside every building
## footprint, ground within a short downward ray, player capsule clear
## of all other collision (vehicle excluded by RID), and clear of the
## vehicle proxy itself. Pass 2 drops only the physics probes (offline
## queries) so terrain/footprint safety still decides. Legacy offset is
## the last resort only.
func find_safe_exit_position(vehicle: Node3D) -> Vector3:
	var cfg: Dictionary = VehicleRoster.get_config("sedan")
	if vehicle is ControllableVehicleBody:
		cfg = (vehicle as ControllableVehicleBody).get_vehicle_config()
	var candidates := VehicleRoster.exit_candidates(vehicle.global_transform, cfg)
	for strict in [true, false]:
		for cand in candidates:
			var en := Vector2(cand.x, -cand.z)
			var h := reader.height_at_local(en.x, en.y)
			if is_nan(h):
				h = reader.ensure_height_at_local(en.x, en.y)
			if is_nan(h):
				continue
			if is_point_in_building_en(en.x, en.y):
				continue
			var pos := Vector3(en.x, h + 0.4, -en.y)
			if VehicleRoster.is_point_inside_vehicle(pos, vehicle.global_transform, cfg, 0.35):
				continue
			if not strict:
				return pos
			if _ground_within(pos, 4.0) and _capsule_clear(pos, vehicle):
				return pos
	var right := Vector3(vehicle.global_transform.basis.x.x, 0.0, vehicle.global_transform.basis.x.z).normalized()
	return vehicle.global_position + right * 2.4 + Vector3.UP * 0.4


## Physics capsule (player-sized) at an exit candidate must hit nothing
## we did not exclude (the exiting vehicle). Unavailable space = clear
## by documented fallback to the terrain/building checks above.
func _capsule_clear(pos: Vector3, vehicle: Node3D) -> bool:
	if not is_inside_tree():
		return true
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return true
	var query := PhysicsShapeQueryParameters3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.7
	query.shape = capsule
	query.transform = Transform3D(Basis.IDENTITY, pos + Vector3.UP * 0.9)
	query.collision_mask = 0xFFFFFFFF
	if vehicle is CollisionObject3D:
		query.exclude = [(vehicle as CollisionObject3D).get_rid()]
	return space.intersect_shape(query).is_empty()


func _ground_within(pos: Vector3, depth: float) -> bool:
	if not is_inside_tree():
		return true  # occupancy/terrain checks above already passed
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return true
	var query := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.0, pos - Vector3.UP * depth)
	query.collision_mask = 0xFFFFFFFF
	return not space.intersect_ray(query).is_empty()


# --- validation / diagnostics --------------------------------------------------

func get_diagnostics() -> Dictionary:
	var d := {}
	if streamer != null:
		d = streamer.get_diagnostics()
	d["ready_ok"] = ready_ok
	d["boot_failures"] = boot_failures.duplicate()
	d["spawn_lane_id"] = spawn_lane_id
	d["spawn_player_position"] = spawn_player_position
	d["spawn_vehicle_position"] = spawn_vehicle_transform.origin
	d["roster_spawn_lanes"] = roster_spawn_lanes.duplicate()
	d["roster_fallback_used"] = roster_fallback_used
	d["schema_version"] = str(reader.manifest.get("schema_version", "")) if reader != null else ""
	d["package_id"] = str(reader.manifest.get("package_id", "")) if reader != null else ""
	return d


func validate_runtime() -> Dictionary:
	var failures: Array[String] = []
	if not ready_ok:
		failures.append_array(boot_failures)
		if failures.is_empty():
			failures.append("runtime not ready")
		return {"ok": false, "failures": failures}
	# Package counts vs manifest (index completeness).
	var counts: Dictionary = reader.manifest.get("feature_counts", {})
	var expected := {
		"segments": int(counts.get("segments", -1)),
		"lanes": int(counts.get("lanes", -1)),
		"connectors": int(counts.get("connectors", -1)),
		"buildings": int(counts.get("buildings", -1)),
		"graph_nodes": int(counts.get("graph_nodes", -1)),
	}
	var actual := {
		"segments": reader.segment_summaries.size(),
		"lanes": reader.lane_summaries.size(),
		"connectors": reader.feature_owner.keys().filter(func(k: String) -> bool: return k.begins_with("c")).size(),
		"buildings": reader.building_summaries.size(),
		"graph_nodes": reader.node_summaries.size(),
	}
	for key in expected.keys():
		if int(actual[key]) != int(expected[key]):
			failures.append("index count mismatch %s: index=%d manifest=%d" % [key, int(actual[key]), int(expected[key])])
	# Spawn support: terrain finite, not inside a building.
	var pen := Vector2(spawn_player_position.x, -spawn_player_position.z)
	if is_nan(reader.height_at_local(pen.x, pen.y)):
		failures.append("player spawn has no terrain height")
	if is_point_in_building_en(pen.x, pen.y):
		failures.append("player spawn inside a building footprint")
	# Vehicle on its lane (left-hand lane geometry preserved).
	var ven := Vector2(spawn_vehicle_transform.origin.x, -spawn_vehicle_transform.origin.z)
	var lane := network.get_lane(spawn_lane_id)
	var lane_hw := float(lane.get("width_m", 3.4)) * 0.5
	if spawn_lane_id == "" or _dist_to_lane_geometry(spawn_lane_id, ven) > lane_hw + 0.5:
		failures.append("vehicle spawn not on lane %s" % spawn_lane_id)
	# Resident set == desired set around the player, no duplicate nodes.
	var coord := streamer.tile_coord_at_godot(spawn_player_position)
	var desired := streamer.desired_tiles_for_tile(coord.x, coord.y)
	var resident := streamer.resident_tile_ids()
	if resident.size() != desired.size():
		failures.append("resident tile count %d != desired %d around spawn" % [resident.size(), desired.size()])
	for tid in desired:
		if not streamer.has_resident(str(tid)):
			failures.append("desired tile not resident: " + str(tid))
	# Terrain edge agreement across one resident adjacent pair.
	if not _check_edge_agreement(resident):
		failures.append("adjacent terrain edge samples disagree")
	# Ticket 008 roster spawns: each extra category on its own lane,
	# clear of the sedan and of each other.
	if spawn_roster:
		if roster_spawn_transforms.size() != 3:
			failures.append("roster spawns incomplete: %d/3" % roster_spawn_transforms.size())
		var placed: Array[Vector3] = [spawn_vehicle_transform.origin]
		for vid in roster_spawn_transforms.keys():
			var tf: Transform3D = roster_spawn_transforms[vid]
			var lid := str(roster_spawn_lanes.get(vid, ""))
			var len2 := network.get_lane(lid)
			if len2.is_empty():
				failures.append("roster %s lane unresolved: %s" % [vid, lid])
				continue
			var hw := float(len2.get("width_m", 3.4)) * 0.5
			if distance_to_lane_en(lid, Vector2(tf.origin.x, -tf.origin.z)) > hw + 0.5:
				failures.append("roster %s spawn not on lane %s" % [vid, lid])
			for other in placed:
				if tf.origin.distance_to(other) < 10.0:
					failures.append("roster %s spawn clashes with another vehicle spawn" % vid)
			placed.append(tf.origin)
	# Old grid systems must be absent from the production scene.
	var root := get_parent()
	if root != null:
		for legacy in ["City", "Traffic", "Peds", "Props", "ParkedCars"]:
			if root.get_node_or_null(legacy) != null:
				failures.append("legacy grid node present in production scene: " + legacy)
	return {"ok": failures.is_empty(), "failures": failures}


func _dist_to_lane_geometry(lane_id: String, en: Vector2) -> float:
	return distance_to_lane_en(lane_id, en)


func _check_edge_agreement(resident: Array) -> bool:
	if resident.size() < 2:
		return false
	var first := str(resident[0])
	for other_v in resident:
		var other := str(other_v)
		var a := streamer.tile_coord_of(first)
		var b := streamer.tile_coord_of(other)
		if b == Vector2i(a.x + 1, a.y):
			for r in range(101):
				var ha := reader.sample_height_raw(first, r, 100)
				var hb := reader.sample_height_raw(other, r, 0)
				if is_nan(ha) or is_nan(hb) or absf(ha - hb) > 0.001:
					return false
			return true
		if b == Vector2i(a.x, a.y + 1):
			for c in range(101):
				var ha2 := reader.sample_height_raw(first, 0, c)
				var hb2 := reader.sample_height_raw(other, 100, c)
				if is_nan(ha2) or is_nan(hb2) or absf(ha2 - hb2) > 0.001:
					return false
			return true
	return false
