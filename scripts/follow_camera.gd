class_name FollowCamera
extends Camera3D
## Third-person camera. Mouse orbits it; it follows whatever the player is
## currently controlling, pulling back further in a car than on foot.
## Exposes `yaw` as the explicit camera contract player.gd steers by
## (no property duck-typing), and reads the active subject only through
## GameState's typed accessors. ESC (release_cursor action) frees the mouse;
## mouse motion / click-to-recapture stay raw events because look is
## continuous relative motion, not a discrete action.

@export var mouse_sensitivity := 0.0032
@export var foot_distance := 5.0
@export var car_distance := 9.0
@export var foot_height := 1.6
@export var car_height := 3.4
@export var follow_speed := 9.0
@export var min_pitch := -1.1
@export var max_pitch := 0.5

var yaw := 0.0
var _pitch := -0.15

var _game: GameState


func _ready() -> void:
	_game = get_tree().get_first_node_in_group("game") as GameState
	# Don't grab the mouse during automated runs - stray cursor motion would
	# swing the camera and silently corrupt the measurements.
	if not _running_self_test():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _running_self_test() -> bool:
	var args := OS.get_cmdline_user_args() + OS.get_cmdline_args()
	for arg in args:
		var a := String(arg)
		if a in ["--shot", "--walk", "--drive", "--boost", "--fly", "--benchmark", "--quality-check", "--contract-check", "--world-runtime-check", "--world-stream-check", "--world-drive-check", "--roster-check"] or a.begins_with("--benchmark-out=") or a.begins_with("--world-shot"):
			return true
	return false


## Orbit by a relative pointer delta. Shared by mouse look and the touch
## adapter's drag area so both paths clamp pitch identically.
func apply_look_delta(relative: Vector2) -> void:
	yaw -= relative.x * mouse_sensitivity
	_pitch = clampf(_pitch - relative.y * mouse_sensitivity, min_pitch, max_pitch)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		apply_look_delta(event.relative)
	elif event.is_action_pressed("release_cursor"):
		# Let the mouse out so the window can be closed or moved.
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Mount offsets for a subject: on foot defaults, helicopter legacy car
## mount, roster vehicles their per-category VehicleRoster camera.
func mount_for_subject(subject: Node3D) -> Dictionary:
	if subject is ControllableVehicleBody:
		var vb := subject as ControllableVehicleBody
		return {"distance": vb.get_camera_distance(), "height": vb.get_camera_height(), "vehicle": true}
	if _game != null and _game.is_driving():
		return {"distance": car_distance, "height": car_height, "vehicle": true}
	return {"distance": foot_distance, "height": foot_height, "vehicle": false}


func _physics_process(delta: float) -> void:
	var target := _target()
	if target == null:
		return

	var in_car := _game != null and _game.is_driving()
	var mount := mount_for_subject(target)
	var distance := float(mount["distance"])
	var height := float(mount["height"])

	# Spherical orbit around the target.
	var offset := Vector3(
		sin(yaw) * cos(_pitch),
		-sin(_pitch),
		cos(yaw) * cos(_pitch)) * distance

	var desired := target.global_position + offset + Vector3.UP * height
	desired = _avoid_clipping(target, desired)
	var weight := clampf(follow_speed * delta, 0.0, 1.0)
	global_position = global_position.lerp(desired, weight)

	var focus := target.global_position + Vector3.UP * (1.4 if in_car else 1.2)
	if global_position.distance_to(focus) > 0.05:
		look_at(focus, Vector3.UP)

	# Widen the lens as speed climbs - cheap and very effective sense of speed.
	var target_fov := 72.0
	if in_car:
		target_fov += clampf((_game.get_active_speed_kmh() - 50.0) * 0.14, 0.0, 22.0)
	fov = lerpf(fov, target_fov, clampf(3.0 * delta, 0.0, 1.0))


## Pull the desired camera position in front of any building/terrain
## between the focus and the orbit point, so the denser Harare geometry
## does not swallow the camera whole. The followed body's own collision
## is excluded; a miss (or unavailable space state) keeps `desired`.
func _avoid_clipping(target: Node3D, desired: Vector3) -> Vector3:
	if not is_inside_tree():
		return desired
	var origin := target.global_position + Vector3.UP * 0.6
	var to_desired := desired - origin
	var dist := to_desired.length()
	if dist < 0.5:
		return desired
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return desired
	var query := PhysicsRayQueryParameters3D.create(origin, desired)
	if target is CollisionObject3D:
		query.exclude = [(target as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return desired
	var hit_dist := origin.distance_to(hit["position"] as Vector3)
	if hit_dist < dist - 0.4:
		return origin + to_desired.normalized() * maxf(hit_dist * 0.9, 0.6)
	return desired


func _target() -> Node3D:
	if _game == null:
		_game = get_tree().get_first_node_in_group("game") as GameState
		if _game == null:
			return null
	return _game.get_active()
