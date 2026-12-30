extends GutTest
## Ticket 008: on-foot locomotion state machine. States are driven through
## refresh_locomotion() with explicit motion samples (no sleeps, no physics
## timing): idle<->walk, walk->jog->sprint by ACTUAL speed, jump/fall/land,
## direction reversal, and reset cleanup. The --walk headless mode covers
## the same states through real physics in the production scene.

var _player: OnFootPlayer
var _anim: AnimationPlayer


func before_each() -> void:
	var scene := load("res://scenes/player.tscn") as PackedScene
	assert_not_null(scene)
	_player = scene.instantiate() as OnFootPlayer
	add_child_autofree(_player)
	_anim = _player.get_node("Model/AnimationPlayer") as AnimationPlayer
	assert_not_null(_anim)


func test_all_state_clips_exist_in_imported_glb() -> void:
	# Verified against Godot's imported AnimationPlayer (not raw GLB names):
	# Idle/Walk/Jog_Fwd/Sprint/Jump/Jump_Land/Punch_Jab all resolve.
	for state in _player.STATE_ANIMS.keys():
		var clip: String = _player.STATE_ANIMS[state]
		assert_true(_anim.has_animation(clip), "clip resolves: %s" % clip)


func test_floor_snap_guards_terrain_seams() -> void:
	assert_gt(_player.floor_snap_length, 0.3, "floor snap keeps grounded contact on Harare slopes/seams")


func test_idle_to_walk_to_jog_to_sprint_by_speed() -> void:
	assert_eq(_player.refresh_locomotion(true, 0.0, 0.0, false), OnFootPlayer.LocState.IDLE)
	assert_eq(_anim.current_animation, "Idle")
	assert_eq(_player.refresh_locomotion(true, 3.0, 0.0, false), OnFootPlayer.LocState.WALK)
	assert_eq(_anim.current_animation, "Walk")
	# SHIFT held but speed still low (accelerating): jog, not sprint —
	# sprint requires actual speed near run_speed.
	assert_eq(_player.refresh_locomotion(true, 6.0, 0.0, true), OnFootPlayer.LocState.JOG)
	assert_eq(_anim.current_animation, "Jog_Fwd")
	assert_eq(_player.refresh_locomotion(true, _player.run_speed, 0.0, true), OnFootPlayer.LocState.SPRINT)
	assert_eq(_anim.current_animation, "Sprint")


func test_release_and_deceleration_returns_through_jog_to_idle() -> void:
	assert_eq(_player.refresh_locomotion(true, _player.run_speed, 0.0, true), OnFootPlayer.LocState.SPRINT)
	# SHIFT released while still fast: jog (velocity-driven, not button-driven).
	assert_eq(_player.refresh_locomotion(true, 6.0, 0.0, false), OnFootPlayer.LocState.JOG)
	assert_eq(_player.refresh_locomotion(true, 3.0, 0.0, false), OnFootPlayer.LocState.WALK)
	# Full release to a stop: idle, no stale run/sprint state.
	assert_eq(_player.refresh_locomotion(true, 0.0, 0.0, false), OnFootPlayer.LocState.IDLE)
	assert_eq(_anim.current_animation, "Idle")
	assert_false(_player.running or _player.locomotion_state == OnFootPlayer.LocState.SPRINT)


func test_direction_reversal_keeps_speed_state() -> void:
	# Reversing direction at the same speed must not flicker to idle.
	_player.velocity = Vector3(-3.0, 0.0, 0.0)
	assert_eq(_player.refresh_locomotion(true, Vector2(_player.velocity.x, _player.velocity.z).length(), 0.0, false), OnFootPlayer.LocState.WALK)
	_player.velocity = Vector3(0.0, 0.0, 3.0)
	assert_eq(_player.refresh_locomotion(true, Vector2(_player.velocity.x, _player.velocity.z).length(), 0.0, false), OnFootPlayer.LocState.WALK)


func test_jump_fall_land_cycle() -> void:
	assert_eq(_player.refresh_locomotion(false, 2.0, 3.0, false), OnFootPlayer.LocState.JUMP)
	assert_eq(_anim.current_animation, "Jump")
	assert_eq(_player.refresh_locomotion(false, 2.0, -4.0, false), OnFootPlayer.LocState.FALL)
	# No dedicated fall clip in the UAL library: Jump pose is reused.
	assert_eq(_anim.current_animation, "Jump")
	# A genuine fall earns the land one-shot...
	assert_true(_player.notify_landed(0.4, -5.0))
	assert_eq(_player.refresh_locomotion(true, 0.5, 0.0, false), OnFootPlayer.LocState.LAND)
	assert_eq(_anim.current_animation, "Jump_Land")
	# ...a kerb step does not.
	_player._land_timer = 0.0
	assert_false(_player.notify_landed(0.05, -1.0))
	assert_eq(_player.refresh_locomotion(true, 0.0, 0.0, false), OnFootPlayer.LocState.IDLE)


func test_reset_clears_stale_state() -> void:
	_player.refresh_locomotion(true, _player.run_speed, 0.0, true)
	_player.notify_landed(0.4, -5.0)
	_player.running = true
	_player.reset_locomotion()
	assert_eq(_player.locomotion_state, OnFootPlayer.LocState.IDLE)
	assert_eq(_player.velocity, Vector3.ZERO)
	assert_false(_player.running)
	assert_eq(_anim.current_animation, "Idle")
	# Land timer cleared: next grounded sample is idle, not a stale LAND.
	assert_eq(_player.refresh_locomotion(true, 0.0, 0.0, false), OnFootPlayer.LocState.IDLE)


func test_punch_one_shot_not_overridden_by_locomotion() -> void:
	_anim.play("Punch_Jab", 0.05)
	assert_eq(_anim.current_animation, "Punch_Jab")
	_player.refresh_locomotion(true, 3.0, 0.0, false)
	assert_eq(_anim.current_animation, "Punch_Jab", "locomotion keeps hands off during punch")
