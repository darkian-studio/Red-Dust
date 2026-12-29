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
	for mode in ["walk", "drive", "boost", "fly", "benchmark", "quality-check", "contract-check"]:
		if "--" + mode in args:
			_test = "quality" if mode == "quality-check" else ("contract" if mode == "contract-check" else mode)
			_frames_left = TEST_FRAMES


func _process(delta: float) -> void:
	if _bench_sampling and not _finished and delta > 0.0:
		_bench_frame_ms.append(delta * 1000.0)
		_bench_draw_calls.append(int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
		_bench_texture_mem.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)))
		_bench_static_mem.append(float(Performance.get_monitor(Performance.MEMORY_STATIC)))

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

	# The vehicle tests need to actually get in first, through the real code path.
	if _test != "walk" and not game.is_driving():
		_entry_frames += 1
		if _entry_frames > ENTRY_TIMEOUT_FRAMES:
			_failures.append("%s test: failed to enter vehicle within %d frames" % [_test, ENTRY_TIMEOUT_FRAMES])
			_finish_now(1)
			return
		if _test == "fly" and not _teleported_to_heli:
			_teleported_to_heli = true
			# The heli sits on the north-edge pad; put the player next to it.
			var heli: ControllableRigidVehicle = null
			for v in get_tree().get_nodes_in_group("vehicle"):
				heli = v as ControllableRigidVehicle
				if heli != null:
					break
			if heli == null:
				_failures.append("fly test: no helicopter (ControllableRigidVehicle) found")
				_finish_now(1)
				return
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
			# The heli nose points back down the spawn road (+Z world here);
			# expected travel is along its initial facing, whatever it is.
			var fwd := -subject.global_transform.basis.z
			fwd.y = 0.0
			_expected_dir = fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, 1)
		else:
			# Camera yaw is 0 in all tests and the spawn road runs north,
			# so expected travel is world -Z (the M0-measured direction).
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
			if cross.length() > 2.0:
				_failures.append("%s: cross-axis drift %.2f m > 2.0 m" % [_test, cross.length()])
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
			if cross.length() > 3.0:
				_failures.append("boost: cross-axis drift %.2f m > 3.0 m" % cross.length())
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


## Benchmark v1: fixed drive route = spawn car at (23, 1, 0) entered through
## the normal path, held move_forward north up the spawn road (world -Z) for
## TEST_FRAMES physics frames with the default follow camera. The first
## BENCH_WARMUP_FRAMES physics frames are warm-up (excluded); _process frame
## times, draw calls and memory are sampled over the remaining window.
## Ambient traffic/pedestrians are unseeded in this build, so their placement
## is a documented source of run-to-run variability; route, start, vehicle,
## camera, duration and sampling window are fixed.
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
			"description": "Spawn car (23,1,0) entered via normal path, hold move_forward up the spawn road (world -Z), default follow camera. Warm-up excluded; ambient traffic/pedestrians unseeded (documented variability).",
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
	var path := "%s/%s.png" % [dir, tag]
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
