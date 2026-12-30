extends GutTest
## Ticket 008: vehicle roster config validation/differentiation, per-scene
## contract (collision proxy, wheels, RHD driver anchor), camera mounts,
## safe entry/exit for every category, and runtime roster lane spawns.
## Physical driving in the real Harare scene is covered by --roster-check
## (dev_capture) and --world-drive-check; here entry/exit run on frozen
## fixtures so placement logic is deterministic headlessly.

const PKG := "res://world_data/harare_slice_v1"


func _instantiate(path: String) -> ControllableVehicleBody:
	var scene := load(path) as PackedScene
	assert_not_null(scene, "scene loads: %s" % path)
	var node := scene.instantiate() as ControllableVehicleBody
	add_child_autofree(node)
	return node


func test_roster_configs_validate() -> void:
	assert_eq(VehicleRoster.validate_all(), [], "all roster configs valid: %s" % str(VehicleRoster.validate_all()))
	assert_eq(VehicleRoster.category_ids(), ["sedan", "pickup", "kombi", "truck"])


func test_categories_are_meaningfully_differentiated() -> void:
	var sedan := VehicleRoster.get_config("sedan")
	var pickup := VehicleRoster.get_config("pickup")
	var kombi := VehicleRoster.get_config("kombi")
	var truck := VehicleRoster.get_config("truck")
	# Sedan is the preserved pre-roster baseline (regression anchor).
	assert_almost_eq(float(sedan["mass_kg"]), 1250.0, 0.01)
	assert_almost_eq(float(sedan["max_engine_force"]), 2600.0, 0.01)
	assert_almost_eq(float(sedan["top_speed_kmh"]), 175.0, 0.01)
	# Mass/length grow strictly; a truck must not accelerate/steer like a sedan.
	assert_lt(float(sedan["mass_kg"]), float(pickup["mass_kg"]))
	assert_lt(float(pickup["mass_kg"]), float(kombi["mass_kg"]))
	assert_lt(float(kombi["mass_kg"]), float(truck["mass_kg"]))
	assert_lt(float(truck["top_speed_kmh"]), float(sedan["top_speed_kmh"]))
	assert_lt(float(truck["max_steer_angle_rad"]), float(sedan["max_steer_angle_rad"]))
	assert_lt(float(truck["steer_speed_rad_s"]), float(sedan["steer_speed_rad_s"]))
	# Pickup is not a renamed sedan: heavier, more force, longer, open bed
	# category with its own camera mount.
	assert_gt(float(pickup["max_engine_force"]), float(sedan["max_engine_force"]))
	assert_gt(float(pickup["mass_kg"]), float(sedan["mass_kg"]))
	assert_lt(float(pickup["top_speed_kmh"]), float(sedan["top_speed_kmh"]))
	assert_gt((pickup["collision_size_m"] as Vector3).z, (sedan["collision_size_m"] as Vector3).z)
	assert_gt(float(kombi["camera_distance_m"]), float(sedan["camera_distance_m"]))


func test_every_category_scene_matches_its_config() -> void:
	for vid in VehicleRoster.category_ids():
		var cfg := VehicleRoster.get_config(vid)
		var vehicle := _instantiate(str(cfg["scene_path"]))
		assert_eq(vehicle.vehicle_type_id, vid, "%s scene carries its roster id" % vid)
		assert_almost_eq(vehicle.mass, float(cfg["mass_kg"]), 0.5, "%s mass applied" % vid)
		assert_almost_eq(vehicle.max_engine_force, float(cfg["max_engine_force"]), 0.5, "%s engine applied" % vid)
		assert_almost_eq(vehicle.top_speed_kmh, float(cfg["top_speed_kmh"]), 0.1, "%s top speed applied" % vid)
		# Collision proxy matches config (independent of visuals).
		var col := vehicle.get_node_or_null("Collision") as CollisionShape3D
		assert_not_null(col, "%s has Collision" % vid)
		var box := col.shape as BoxShape3D
		assert_not_null(box, "%s collision is a box proxy" % vid)
		assert_true(box.size.distance_to(cfg["collision_size_m"]) < 0.01, "%s collision size == roster" % vid)
		# Four wheels.
		var wheels := 0
		for child in vehicle.get_children():
			if child is VehicleWheel3D:
				wheels += 1
		assert_eq(wheels, 4, "%s has four wheels" % vid)
		# Explicit driver anchor agrees with roster and is RHD (+X).
		var marker := vehicle.get_node_or_null("DriverAnchor") as Node3D
		assert_not_null(marker, "%s has DriverAnchor marker" % vid)
		assert_true(marker.position.distance_to(cfg["driver_anchor_local"]) < 0.01, "%s marker == roster anchor" % vid)
		assert_gt((cfg["driver_anchor_local"] as Vector3).x, 0.0, "%s driver on vehicle right (RHD/LHT)" % vid)
		assert_false(vehicle.active, "%s starts inactive" % vid)


func test_exit_candidates_driver_side_first_and_scaled() -> void:
	var sedan := VehicleRoster.get_config("sedan")
	var truck := VehicleRoster.get_config("truck")
	var sedan_c := VehicleRoster.exit_candidates(Transform3D.IDENTITY, sedan)
	var truck_c := VehicleRoster.exit_candidates(Transform3D.IDENTITY, truck)
	assert_gt(sedan_c[0].x, 0.0, "sedan first exit candidate is driver side (+X)")
	assert_gt(truck_c[0].x, sedan_c[0].x, "truck exit steps clear of its wider body")
	assert_false(VehicleRoster.is_point_inside_vehicle(sedan_c[0], Transform3D.IDENTITY, sedan))
	assert_true(VehicleRoster.is_point_inside_vehicle(Vector3.ZERO, Transform3D.IDENTITY, sedan))


func test_camera_mounts_per_category() -> void:
	var cam := FollowCamera.new()
	add_child_autofree(cam)
	for vid in VehicleRoster.category_ids():
		var cfg := VehicleRoster.get_config(vid)
		var vehicle := _instantiate(str(cfg["scene_path"]))
		var mount := cam.mount_for_subject(vehicle)
		assert_almost_eq(float(mount["distance"]), float(cfg["camera_distance_m"]), 0.01, "%s camera distance" % vid)
		assert_almost_eq(float(mount["height"]), float(cfg["camera_height_m"]), 0.01, "%s camera height" % vid)
	# Sedan mount reproduces the legacy car_distance/car_height defaults.
	assert_almost_eq(cam.car_distance, float(VehicleRoster.get_config("sedan")["camera_distance_m"]), 0.01)


func test_safe_entry_exit_every_category() -> void:
	var spots := {"sedan": Vector3(0, 1, 0), "pickup": Vector3(30, 1, 0), "kombi": Vector3(60, 1, 0), "truck": Vector3(90, 1, 0)}
	for vid in VehicleRoster.category_ids():
		var cfg := VehicleRoster.get_config(vid)
		var vehicle := _instantiate(str(cfg["scene_path"]))
		vehicle.freeze = true  # no ground in this fixture scene; placement logic only
		vehicle.global_position = spots[vid]
		var player := (load("res://scenes/player.tscn") as PackedScene).instantiate() as OnFootPlayer
		var game := GameState.new()
		game.add_child(player)  # must precede tree entry: GameState.$Player
		add_child_autofree(game)
		player.global_position = vehicle.get_entry_point_global()
		game.enter_nearest_vehicle()
		assert_eq(game.driving, vehicle, "%s entered via nearest-vehicle path" % vid)
		assert_true((vehicle as ControllableVehicleBody).active, "%s active while driven" % vid)
		assert_false(player.is_physics_processing(), "%s: no simultaneous on-foot control" % vid)
		# Player placed (hidden) at the RHD driver anchor.
		assert_lt(player.global_position.distance_to(vehicle.get_driver_anchor_global()), 0.6, "%s player at driver anchor" % vid)
		await get_tree().physics_frame
		await get_tree().physics_frame
		assert_true((player.get_node("Collision") as CollisionShape3D).disabled, "%s player collision off while driving" % vid)
		game.exit_vehicle()
		assert_eq(game.driving, null, "%s exited" % vid)
		assert_false((vehicle as ControllableVehicleBody).active, "%s inactive after exit" % vid)
		assert_true(player.is_physics_processing(), "%s on-foot control restored" % vid)
		assert_eq(player.locomotion_state, OnFootPlayer.LocState.IDLE, "%s locomotion reset after exit" % vid)
		# Exit landed outside the collision proxy, on the driver side.
		var local: Vector3 = vehicle.global_transform.affine_inverse() * player.global_position
		assert_gt(local.x, (cfg["collision_size_m"] as Vector3).x * 0.5, "%s exit clear of body on driver side" % vid)
		assert_false(VehicleRoster.is_point_inside_vehicle(player.global_position, vehicle.global_transform, cfg), "%s exit not inside proxy" % vid)
		game.queue_free()
		await get_tree().process_frame


func test_runtime_roster_spawns_on_distinct_lanes() -> void:
	var reader := WorldPackageReader.new()
	assert_true(reader.load_index(PKG), reader.load_error)
	var runtime := HarareWorldRuntime.new()
	runtime.reader = reader
	runtime.network = WorldNetworkAccess.new(reader)
	assert_true(runtime._find_spawn(), str(runtime.boot_failures))
	assert_true(runtime._find_roster_spawns(), str(runtime.boot_failures))
	assert_eq(runtime.roster_spawn_transforms.size(), 3, "pickup/kombi/truck spawned")
	var placed: Array[Vector3] = [runtime.spawn_vehicle_transform.origin]
	for vid in runtime.roster_spawn_transforms.keys():
		var tf: Transform3D = runtime.roster_spawn_transforms[vid]
		var lid := str(runtime.roster_spawn_lanes[vid])
		assert_ne(lid, runtime.spawn_lane_id, "%s on its own lane" % vid)
		var lane := runtime.network.get_lane(lid)
		assert_false(lane.is_empty(), "%s lane resolves" % vid)
		var hw := float(lane.get("width_m", 3.4)) * 0.5
		assert_lte(runtime.distance_to_lane_en(lid, Vector2(tf.origin.x, -tf.origin.z)), hw + 0.5, "%s spawn on lane" % vid)
		for other in placed:
			assert_gt(tf.origin.distance_to(other), 10.0, "%s spawn clear of other vehicles" % vid)
		placed.append(tf.origin)
	runtime.free()


func test_runtime_safe_exit_for_pickup_is_driver_side_and_safe() -> void:
	var reader := WorldPackageReader.new()
	assert_true(reader.load_index(PKG), reader.load_error)
	var runtime := HarareWorldRuntime.new()
	runtime.reader = reader
	runtime.network = WorldNetworkAccess.new(reader)
	assert_true(runtime._find_spawn(), str(runtime.boot_failures))
	assert_true(runtime._find_roster_spawns(), str(runtime.boot_failures))
	var pickup := _instantiate("res://scenes/pickup.tscn")
	pickup.global_transform = runtime.roster_spawn_transforms["pickup"]
	var pos := runtime.find_safe_exit_position(pickup)
	var en := Vector2(pos.x, -pos.z)
	assert_false(is_nan(reader.height_at_local(en.x, en.y)), "exit on terrain")
	assert_false(runtime.is_point_in_building_en(en.x, en.y), "exit outside buildings")
	var cfg := VehicleRoster.get_config("pickup")
	assert_false(VehicleRoster.is_point_inside_vehicle(pos, pickup.global_transform, cfg, 0.35), "exit clear of pickup proxy")
	runtime.free()
