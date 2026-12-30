extends Node
## Dev helper (debug/editor builds only -- see the release gating note in
## project.godot [autoload] and _ready() below). F12 (the `screenshot`
## InputMap action) saves a screenshot into res://screenshots/.
##
## Assertion-based command-line self-tests, so changes can be verified
## without a human watching. Every mode prints the same telemetry lines as
## before, then aggregates explicit predicate failures and exits 0 only if
## all pass (non-zero otherwise):
##   -- --shot            boot, screenshot one frame, quit
##   -- --walk            run (SHIFT) the player on foot 5s, assert, quit
##   -- --drive           get in the car, hold throttle 5s, assert, quit
##   -- --boost          drive holding boost (SHIFT), assert boost engaged
##   -- --fly             get in the helicopter, fly forward + climb, assert
##   -- --quality-check   apply Low/Medium/High presets, read back, assert
##   -- --contract-check  every vehicle conforms to a typed contract, assert
##   -- --benchmark       fixed spawn-road drive route; writes JSON metrics
##                        (--benchmark-out=<path>; user:// path by default)
##
## Synthetic input goes through the same InputMap actions as gameplay
## (InputEventAction via Input.parse_input_event), never hard-coded keys.
##
## Deliberate negative test (test-only, must never affect gameplay):
##   -- --walk --test-invert-direction
## flips the expected forward direction, so the walk assertions must fail
## and the process must exit non-zero. CI runs this and expects failure.

const TEST_FRAMES := 300
## Frames allowed for entering the test vehicle before failing.
const ENTRY_TIMEOUT_FRAMES := 240
## Absolute physics-frame cap per test so nothing can hang forever.
const WATCHDOG_FRAMES := 1800
## Benchmark: physics frames driven before sampling starts (warm-up).
const BENCH_WARMUP_FRAMES := 120
## Actions the harness may hold; released on every exit path.
const HELD_ACTIONS := ["move_forward", "run", "boost", "climb"]

var _auto_frames := -1
var _shot_count := 0

var _test := ""
var _frames_left := -1
var _invert_direction := false
var _benchmark_out := "user://benchmark_v1.json"
var _world_shot_path := ""
var _world_shot_view := "overview"
var _world_shot_frames := -1
var _stream_phase := 0
var _stream_start_tile := ""
var _crossed_tile := false
var _drive_start_tile := ""
## Roster-check (Ticket 008) per-vehicle state.
var _roster_vehicles: Array = []
var _roster_index := 0
var _roster_entered := false
var _roster_frames := 0
var _roster_initial_pos := Vector3.ZERO
var _roster_initial_fwd := Vector3(0, 0, -1)
var _roster_min_upright := 1.0
var _roster_max_speed := 0.0
var _roster_start_tile := ""
var _roster_any_crossed := false

var _failures: Array[String] = []
var _finished := false
var _watchdog_frames := 0
var _entry_frames := 0
var _teleported_to_heli := false

var _has_initial := false
var _initial_pos := Vector3.ZERO
var _expected_dir := Vector3(0, 0, -1)
var _min_upright := 1.0
var _max_speed := 0.0
var _final_speed := 0.0
var _boost_frames := 0

var _bench_sampling := false
var _bench_frame_ms: Array[float] = []
var _bench_draw_calls: Array[int] = []
var _bench_texture_mem: Array[float] = []
var _bench_static_mem: Array[float] = []


func _ready() -> void:
	# Release gating (see project.godot [autoload]): a template_release
	# export resolves the autoload entry to its non-singleton override, and
	# this guard makes the behaviour explicit in every build: under the
	# template_release feature the harness disables itself, so F12 and all
	# test modes stay inert. The name guard kills the suffixed duplicate
	# instance the editor creates for the `.template_release` override key
	# (verified on Godot 4.7: every autoload/* key becomes its own node in
	# the editor; only the canonical "DevCapture" instance may run).
	if name != "DevCapture" or OS.has_feature("template_release"):
		if OS.has_feature("template_release"):
			print("DevCapture: disabled in release (template_release) build")
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
		queue_free()
		return

	var args := OS.get_cmdline_user_args() + OS.get_cmdline_args()
	if "--shot" in args:
		# Give the city a moment to build and the car to settle on its suspension.
		_auto_frames = 120
	if "--test-invert-direction" in args:
		_invert_direction = true
	for arg in args:
		var a := String(arg)
		if a.begins_with("--benchmark-out="):
			_benchmark_out = a.trim_prefix("--benchmark-out=")
		if a.begins_with("--world-shot="):
			_world_shot_path = a.trim_prefix("--world-shot=")
		if a.begins_with("--world-shot-view="):
			_world_shot_view = a.trim_prefix("--world-shot-view=")
	for mode in ["walk", "drive", "boost", "fly", "benchmark", "quality-check", "contract-check"]:
		if "--" + mode in args:
			_test = "quality" if mode == "quality-check" else ("contract" if mode == "contract-check" else mode)
			_frames_left = TEST_FRAMES
	# Ticket 007 Harare runtime checks (production world scene).
	if "--world-runtime-check" in args:
		_test = "world-runtime"
		_frames_left = TEST_FRAMES
	elif "--world-stream-check" in args:
		_test = "world-stream"
		_frames_left = TEST_FRAMES
	elif "--world-drive-check" in args:
		_test = "world-drive"
		_frames_left = TEST_FRAMES
	# Ticket 008 roster check (production Harare scene, all categories).
	if "--roster-check" in args:
		_test = "roster-check"
		_frames_left = TEST_FRAMES
	if _world_shot_path != "":
		_world_shot_frames = 90


func _process(delta: float) -> void:
	if _bench_sampling and not _finished and delta > 0.0:
		_bench_frame_ms.append(delta * 1000.0)
		_bench_draw_calls.append(int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
		_bench_texture_mem.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)))
		_bench_static_mem.append(float(Performance.get_monitor(Performance.MEMORY_STATIC)))

	if _world_shot_frames > 0:
		_world_shot_frames -= 1
		if _world_shot_frames == 0 and not _finished:
			get_tree().create_timer(25.0).timeout.connect(_on_capture_watchdog)
			var ok := await _take_world_shot()
			if _finished:
				return
			_finished = true
			print("%s: --world-shot view=%s path=%s" % ["PASS" if ok else "FAIL", _world_shot_view, _world_shot_path])
			get_tree().quit(0 if ok else 1)
		return

	if _auto_frames > 0:
		_auto_frames -= 1
		if _auto_frames == 0 and not _finished:
			# Watchdog: a hung capture must fail loudly, not hang.
			get_tree().create_timer(6.0).timeout.connect(_on_capture_watchdog)
			var ok := await capture("boot")
			if _finished:
				return
			_finished = true
			if ok:
				print("PASS: --shot capture")
				get_tree().quit(0)
			else:
				print("FAIL: --shot screenshot capture/save failed")
				get_tree().quit(1)


func _on_capture_watchdog() -> void:
	if not _finished:
		_finished = true
		print("FAIL: screenshot capture timed out after 6s")
		get_tree().quit(1)


func _physics_process(_delta: float) -> void:
	if _finished or _test == "":
		return

	_watchdog_frames += 1
	if _watchdog_frames > WATCHDOG_FRAMES:
		_failures.append("%s test: watchdog timeout after %d physics frames" % [_test, _watchdog_frames])
		_finish_now(1)
		return

	var game := get_tree().get_first_node_in_group("game") as GameState
	if game == null:
		if _watchdog_frames > ENTRY_TIMEOUT_FRAMES:
			_failures.append("%s test: no GameState node in group 'game'" % _test)
			_finish_now(1)
		return

	if _test == "quality":
		if _watchdog_frames == 30:
			_run_quality_check()
		return

	if _test == "contract":
		if _watchdog_frames == 30:
			_run_contract_check(game)
		return

	if _test == "world-runtime":
		if _watchdog_frames == 60:
			_run_world_runtime_check(game)
		return

	if _test == "world-stream":
		_run_world_stream_check(game)
		return

	if _test == "roster-check":
		_run_roster_check(game)
		return

	# The vehicle tests need to actually get in first, through the real code path.
	if _test != "walk" and not game.is_driving():
		_entry_frames += 1
		if _entry_frames > ENTRY_TIMEOUT_FRAMES:
			_failures.append("%s test: failed to enter vehicle within %d frames" % [_test, ENTRY_TIMEOUT_FRAMES])
			_finish_now(1)
			return
		if _entry_frames == 1 and _test in ["drive", "boost", "benchmark", "world-drive"]:
			# Harare roadside spawn can be > enter_distance from the car;
			# step beside it (still entering through the real interact path).
			for v in get_tree().get_nodes_in_group("vehicle"):
				if v is ControllableVehicleBody:
					game.player.global_position = (v as Node3D).global_position + Vector3(2.5, 0.5, 0.0)
					break
		if _test == "fly" and not _teleported_to_heli:
			# The heli is spawned by the Harare runtime via a deferred add;
			# retry the search for a while instead of failing on frame 1.
			var heli: ControllableRigidVehicle = null
			for v in get_tree().get_nodes_in_group("vehicle"):
				heli = v as ControllableRigidVehicle
				if heli != null:
					break
			if heli == null:
				if _entry_frames < 120:
					return
				_failures.append("fly test: no helicopter (ControllableRigidVehicle) found")
				_finish_now(1)
				return
			_teleported_to_heli = true
			game.player.global_position = heli.global_position + Vector3(3.0, 0.5, 0.0)
		game.enter_nearest_vehicle()
		return

	var subject := game.get_active()
	if subject == null:
		_failures.append("%s test: active subject missing" % _test)
		_finish_now(1)
		return

	if not _has_initial:
		_has_initial = true
		_initial_pos = subject.global_position
		if _test == "fly":
			# Expected travel is along the helicopter's initial facing
			# (the Harare runtime spawns it nose-north, -Z world).
			var fwd := -subject.global_transform.basis.z
			fwd.y = 0.0
			_expected_dir = fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, 1)
		else:
			# Camera yaw is 0 in all tests and the Harare spawn lane runs
			# north, so expected travel is world -Z.
			_expected_dir = Vector3(0, 0, -1)
		if _invert_direction:
			_expected_dir = -_expected_dir

	_send_action("move_forward", true)
	if _test == "walk":
		_send_action("run", true)
	if _test == "boost":
		_send_action("boost", true)
	if _test == "fly":
		_send_action("climb", true)

	_frames_left -= 1
	var elapsed := TEST_FRAMES - _frames_left

	if _test == "world-drive":
		var harare_wd := _harare()
		if harare_wd != null and harare_wd.streamer != null:
			harare_wd.streamer.update_streaming(subject.global_position)
			var now_tile := harare_wd.streamer.current_tile()
			if _drive_start_tile == "":
				_drive_start_tile = now_tile
			elif now_tile != _drive_start_tile and now_tile != "":
				_crossed_tile = true

	var speed := game.get_active_speed_kmh()
	_final_speed = speed
	_max_speed = maxf(_max_speed, speed)
	_min_upright = minf(_min_upright, subject.global_transform.basis.y.y)
	if game.is_active_boosting():
		_boost_frames += 1

	if _test == "benchmark" and elapsed >= BENCH_WARMUP_FRAMES:
		_bench_sampling = true

	if elapsed % 60 == 0:
		print("%s test: frame %d  speed %.1f km/h  upright %.2f  pos %v"
			% [_test, elapsed, speed, subject.global_transform.basis.y.y, subject.global_position])

	if _frames_left == 0:
		_bench_sampling = false
		_evaluate(game, subject)
		if _test == "benchmark":
			_write_benchmark(game, subject)
			_finish_now()
		else:
			_finish_with_capture(subject)


## Explicit predicates, derived from the M0 baseline on Godot 4.7 (see
## docs/audits/M0_BASELINE_VERIFICATION.md section 5) plus the configured
## speeds in player.gd/car.gd/heli.gd. Thresholds are loose ranges around
## those observed values -- no exact float equality.
func _evaluate(game: GameState, subject: Node3D) -> void:
	var disp: Vector3 = subject.global_position - _initial_pos
	var forward_component := disp.dot(_expected_dir)
	var cross := Vector3(disp.x, 0.0, disp.z) - _expected_dir * forward_component
	var dy := disp.y
	print("%s test measured: initial %v final %v displacement %v forward %.1f m cross %.2f m dy %.2f m max_speed %.1f km/h final_speed %.1f km/h min_upright %.2f boost_frames %d"
		% [_test, _initial_pos, subject.global_position, disp, forward_component, cross.length(), dy, _max_speed, _final_speed, _min_upright, _boost_frames])

	match _test:
		"world-drive":
			if subject is not ControllableVehicleBody:
				_failures.append("world-drive: active subject is not a ControllableVehicleBody car/truck")
			if not _crossed_tile:
				_failures.append("world-drive: vehicle never crossed a tile boundary (start tile %s)" % _drive_start_tile)
			if forward_component < 40.0:
				_failures.append("world-drive: forward displacement %.1f m < 40.0 m expected" % forward_component)
			if cross.length() > 3.0:
				_failures.append("world-drive: cross-axis drift %.2f m > 3.0 m" % cross.length())
			if _max_speed < 40.0:
				_failures.append("world-drive: max speed %.1f km/h < 40.0 km/h" % _max_speed)
			if _min_upright < 0.85:
				_failures.append("world-drive: min upright %.2f < 0.85 (vehicle flipped?)" % _min_upright)
			print("world-drive tile crossing: start=%s crossed=%s" % [_drive_start_tile, str(_crossed_tile)])
		"walk":
			# M0: z 2.0 -> -38.78 (disp ~-41 m), X pinned 26.0, 30.6 km/h sustained
			# (run_speed 8.5 m/s). Allow generous margins both ways.
			if subject is not OnFootPlayer or game.is_driving():
				_failures.append("walk: player is not the active on-foot subject")
			if forward_component < 25.0:
				_failures.append("walk: forward displacement %.1f m < 25.0 m expected" % forward_component)
			if cross.length() > 1.5:
				_failures.append("walk: cross-axis drift %.2f m > 1.5 m" % cross.length())
			if _final_speed < 20.0 or _final_speed > 40.0:
				_failures.append("walk: final speed %.1f km/h outside [20, 40] (run_speed=30.6 km/h)" % _final_speed)
			if _min_upright < 0.85:
				_failures.append("walk: min upright %.2f < 0.85" % _min_upright)
		"drive", "benchmark":
			# M0: z -2.81@f60 -> -66.20@f300, X pinned 23.0, 22.7 -> 80.9 km/h.
			if subject is not ControllableVehicleBody:
				_failures.append("%s: active subject is not a ControllableVehicleBody car/truck" % _test)
			if forward_component < 40.0:
				_failures.append("%s: forward displacement %.1f m < 40.0 m expected" % [_test, forward_component])
			# Harare adaptation (Ticket 007): the spawn lane heads ~1.6 deg
			# east of world north, so a lane-aligned launch drifts ~1.8 m
			# cross-axis over ~64 m by design. 3.0 m still catches gross
			# drift/spin (the grid-era 2.0 m assumed a perfectly axis-aligned road).
			if cross.length() > 3.0:
				_failures.append("%s: cross-axis drift %.2f m > 3.0 m" % [_test, cross.length()])
			if _max_speed < 50.0:
				_failures.append("%s: max speed %.1f km/h < 50.0 km/h" % [_test, _max_speed])
			if _final_speed < 50.0 or _final_speed > 120.0:
				_failures.append("%s: final speed %.1f km/h outside [50, 120] (M0: 80.9)" % [_test, _final_speed])
			if _min_upright < 0.85:
				_failures.append("%s: min upright %.2f < 0.85 (vehicle flipped?)" % [_test, _min_upright])
		"boost":
			# M0: 42.5 -> 127.2 km/h @f240, then 107.1 @f300 airborne off the
			# z=-100 stunt ramp (disp ~-114 m). Airborne y is expected here and
			# must not fail the test; the ramp only matters for max speed.
			if subject is not ControllableVehicleBody:
				_failures.append("boost: active subject is not a ControllableVehicleBody car/truck")
			if _boost_frames < 60:
				_failures.append("boost: boost action engaged for only %d physics frames (< 60)" % _boost_frames)
			if forward_component < 70.0:
				_failures.append("boost: forward displacement %.1f m < 70.0 m expected" % forward_component)
			# 5.0 m: lane-heading drift alone is ~3.2 m over the ~117 m
			# boost run (see drive note above); still catches spin/gross drift.
			if cross.length() > 5.0:
				_failures.append("boost: cross-axis drift %.2f m > 5.0 m" % cross.length())
			# Non-boost drive tops out at 80.9 km/h in the same window, so a
			# max speed >= 100 km/h is only reachable with boost engaged.
			if _max_speed < 100.0:
				_failures.append("boost: max speed %.1f km/h < 100.0 km/h (boost did not outperform the 80.9 km/h non-boost baseline)" % _max_speed)
			if _final_speed < 70.0:
				_failures.append("boost: final speed %.1f km/h < 70.0 km/h" % _final_speed)
			if _min_upright < 0.75:
				_failures.append("boost: min upright %.2f < 0.75 (vehicle flipped?)" % _min_upright)
		"fly":
			# M0: pos (23, 3.44, -144.96)@f60 -> (23, 30.16, -54.40)@f300;
			# 74.8 -> 86.2 km/h (fly_speed 24 m/s). Travel is along the heli's
			# initial facing (+Z world), climb is +Y.
			if subject is not ControllableRigidVehicle:
				_failures.append("fly: active subject is not the ControllableRigidVehicle helicopter")
			if forward_component < 40.0:
				_failures.append("fly: forward displacement %.1f m < 40.0 m expected" % forward_component)
			if dy < 10.0:
				_failures.append("fly: climb %.1f m < 10.0 m expected" % dy)
			if cross.length() > 3.0:
				_failures.append("fly: cross-axis drift %.2f m > 3.0 m" % cross.length())
			if _max_speed < 60.0:
				_failures.append("fly: max speed %.1f km/h < 60.0 km/h (fly_speed=86.4 km/h)" % _max_speed)
			if _min_upright < 0.75:
				_failures.append("fly: min upright %.2f < 0.75" % _min_upright)


func _harare() -> HarareWorldRuntime:
	return get_tree().get_first_node_in_group("harare_world") as HarareWorldRuntime


func _run_world_runtime_check(game: GameState) -> void:
	var harare := _harare()
	if harare == null:
		_failures.append("world-runtime-check: HarareWorldRuntime not found")
		_finish_now(1)
		return
	if not harare.ready_ok:
		_failures.append("world-runtime-check: Harare runtime not ready: %s" % str(harare.boot_failures))
		_finish_now(1)
		return
	var result: Dictionary = harare.validate_runtime()
	print("world-runtime-check validate: ok=%s failures=%s" % [str(result.get("ok", false)), str(result.get("failures", []))])
	for f in result.get("failures", []):
		_failures.append("world-runtime-check: " + str(f))
	harare.streamer.print_diagnostics()
	# Player supported by a real downward ray onto streamed collision.
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(game.player.global_position + Vector3.UP * 2.0, game.player.global_position - Vector3.UP * 4.0)
	if space.intersect_ray(q).is_empty():
		_failures.append("world-runtime-check: no ground ray hit under player spawn")
	# Vehicle exit candidate must land on finite terrain outside buildings.
	var car := harare.get_node_or_null("../Car") as Node3D
	if car != null:
		var exit_pos := harare.find_safe_exit_position(car)
		var een := Vector2(exit_pos.x, -exit_pos.z)
		if is_nan(harare.reader.height_at_local(een.x, een.y)):
			_failures.append("world-runtime-check: safe-exit candidate has no terrain height")
		if harare.is_point_in_building_en(een.x, een.y):
			_failures.append("world-runtime-check: safe-exit candidate inside a building")
		print("world-runtime-check safe-exit candidate: %v" % exit_pos)
	# Respawn returns the player to the documented Harare spawn.
	game.player.global_position = harare.spawn_player_position + Vector3(30, 5, 30)
	if not harare.respawn_player():
		_failures.append("world-runtime-check: respawn_player() returned false")
	elif game.player.global_position.distance_to(harare.spawn_player_position) > 0.01:
		_failures.append("world-runtime-check: respawn did not return player to Harare spawn")
	_finish_now()


var _stream_target_tile := ""
var _stream_deadline := 0


func _teleport_player_to_en(game: GameState, harare: HarareWorldRuntime, en: Vector2) -> void:
	var h := harare.reader.ensure_height_at_local(en.x, en.y)
	game.player.global_position = Vector3(en.x, h + 0.4, -en.y)
	game.player.velocity = Vector3.ZERO


func _run_world_stream_check(game: GameState) -> void:
	var harare := _harare()
	if harare == null or not harare.ready_ok:
		_failures.append("world-stream-check: Harare runtime missing/not ready")
		_finish_now(1)
		return
	var streamer := harare.streamer
	streamer.update_streaming(game.player.global_position)
	if _stream_phase == 0:
		if _watchdog_frames < 30:
			return
		_stream_start_tile = streamer.current_tile()
		var coord := streamer.tile_coord_at_godot(game.player.global_position)
		var desired := streamer.desired_tiles_for_tile(coord.x, coord.y)
		if streamer.resident_tile_ids().size() != desired.size():
			_failures.append("world-stream-check: initial resident %d != desired %d" % [streamer.resident_tile_ids().size(), desired.size()])
		print("world-stream-check start tile=%s resident=%s" % [_stream_start_tile, str(streamer.resident_tile_ids())])
		# Phase 1: step 120 m north across the spawn tile boundary.
		var en := Vector2(game.player.global_position.x, -game.player.global_position.z)
		_teleport_player_to_en(game, harare, en + Vector2(0, 120))
		streamer.notify_teleport()
		_stream_phase = 1
		_stream_deadline = _watchdog_frames + 900
		return
	if _stream_phase == 1:
		var now_tile := streamer.current_tile()
		if now_tile != "" and now_tile != _stream_start_tile and streamer.has_resident(now_tile):
			print("world-stream-check crossed to tile=%s resident=%s" % [now_tile, str(streamer.resident_tile_ids())])
			# Phase 2: teleport 3 tiles away; spawn tile must unload.
			var coord := streamer.tile_coord_of(_stream_start_tile)
			var dir := 1 if coord.y <= 1 else -1
			var target_ty := clampi(coord.y + 3 * dir, 0, 4)
			_stream_target_tile = "t%d_%d" % [coord.x, target_ty]
			var centre := Vector2(float(coord.x) * 1000.0 + 500.0, float(target_ty) * 1000.0 + 500.0)
			_teleport_player_to_en(game, harare, centre)
			streamer.notify_teleport()
			_stream_phase = 2
			_stream_deadline = _watchdog_frames + 1200
			return
		if _watchdog_frames > _stream_deadline:
			_failures.append("world-stream-check: timed out waiting to stream across boundary from %s (current=%s resident=%s)" % [_stream_start_tile, now_tile, str(streamer.resident_tile_ids())])
			_finish_now(1)
		return
	if _stream_phase == 2:
		if streamer.has_resident(_stream_target_tile) and not streamer.has_resident(_stream_start_tile) and streamer.queued_tile_ids().is_empty():
			# No duplicate runtime tile instances.
			var root := streamer.get_node_or_null("StreamedTiles")
			if root != null:
				var names := {}
				for child in root.get_children():
					if names.has(child.name):
						_failures.append("world-stream-check: duplicate tile node %s" % child.name)
					names[child.name] = true
				if names.size() != streamer.resident_tile_ids().size():
					_failures.append("world-stream-check: tile node count %d != resident %d" % [names.size(), streamer.resident_tile_ids().size()])
			print("world-stream-check far tile resident: target=%s unloaded_start=%s resident=%s" % [_stream_target_tile, _stream_start_tile, str(streamer.resident_tile_ids())])
			streamer.print_diagnostics()
			_finish_now()
			return
		if _watchdog_frames > _stream_deadline:
			_failures.append("world-stream-check: timed out waiting for far-tile unload (target=%s resident=%s queued=%s)" % [_stream_target_tile, str(streamer.resident_tile_ids()), str(streamer.queued_tile_ids())])
			_finish_now(1)


## Ticket 008: enter/drive/exit EACH roster category in the production
## Harare scene through the real interact path. Per vehicle: entry at the
## driver-side entry point, anchor placement, no simultaneous control,
## 150 physics frames of throttle along its spawn-lane heading, safe exit
## outside the collision proxy with locomotion reset. Also asserts the
## roster config/camera mounts and that at least one vehicle crosses a
## streamed tile boundary during the run (sedan spawn lane).
func _run_roster_check(game: GameState) -> void:
	var harare := _harare()
	if harare == null or not harare.ready_ok:
		if _watchdog_frames > ENTRY_TIMEOUT_FRAMES:
			_failures.append("roster-check: Harare runtime missing/not ready")
			_finish_now(1)
		return
	if _watchdog_frames < 30:
		return
	if _roster_vehicles.is_empty() and _roster_index == 0 and not _roster_entered:
		for failure in VehicleRoster.validate_all():
			_failures.append("roster-check config: " + failure)
		var by_id := {}
		for node in get_tree().get_nodes_in_group("vehicle"):
			if node is ControllableVehicleBody:
				by_id[(node as ControllableVehicleBody).vehicle_type_id] = node
		for vid in VehicleRoster.category_ids():
			if not by_id.has(vid):
				_failures.append("roster-check: category missing in production scene: %s" % vid)
			else:
				_roster_vehicles.append(by_id[vid])
		var cam := get_viewport().get_camera_3d() as FollowCamera
		if cam != null:
			for v in _roster_vehicles:
				var mount := cam.mount_for_subject(v)
				print("roster-check camera %s distance=%.1f height=%.1f" % [(v as ControllableVehicleBody).vehicle_type_id, float(mount["distance"]), float(mount["height"])])
		print("roster-check vehicles=%d" % _roster_vehicles.size())
		if _roster_vehicles.is_empty():
			_finish_now(1)
			return
	if _roster_index >= _roster_vehicles.size():
		if not _roster_any_crossed:
			_failures.append("roster-check: no vehicle crossed a streamed tile boundary")
		_finish_now()
		return
	var vehicle := _roster_vehicles[_roster_index] as ControllableVehicleBody
	var vid := vehicle.vehicle_type_id
	if not _roster_entered:
		game.player.global_position = vehicle.get_entry_point_global() + Vector3.UP * 0.3
		game.player.velocity = Vector3.ZERO
		game.enter_nearest_vehicle()
		if game.driving != vehicle:
			_failures.append("roster-check %s: entered %s instead" % [vid, str(game.driving)])
			_finish_now(1)
			return
		if game.player.is_physics_processing():
			_failures.append("roster-check %s: on-foot control not disabled while driving" % vid)
		if game.player.global_position.distance_to(vehicle.get_driver_anchor_global()) > 1.0:
			_failures.append("roster-check %s: player not at driver anchor" % vid)
		_roster_entered = true
		_roster_frames = 0
		_roster_initial_pos = vehicle.global_position
		var fwd := -vehicle.global_transform.basis.z
		fwd.y = 0.0
		_roster_initial_fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, -1)
		_roster_min_upright = 1.0
		_roster_max_speed = 0.0
		_roster_start_tile = harare.streamer.current_tile() if harare.streamer != null else ""
		_send_action("move_forward", true)
		return
	_roster_frames += 1
	var subject := game.get_active()
	if subject != null:
		_roster_min_upright = minf(_roster_min_upright, subject.global_transform.basis.y.y)
		_roster_max_speed = maxf(_roster_max_speed, game.get_active_speed_kmh())
		if harare.streamer != null:
			harare.streamer.update_streaming(subject.global_position)
			if harare.streamer.current_tile() != _roster_start_tile and harare.streamer.current_tile() != "":
				_roster_any_crossed = true
	if _roster_frames < 150:
		return
	_send_action("move_forward", false)
	var disp: Vector3 = vehicle.global_position - _roster_initial_pos
	var along := disp.dot(_roster_initial_fwd)
	var cross_v := Vector3(disp.x, 0.0, disp.z) - _roster_initial_fwd * along
	print("roster-check %s: along=%.1f cross=%.2f max_speed=%.1f min_upright=%.2f" % [vid, along, cross_v.length(), _roster_max_speed, _roster_min_upright])
	if along < 8.0:
		_failures.append("roster-check %s: drove only %.1f m along heading (< 8)" % [vid, along])
	if cross_v.length() > 10.0:
		_failures.append("roster-check %s: cross-axis drift %.1f m > 10 (lane curve tolerance)" % [vid, cross_v.length()])
	if _roster_max_speed < 10.0:
		_failures.append("roster-check %s: max speed %.1f km/h < 10" % [vid, _roster_max_speed])
	if _roster_min_upright < 0.7:
		_failures.append("roster-check %s: min upright %.2f < 0.7 (flipped?)" % [vid, _roster_min_upright])
	game.exit_vehicle()
	if game.driving != null or game.is_driving():
		_failures.append("roster-check %s: still driving after exit" % vid)
	if not game.player.is_physics_processing():
		_failures.append("roster-check %s: on-foot control not restored after exit" % vid)
	if game.player.locomotion_state != OnFootPlayer.LocState.IDLE:
		_failures.append("roster-check %s: locomotion not reset after exit" % vid)
	var cfg := vehicle.get_vehicle_config()
	if VehicleRoster.is_point_inside_vehicle(game.player.global_position, vehicle.global_transform, cfg, 0.2):
		_failures.append("roster-check %s: exit landed inside vehicle proxy" % vid)
	print("roster-check %s: exited at %v" % [vid, game.player.global_position])
	_roster_entered = false
	_roster_index += 1


func _take_world_shot() -> bool:
	var harare := _harare()
	if harare == null or not harare.ready_ok:
		print("FAIL: --world-shot Harare runtime missing/not ready")
		return false
	var game := get_tree().get_first_node_in_group("game") as GameState
	var cam := get_viewport().get_camera_3d()
	if cam == null or game == null:
		print("FAIL: --world-shot camera/game missing")
		return false
	var anchor := harare.spawn_player_position
	var cam_pos := Vector3.ZERO
	var look := Vector3.ZERO
	match _world_shot_view:
		"overview":
			# Closer than a full-slice vista so fog (0.0012) does not wash
			# the evidence out on llvmpipe; still shows terrain/roads/buildings.
			cam_pos = anchor + Vector3(-110, 95, 150)
			look = anchor + Vector3(180, -10, -220)
		"street":
			# On the road itself at eye level, looking north along it.
			# (Teleport anchor stays beside the car; the manual camera
			# sits south of it at eye level.)
			var street_car := harare.get_node_or_null("../Car") as Node3D
			var scar_pos := street_car.global_position if street_car != null else anchor
			anchor = scar_pos + Vector3(6.0, 0.0, 8.0)
			cam_pos = scar_pos + Vector3(0, 1.7, 7.0)
			look = scar_pos + Vector3(0, 1.2, -60.0)
		"vehicle", "pickup", "kombi", "truck", "driver":
			# Ticket 008 roster views. "driver" additionally enters the
			# sedan through the real interact path (player hidden at the
			# RHD anchor inside the opaque placeholder cabin — see
			# docs/gameplay/TRAVERSAL_AND_VEHICLES.md limitations).
			var node_names := {"vehicle": "Car", "pickup": "Pickup", "kombi": "Kombi", "truck": "Truck", "driver": "Car"}
			var vnode := harare.get_node_or_null("../" + str(node_names[_world_shot_view])) as Node3D
			if vnode == null:
				print("FAIL: --world-shot roster node missing: %s" % str(node_names[_world_shot_view]))
				return false
			var vtf := vnode.global_transform
			if _world_shot_view == "driver" and game != null:
				game.player.global_position = (vnode as ControllableVehicleBody).get_entry_point_global() + Vector3.UP * 0.3
				game.player.velocity = Vector3.ZERO
				game.enter_nearest_vehicle()
				if game.driving != vnode:
					print("FAIL: --world-shot driver view could not enter sedan (driving=%s)" % str(game.driving))
					return false
				print("world-shot driver: player at driver anchor %v" % game.player.global_position)
			# Streamer anchor beside (not under) the vehicle so the player
			# does not stand inside/under it in roster shots; driver view
			# keeps the entered player at the anchor.
			anchor = vtf.origin + Vector3(6.0, 0.0, 8.0) if _world_shot_view != "driver" else vtf.origin
			var cam_local := Vector3(5.0, 2.4, -7.0)
			if _world_shot_view in ["kombi", "truck"]:
				cam_local = Vector3(6.5, 3.2, -8.5)
			if _world_shot_view == "driver":
				# Sedan spawn lane has buildings close on the east/driver
				# side; shoot from the clear west (passenger) quarter.
				cam_local = Vector3(-5.0, 2.6, -7.0)
			cam_pos = vtf * cam_local
			look = vtf * Vector3(0, 1.0, 0)
		"boundary":
			var cp := _lane_boundary_point(harare)
			if cp.y < -1e17:
				print("FAIL: --world-shot boundary point not found on spawn lane")
				return false
			anchor = cp
			# On the lane centreline south of the crossing, looking north
			# along the road so the ribbon runs through frame centre and
			# the tile boundary (y=1000 multiple) crosses mid-frame.
			cam_pos = anchor + Vector3(0, 6.0, 22.0)
			look = anchor + Vector3(0, 0.0, -30.0)
		"junction":
			var jp := _nearest_junction_point(harare, anchor)
			if jp.y < -1e17:
				print("FAIL: --world-shot junction not found near spawn")
				return false
			anchor = jp
			cam_pos = anchor + Vector3(-35, 28, 35)
			look = anchor
		"hole":
			var hp := _nearest_hole_building_point(harare, anchor)
			if hp.y < -1e17:
				print("FAIL: --world-shot no hole building found")
				return false
			anchor = hp
			cam_pos = anchor + Vector3(-35, 38, 35)
			look = anchor
		_:
			print("FAIL: --world-shot unknown view %s" % _world_shot_view)
			return false
	# Stream the anchor neighbourhood, then freeze the follow camera.
	# (Driver view: the player stays entered at the anchor; only stream.)
	if _world_shot_view != "driver":
		game.player.global_position = Vector3(anchor.x, harare.reader.ensure_height_at_local(anchor.x, -anchor.z) + 0.4, anchor.z)
		game.player.velocity = Vector3.ZERO
	harare.streamer.notify_teleport()
	harare.streamer.load_tiles_around_now(anchor)
	await get_tree().process_frame
	await get_tree().process_frame
	if _world_shot_view in ["vehicle", "pickup", "kombi", "truck", "driver"]:
		# Let the streamed vehicle settle on its suspension before capture.
		for i in 60:
			await get_tree().physics_frame
	cam.set_physics_process(false)
	cam.global_position = cam_pos
	if cam_pos.distance_to(look) > 0.1:
		cam.look_at(look, Vector3.UP)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return await capture_to(_world_shot_path)


func _lane_boundary_point(harare: HarareWorldRuntime) -> Vector3:
	var pts := harare.network.lane_geometry_travel_order(harare.spawn_lane_id)
	for i in range(pts.size() - 1):
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		for bound in [1000.0, 2000.0, 3000.0, 4000.0]:
			if float(a[1]) < bound and float(b[1]) >= bound:
				var f: float = (float(bound) - float(a[1])) / maxf(float(b[1]) - float(a[1]), 0.001)
				var ex := lerpf(float(a[0]), float(b[0]), f)
				var h := harare.reader.ensure_height_at_local(ex, bound)
				return Vector3(ex, h, -bound)
	return Vector3(0, -1e18, 0)


func _nearest_junction_point(harare: HarareWorldRuntime, near: Vector3) -> Vector3:
	var degree := {}
	for seg in harare.reader.segments_by_id.values():
		var sd: Dictionary = seg
		for endpoint in [str(sd.get("start_node", "")), str(sd.get("end_node", ""))]:
			degree[endpoint] = int(degree.get(endpoint, 0)) + 1
	var near_en := Vector2(near.x, -near.z)
	var best := INF
	var best_pos := Vector3.ZERO
	for nid in degree.keys():
		if int(degree[nid]) < 3:
			continue
		var summary: Dictionary = harare.reader.node_summaries.get(str(nid), {})
		var pp: Array = summary.get("position_local", [])
		if pp.size() < 2:
			continue
		var en := Vector2(float(pp[0]), float(pp[1]))
		var d := en.distance_to(near_en)
		if d < best:
			best = d
			best_pos = Vector3(en.x, 0.0, -en.y)
	if best == INF or best > 400.0:
		return Vector3(0, -1e18, 0)
	best_pos.y = harare.reader.ensure_height_at_local(best_pos.x, -best_pos.z) + 1.0
	return best_pos


func _nearest_hole_building_point(harare: HarareWorldRuntime, near: Vector3) -> Vector3:
	var near_en := Vector2(near.x, -near.z)
	var best := INF
	var best_pos := Vector3.ZERO
	for bid in harare.reader.building_summaries.keys():
		var s: Dictionary = harare.reader.building_summaries[bid]
		if int(s.get("hole_count", 0)) <= 0:
			continue
		var cent: Array = s.get("centroid_local", [])
		if cent.size() < 2:
			continue
		var en := Vector2(float(cent[0]), float(cent[1]))
		var d := en.distance_to(near_en)
		if d < best:
			best = d
			best_pos = Vector3(en.x, 0.0, -en.y)
	if best == INF:
		return Vector3(0, -1e18, 0)
	best_pos.y = harare.reader.ensure_height_at_local(best_pos.x, -best_pos.z) + 1.0
	return best_pos


func _run_quality_check() -> void:
	var node := get_tree().get_first_node_in_group("quality_presets") as QualityPresets
	if node == null:
		_failures.append("quality-check: QualityPresets node not found")
		_finish_now(1)
		return
	var expected: Dictionary = QualityPresets.PRESETS
	for preset_name in ["low", "medium", "high"]:
		if not node.apply_preset(preset_name):
			_failures.append("quality-check: apply_preset('%s') returned false" % preset_name)
			continue
		var a: Dictionary = node.get_active_settings()
		var e: Dictionary = expected[preset_name]
		print("quality-check %s: active %s" % [preset_name, str(a)])
		if absf(float(a.resolution_scale) - float(e.resolution_scale)) > 0.001:
			_failures.append("quality-check %s: resolution_scale %s != %s" % [preset_name, a.resolution_scale, e.resolution_scale])
		if int(a.msaa_3d) != int(e.msaa_3d):
			_failures.append("quality-check %s: msaa_3d %s != %s" % [preset_name, a.msaa_3d, e.msaa_3d])
		if absf(float(a.shadow_max_distance) - float(e.shadow_max_distance)) > 0.01:
			_failures.append("quality-check %s: shadow_max_distance %s != %s" % [preset_name, a.shadow_max_distance, e.shadow_max_distance])
		if int(a.shadow_atlas_size_requested) != int(e.shadow_atlas_size):
			_failures.append("quality-check %s: shadow atlas requested %s != %s" % [preset_name, a.shadow_atlas_size_requested, e.shadow_atlas_size])
		# Renderer-aware degradation (M2/B4, corrected map): each effect
		# must read back as requested only where the configured renderer
		# supports it (SSAO: Forward+/Compatibility; glow: all three), and
		# off where it does not -- never silently claimed active.
		var want_ssao := bool(e.ssao_enabled) and bool(a.ssao_supported)
		var want_glow := bool(e.glow_enabled) and bool(a.glow_supported)
		if bool(a.ssao_enabled) != want_ssao or bool(a.glow_enabled) != want_glow:
			_failures.append("quality-check %s: ssao/glow %s/%s != expected %s/%s (supported %s/%s on '%s')" % [preset_name, a.ssao_enabled, a.glow_enabled, want_ssao, want_glow, a.ssao_supported, a.glow_supported, a.renderer])
	# Restore the default so a reused process never leaks a test preset.
	node.apply_preset("medium")
	if node.get_preset_name() != "medium":
		_failures.append("quality-check: failed to restore medium preset")
	_finish_now()


## Every enterable vehicle must conform to a typed contract, statically
## checked here through `is` casts (car/truck and helicopter branches).
func _run_contract_check(game: GameState) -> void:
	var bodies := 0
	var rigids := 0
	for node in get_tree().get_nodes_in_group("vehicle"):
		if node is ControllableVehicleBody:
			bodies += 1
			var vb := node as ControllableVehicleBody
			if vb.get_speed_kmh() < 0.0 or vb.active:
				_failures.append("contract: vehicle-body %s reports negative speed or starts active" % node.name)
		elif node is ControllableRigidVehicle:
			rigids += 1
			var rv := node as ControllableRigidVehicle
			if rv.get_speed_kmh() < 0.0 or rv.active or rv.boosting:
				_failures.append("contract: rigid vehicle %s reports negative speed, starts active, or boosts" % node.name)
		else:
			_failures.append("contract: group member %s (%s) implements no vehicle contract" % [node.name, node.get_class()])
	print("contract-check: ControllableVehicleBody=%d ControllableRigidVehicle=%d player=%s" % [bodies, rigids, str(game.player is OnFootPlayer)])
	if bodies < 1:
		_failures.append("contract: no ControllableVehicleBody (car/truck) found")
	if rigids != 1:
		_failures.append("contract: expected exactly 1 ControllableRigidVehicle (helicopter), found %d" % rigids)
	if not (game.player is OnFootPlayer):
		_failures.append("contract: game.player is not an OnFootPlayer")
	if game.get_active_speed_kmh() < 0.0 or game.is_active_boosting():
		_failures.append("contract: GameState active-subject accessors misreport on foot")
	_finish_now()


## Benchmark v1: fixed drive route = Harare spawn-lane car entered through
## the normal path, held move_forward north (world -Z) for TEST_FRAMES
## physics frames with the default follow camera. The first
## BENCH_WARMUP_FRAMES physics frames are warm-up (excluded); _process frame
## times, draw calls and memory are sampled over the remaining window.
## No ambient traffic/pedestrians run in the production Harare scene;
## route, start, vehicle, camera, duration and sampling window are fixed.
func _write_benchmark(game: GameState, subject: Node3D) -> void:
	if _bench_frame_ms.size() < 10:
		_failures.append("benchmark: only %d frame samples collected (< 10)" % _bench_frame_ms.size())

	var sorted_ms := _bench_frame_ms.duplicate()
	sorted_ms.sort()
	var avg_ms := _average(_bench_frame_ms)
	var p95_ms := _percentile(sorted_ms, 0.95)
	var stddev_ms := 0.0
	if _bench_frame_ms.size() > 1:
		var acc := 0.0
		for v in _bench_frame_ms:
			acc += (v - avg_ms) * (v - avg_ms)
		stddev_ms = sqrt(acc / float(_bench_frame_ms.size()))
	var buckets := {"<=16.7ms": 0, "16.7-33.3ms": 0, "33.3-50ms": 0, ">50ms": 0}
	for v in _bench_frame_ms:
		if v <= 16.7:
			buckets["<=16.7ms"] = int(buckets["<=16.7ms"]) + 1
		elif v <= 33.3:
			buckets["16.7-33.3ms"] = int(buckets["16.7-33.3ms"]) + 1
		elif v <= 50.0:
			buckets["33.3-50ms"] = int(buckets["33.3-50ms"]) + 1
		else:
			buckets[">50ms"] = int(buckets[">50ms"]) + 1

	var rd := RenderingServer.get_rendering_device()
	var device_name := "unavailable"
	var software_rendering: Variant = "unknown"
	if rd != null:
		device_name = rd.get_device_name()
		var low := device_name.to_lower()
		software_rendering = low.contains("llvmpipe") or low.contains("softpipe") or low.contains("swiftshader")

	var quality_node := get_tree().get_first_node_in_group("quality_presets") as QualityPresets
	var quality_settings: Dictionary = quality_node.get_active_settings() if quality_node != null else {}

	var data := {
		"schema": "red-dust-benchmark-v1",
		"generated_unix_time": int(Time.get_unix_time_from_system()),
		"godot_version": Engine.get_version_info().string,
		"godot_version_hash": Engine.get_version_info().hash,
		"os": OS.get_name(),
		"processor": OS.get_processor_name(),
		"rendering_method": String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "unknown")),
		"rendering_device": device_name,
		"software_rendering": software_rendering,
		"viewport_size": [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y],
		"quality_settings": quality_settings,
		"route": {
			"description": "Harare spawn-lane car entered via normal path, hold move_forward north (world -Z) on the real road, default follow camera. Warm-up excluded. No ambient traffic/pedestrians run in the production Harare scene (Ticket 007).",
			"start_position": [_initial_pos.x, _initial_pos.y, _initial_pos.z],
			"end_position": [subject.global_position.x, subject.global_position.y, subject.global_position.z],
			"physics_frames_total": TEST_FRAMES,
			"warmup_physics_frames": BENCH_WARMUP_FRAMES,
			"sampled_seconds_nominal": float(TEST_FRAMES - BENCH_WARMUP_FRAMES) / 60.0,
			"final_speed_kmh": _final_speed,
			"max_speed_kmh": _max_speed,
		},
		"frame_time_ms": {
			"sample_count": _bench_frame_ms.size(),
			"average": avg_ms,
			"p95": p95_ms,
			"min": sorted_ms[0] if sorted_ms.size() > 0 else 0.0,
			"max": sorted_ms[sorted_ms.size() - 1] if sorted_ms.size() > 0 else 0.0,
			"stddev": stddev_ms,
			"fps_average": (1000.0 / avg_ms) if avg_ms > 0.0 else 0.0,
			"buckets": buckets,
		},
		"draw_calls": {
			"average": _average(_ints_to_floats(_bench_draw_calls)),
			"max": _max_int(_bench_draw_calls),
		},
		"memory_bytes": {
			"static_average": _average(_bench_static_mem),
			"static_max": _max_float(_bench_static_mem),
			"texture_average": _average(_bench_texture_mem),
			"texture_max": _max_float(_bench_texture_mem),
			"note": "Static = Performance.MEMORY_STATIC. Texture = RenderingServer RENDERING_INFO_TEXTURE_MEM_USED as reported by this renderer (0 means the renderer does not report it, not zero usage).",
		},
		"verdict_failures": _failures.duplicate(),
	}

	var path := _benchmark_out
	if path.begins_with("res://") or path.begins_with("user://"):
		path = ProjectSettings.globalize_path(path)
	var parent := path.get_base_dir()
	if parent != "" and not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_failures.append("benchmark: could not open output %s for writing" % path)
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	print("benchmark written: %s (samples=%d avg=%.2fms p95=%.2fms fps=%.1f draw_calls_avg=%.1f static_mem_avg=%.0f texture_mem_avg=%.0f device=%s software=%s)" % [
		path, _bench_frame_ms.size(), avg_ms, p95_ms, 1000.0 / avg_ms if avg_ms > 0.0 else 0.0,
		float(data.draw_calls.average), float(data.memory_bytes.static_average),
		float(data.memory_bytes.texture_average), device_name, str(software_rendering)])


func _average(values: Array) -> float:
	# Accepts Array[float]; kept untyped so int samples can reuse it.
	if values.is_empty():
		return 0.0
	var acc := 0.0
	for v in values:
		acc += float(v)
	return acc / float(values.size())


func _percentile(sorted_values: Array, p: float) -> float:
	if sorted_values.is_empty():
		return 0.0
	var idx := int(ceil(p * float(sorted_values.size()))) - 1
	idx = clampi(idx, 0, sorted_values.size() - 1)
	return float(sorted_values[idx])


func _ints_to_floats(values: Array[int]) -> Array[float]:
	var out: Array[float] = []
	for v in values:
		out.append(float(v))
	return out


func _max_int(values: Array[int]) -> int:
	var m := 0
	for v in values:
		m = maxi(m, v)
	return m


func _max_float(values: Array[float]) -> float:
	var m := 0.0
	for v in values:
		m = maxf(m, v)
	return m


func _finish_with_capture(subject: Node3D) -> void:
	_release_actions()
	# Freeze so the screenshot shows the state that was just measured, rather
	# than wherever it coasted to while the capture was awaiting a frame.
	if subject is RigidBody3D:
		(subject as RigidBody3D).freeze = true
	# Watchdog: if the capture await never resolves, fail rather than hang.
	get_tree().create_timer(6.0).timeout.connect(_on_capture_watchdog)
	var ok := await capture(_test)
	if _finished:
		return
	if not ok:
		_failures.append("%s: screenshot capture/save failed" % _test)
	_finish_now()


func _finish_now(forced_code: int = -1) -> void:
	if _finished:
		return
	_finished = true
	_release_actions()
	_bench_sampling = false
	var code := forced_code
	if code < 0:
		code = 0 if _failures.is_empty() else 1
	if _failures.is_empty():
		print("PASS: %s test (exit %d)" % [_test if _test != "" else "shot", code])
	else:
		for failure in _failures:
			print("FAIL: ", failure)
		print("FAIL: %s test (exit %d)" % [_test if _test != "" else "shot", code])
	get_tree().quit(code)


func _release_actions() -> void:
	for action in HELD_ACTIONS:
		_send_action(action, false)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("screenshot") and not (event is InputEventKey and event.echo):
		_shot_count += 1
		capture("shot_%02d" % _shot_count)


func capture(tag: String) -> bool:
	var dir := ProjectSettings.globalize_path("res://screenshots")
	return await capture_to_absolute("%s/%s.png" % [dir, tag])


## Capture to an explicit path (res://, user:// or absolute). Used by the
## Ticket 007 --world-shot production-world viewpoints.
func capture_to(path: String) -> bool:
	var full := path
	if full.begins_with("res://") or full.begins_with("user://"):
		full = ProjectSettings.globalize_path(full)
	return await capture_to_absolute(full)


func capture_to_absolute(path: String) -> bool:
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)

	# Don't await frame_post_draw: when macOS occludes the window it stops the
	# draw loop entirely and that signal never fires again. Force a frame instead.
	RenderingServer.force_draw()
	await get_tree().create_timer(0.3).timeout

	var texture := get_viewport().get_texture()
	if texture == null:
		push_warning("screenshot failed: viewport texture is null (headless dummy driver cannot capture; use Xvfb)")
		return false
	var image := texture.get_image()
	if image == null or image.is_empty():
		push_warning("screenshot failed: viewport image is null/empty")
		return false
	var err := image.save_png(path)
	if err == OK:
		print("screenshot saved: ", path)
		return true
	push_warning("screenshot failed (%d): %s" % [err, path])
	return false


## Synthetic input through the same InputMap actions gameplay polls.
func _send_action(action: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = StringName(action)
	ev.pressed = pressed
	Input.parse_input_event(ev)
