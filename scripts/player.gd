class_name OnFootPlayer
extends CharacterBody3D
## On-foot player. Moves relative to wherever the camera is looking, which is
## what every third-person game does and what makes stick/WASD movement feel right.
## Input comes from InputMap actions (see project.godot [input]): move_* for
## directions, run (SHIFT), jump (SPACE), punch (F).

@export var walk_speed := 4.2
@export var run_speed := 8.5
@export var jump_velocity := 5.5
## How quickly the player reaches target speed. Higher is snappier, less floaty.
@export var acceleration := 14.0
@export var air_control := 3.0
@export var turn_speed := 12.0
## Below this horizontal speed (m/s) the player is idle.
@export var idle_speed_threshold := 0.5
## Sprint animation needs actual speed near run_speed, not just SHIFT held.
@export var sprint_speed_margin := 1.2
## Landing anim plays only for a real fall (airborne time + fall speed).
@export var land_min_air_time := 0.12
@export var land_min_fall_speed := 2.0

## Locomotion states (Ticket 008). JUMP = rising, FALL = descending (the
## UAL library has no dedicated fall clip, so both use "Jump"; the state
## separation keeps future clip swaps trivial and tests honest).
enum LocState { IDLE, WALK, JOG, SPRINT, JUMP, FALL, LAND }

const STATE_ANIMS := {
	LocState.IDLE: "Idle",
	LocState.WALK: "Walk",
	LocState.JOG: "Jog_Fwd",
	LocState.SPRINT: "Sprint",
	LocState.JUMP: "Jump",
	LocState.FALL: "Jump",
	LocState.LAND: "Jump_Land",
}

var locomotion_state: int = LocState.IDLE
var running := false

var _punch_cooldown := 0.0
var _airborne_time := 0.0
var _fall_speed := 0.0
var _was_grounded := true
var _land_timer := 0.0

@onready var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 14.0)
@onready var _anim: AnimationPlayer = $Model/AnimationPlayer

## Locomotion clips loop; everything else is one-shot.
const LOOPED_ANIMS := ["Idle", "Walk", "Jog_Fwd", "Sprint"]


func _ready() -> void:
	add_to_group("player")
	# Floor snap keeps grounded contact on slopes/terrain seams at 10 m
	# heightfield spacing so walking Harare does not flicker airborne.
	floor_snap_length = 0.5
	floor_block_on_wall = true
	safe_margin = 0.08
	for name in LOOPED_ANIMS:
		var anim := _anim.get_animation(name)
		if anim:
			anim.loop_mode = Animation.LOOP_LINEAR
	_anim.playback_default_blend_time = 0.2
	_anim.play("Idle")
	_dress()


## Full locomotion reset (respawn, vehicle entry/exit, teleports): no
## stale airborne/land/punch state survives a control-mode change.
func reset_locomotion() -> void:
	velocity = Vector3.ZERO
	running = false
	_airborne_time = 0.0
	_fall_speed = 0.0
	_was_grounded = true
	_land_timer = 0.0
	_punch_cooldown = 0.0
	locomotion_state = LocState.IDLE
	if is_instance_valid(_anim) and _anim.has_animation("Idle"):
		_anim.play("Idle", 0.1)


## Pure state selection from ACTUAL motion (velocity + floor contact),
## not button state alone. `run_input` only distinguishes jog vs sprint
## once actual speed is near run_speed (accelerating through jog speeds
## shows Jog_Fwd, decelerating after releasing SHIFT shows it too).
func compute_locomotion_state(h_speed: float, grounded: bool, vel_y: float, run_input: bool) -> int:
	if not grounded:
		return LocState.JUMP if vel_y > 0.8 else LocState.FALL
	if _land_timer > 0.0:
		return LocState.LAND
	if h_speed < idle_speed_threshold:
		return LocState.IDLE
	if h_speed <= walk_speed + 0.5:
		return LocState.WALK
	if run_input and h_speed >= run_speed - sprint_speed_margin:
		return LocState.SPRINT
	return LocState.JOG


## Record a landing contact. Only a genuine fall (enough airborne time
## and downward speed) earns the one-shot land clip; stepping off a kerb
## or a terrain seam must not trigger it.
func notify_landed(air_time: float, fall_speed: float) -> bool:
	if air_time < land_min_air_time or fall_speed > -land_min_fall_speed:
		return false
	var dur := 0.35
	if is_instance_valid(_anim) and _anim.has_animation("Jump_Land"):
		dur = clampf(_anim.get_animation("Jump_Land").length, 0.2, 0.6)
	_land_timer = dur
	return true


## Recompute state from the given motion sample and apply its animation
## (unless a punch one-shot owns the player). Returns the new state;
## separated from _physics_process so tests drive it deterministically.
func refresh_locomotion(grounded: bool, h_speed: float, vel_y: float, run_input: bool) -> int:
	locomotion_state = compute_locomotion_state(h_speed, grounded, vel_y, run_input)
	_apply_state_animation()
	return locomotion_state


func _apply_state_animation() -> void:
	if not is_instance_valid(_anim):
		return
	if _anim.current_animation.begins_with("Punch") and _anim.is_playing():
		return
	var target: String = STATE_ANIMS.get(locomotion_state, "Idle")
	if _anim.current_animation != target and _anim.has_animation(target):
		_anim.play(target, 0.2)


## The Quaternius mannequin ships banana-yellow with purple joint bands.
## Recolour it into something that reads as clothes until we have real skins.
func _dress() -> void:
	var mesh: MeshInstance3D = $Model.find_child("Mannequin", true, false)
	if mesh == null:
		return
	var main: StandardMaterial3D = mesh.mesh.surface_get_material(0).duplicate()
	main.albedo_color = Color(0.30, 0.36, 0.44)  # slate-blue jacket
	main.metallic = 0.0
	main.roughness = 0.85  # fabric, not chrome
	mesh.set_surface_override_material(0, main)
	var joints: StandardMaterial3D = mesh.mesh.surface_get_material(1).duplicate()
	joints.albedo_color = Color(0.15, 0.16, 0.18)  # near-black seams
	joints.metallic = 0.0
	joints.roughness = 0.9
	mesh.set_surface_override_material(1, joints)


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif Input.is_action_pressed("jump"):
		velocity.y = jump_velocity

	var input := Vector2.ZERO
	if Input.is_action_pressed("move_forward"):
		input.y += 1.0
	if Input.is_action_pressed("move_back"):
		input.y -= 1.0
	if Input.is_action_pressed("move_right"):
		input.x += 1.0
	if Input.is_action_pressed("move_left"):
		input.x -= 1.0
	input = input.limit_length(1.0)

	running = Input.is_action_pressed("run")
	var speed := run_speed if running else walk_speed

	var direction := _camera_relative(input)
	var target := direction * speed
	var rate := acceleration if is_on_floor() else air_control
	velocity.x = move_toward(velocity.x, target.x, rate * delta * speed)
	velocity.z = move_toward(velocity.z, target.z, rate * delta * speed)

	# Face the way we're going.
	if direction.length_squared() > 0.01:
		var wanted := atan2(direction.x, direction.z)
		rotation.y = lerp_angle(rotation.y, wanted, turn_speed * delta)

	_punch_cooldown = maxf(_punch_cooldown - delta, 0.0)
	if Input.is_action_pressed("punch") and _punch_cooldown == 0.0:
		_punch_cooldown = 0.6
		_punch()
		_anim.play("Punch_Jab", 0.1)

	# Track the fall BEFORE move_and_slide zeroes vertical velocity on
	# contact, so landing detection sees the real descent speed.
	if not is_on_floor():
		_airborne_time += delta
		_fall_speed = minf(_fall_speed, velocity.y)
	move_and_slide()
	var grounded := is_on_floor()
	if grounded and not _was_grounded:
		notify_landed(_airborne_time, _fall_speed)
		_airborne_time = 0.0
		_fall_speed = 0.0
	elif grounded:
		_airborne_time = 0.0
		_fall_speed = 0.0
	if _land_timer > 0.0:
		_land_timer = maxf(_land_timer - delta, 0.0)
	_was_grounded = grounded
	var h_speed := Vector2(velocity.x, velocity.z).length()
	refresh_locomotion(grounded, h_speed, velocity.y, running)


## Knock down any ped close in front. The player model faces +Z.
func _punch() -> void:
	var forward := global_transform.basis.z
	for ped in get_tree().get_nodes_in_group("ped"):
		var to: Vector3 = ped.global_position - global_position
		if to.length() < 2.0 and to.normalized().dot(forward) > 0.2:
			ped.knock(randf_range(1.5, 3.0))


## Turn WASD into a world-space direction based on the active camera's yaw.
func _camera_relative(input: Vector2) -> Vector3:
	if is_zero_approx(input.length()):
		return Vector3.ZERO

	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector3(input.x, 0.0, -input.y)

	# Use the camera's *target* yaw, not its current basis. The camera lags behind
	# the player, so steering off its live orientation feeds back on itself and
	# curves a straight input into an arc.
	var follow_cam := cam as FollowCamera
	var basis := Basis(Vector3.UP, follow_cam.yaw) if follow_cam != null else cam.global_transform.basis
	var forward := -basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right := basis.x
	right.y = 0.0
	right = right.normalized()

	return (forward * input.y + right * input.x).normalized()


func get_speed_kmh() -> float:
	return Vector3(velocity.x, 0.0, velocity.z).length() * 3.6
