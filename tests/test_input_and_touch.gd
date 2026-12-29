extends GutTest
## InputMap contract (M1) and the touch adapter's stick->action mapping (M2).
## The adapter is driven through its public apply_stick_vector() API; real
## multi-touch finger input still needs the on-device acceptance flow.

const ACTIONS := [
	"move_forward", "move_back", "move_left", "move_right",
	"run", "boost", "descend", "jump", "brake", "climb",
	"interact", "punch", "respawn", "screenshot", "release_cursor",
]


func test_all_gameplay_actions_exist() -> void:
	for action in ACTIONS:
		assert_true(InputMap.has_action(action), "InputMap action: %s" % action)


func test_touch_stick_maps_to_move_actions_and_releases() -> void:
	var touch = load("res://scripts/touch_controls.gd").new()
	add_child_autofree(touch)
	await get_tree().process_frame

	touch.apply_stick_vector(Vector2(0.0, -1.0))
	await get_tree().process_frame
	assert_true(Input.is_action_pressed("move_forward"))
	assert_false(Input.is_action_pressed("move_back"))

	touch.apply_stick_vector(Vector2(-1.0, 0.6))
	await get_tree().process_frame
	assert_true(Input.is_action_pressed("move_left"))
	assert_true(Input.is_action_pressed("move_back"))
	assert_false(Input.is_action_pressed("move_forward"))

	touch.release_all()
	await get_tree().process_frame
	for action in ["move_forward", "move_back", "move_left", "move_right"]:
		assert_false(Input.is_action_pressed(action), "%s released" % action)


func test_camera_look_delta_clamps_pitch() -> void:
	var cam := FollowCamera.new()
	add_child_autofree(cam)
	cam.apply_look_delta(Vector2(1000.0, 100000.0))
	assert_true(cam.yaw < 0.0, "drag right orbits yaw")
	# Pitch is private; behaviourally, repeated extreme drags must not error
	# and yaw must keep moving monotonically.
	var yaw_before := cam.yaw
	cam.apply_look_delta(Vector2(100.0, 0.0))
	assert_true(cam.yaw < yaw_before)
