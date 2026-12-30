extends ControllableVehicleBody
## Player car. Deliberately simple arcade handling - tune the exported values
## until the feel is right, then worry about making it look like a real car.
## Input comes from InputMap actions (see project.godot [input]): move_* for
## throttle/steering, boost (SHIFT), brake (SPACE), respawn (R). The shared
## vehicle contract (active/boosting/get_speed_kmh) lives in
## ControllableVehicleBody.

## Measured, not assumed: a positive engine_force pushes this chassis toward its
## local +Z, while the model (and Godot's usual convention) treats -Z as forward.
## So throttle is negated to drive the car nose-first.
const FORWARD := -1.0

@export_group("Power")
@export var max_engine_force := 2600.0
@export var top_speed_kmh := 175.0
## Held SHIFT: more force and a much higher ceiling.
@export var boost_force_multiplier := 1.9
@export var boost_top_speed_kmh := 265.0
## Reverse is deliberately weaker than forward.
@export var reverse_force_factor := 0.4

@export_group("Braking")
@export var max_brake_force := 45.0
## Light drag applied when coasting, so it rolls to a stop instead of forever.
@export var coast_brake := 2.0

@export_group("Steering")
@export var max_steer_angle := 0.5
## How fast the wheels turn toward the target angle. Lower feels heavier.
@export var steer_speed := 3.2
## Steering lock shrinks at speed so the car doesn't spin out at 200 km/h.
@export var high_speed_steer_factor := 0.35

@export_group("Recovery")
## Seconds on its roof before the car rights itself where it lies.
@export var self_right_delay := 2.0

var _spawn_transform: Transform3D
var _upside_down_for := 0.0


func _ready() -> void:
	add_to_group("vehicle")
	_apply_roster_config()
	_spawn_transform = global_transform
	var body := get_node_or_null("Body") as MeshInstance3D
	if body and body.material_override is StandardMaterial3D:
		var mat: StandardMaterial3D = body.material_override.duplicate()
		mat.albedo_color = body_color
		body.material_override = mat


## Ticket 008: the roster (VehicleRoster) is the single tuning source for
## every category. Sedan values reproduce the pre-roster car.tscn exports
## exactly (regression baseline); other categories differ by config.
func _apply_roster_config() -> void:
	var cfg := get_vehicle_config()
	mass = float(cfg.get("mass_kg", mass))
	max_engine_force = float(cfg.get("max_engine_force", max_engine_force))
	top_speed_kmh = float(cfg.get("top_speed_kmh", top_speed_kmh))
	boost_force_multiplier = float(cfg.get("boost_force_multiplier", boost_force_multiplier))
	boost_top_speed_kmh = float(cfg.get("boost_top_speed_kmh", boost_top_speed_kmh))
	reverse_force_factor = float(cfg.get("reverse_force_factor", reverse_force_factor))
	max_brake_force = float(cfg.get("max_brake_force", max_brake_force))
	coast_brake = float(cfg.get("coast_brake", coast_brake))
	max_steer_angle = float(cfg.get("max_steer_angle_rad", max_steer_angle))
	steer_speed = float(cfg.get("steer_speed_rad_s", steer_speed))
	high_speed_steer_factor = float(cfg.get("high_speed_steer_factor", high_speed_steer_factor))
	self_right_delay = float(cfg.get("self_right_delay_s", self_right_delay))
	# Anchor marker (scene-authored) must agree with roster data; warn loudly
	# on drift instead of silently driving from the wrong seat.
	var marker := get_node_or_null("DriverAnchor") as Node3D
	if marker != null:
		var cfg_anchor: Vector3 = cfg.get("driver_anchor_local", marker.position)
		if marker.position.distance_to(cfg_anchor) > 0.05:
			push_warning("car.gd: DriverAnchor %v != roster anchor %v for %s" % [marker.position, cfg_anchor, vehicle_type_id])


func _physics_process(delta: float) -> void:
	if not active:
		engine_force = 0.0
		brake = coast_brake
		steering = move_toward(steering, 0.0, steer_speed * delta)
		boosting = false
		_handle_recovery(delta)
		return

	var throttle := 0.0
	if Input.is_action_pressed("move_forward"):
		throttle += 1.0
	if Input.is_action_pressed("move_back"):
		throttle -= 1.0

	var steer_input := 0.0
	if Input.is_action_pressed("move_left"):
		steer_input += 1.0
	if Input.is_action_pressed("move_right"):
		steer_input -= 1.0

	var speed := get_speed_kmh()
	boosting = Input.is_action_pressed("boost") and throttle > 0.0

	# Taper power toward the speed ceiling so it doesn't accelerate forever.
	var ceiling := boost_top_speed_kmh if boosting else top_speed_kmh
	var power := 1.0 - clampf(speed / ceiling, 0.0, 1.0)
	var force := max_engine_force * power
	if boosting:
		force *= boost_force_multiplier
	if throttle < 0.0:
		force = max_engine_force * reverse_force_factor
	engine_force = FORWARD * throttle * force

	if Input.is_action_pressed("brake"):
		brake = max_brake_force
	elif is_zero_approx(throttle):
		brake = coast_brake
	else:
		brake = 0.0

	var speed_ratio := clampf(speed / 160.0, 0.0, 1.0)
	var lock := lerpf(max_steer_angle, max_steer_angle * high_speed_steer_factor, speed_ratio)
	steering = move_toward(steering, steer_input * lock, steer_speed * delta)

	_handle_recovery(delta)

	if Input.is_action_pressed("respawn"):
		respawn()


func respawn() -> void:
	global_transform = _spawn_transform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_upside_down_for = 0.0


## Flip the car back over in place rather than sending it to spawn - being
## stranded on your roof halfway across the map isn't interesting.
func _handle_recovery(delta: float) -> void:
	# Fell out of the world entirely - nothing to right, just go back to spawn.
	if global_position.y < -15.0:
		respawn()
		return

	if global_transform.basis.y.y > 0.2:
		_upside_down_for = 0.0
		return

	_upside_down_for += delta
	if _upside_down_for < self_right_delay:
		return

	_upside_down_for = 0.0
	var yaw := global_rotation.y
	global_transform = Transform3D(Basis(Vector3.UP, yaw), global_position + Vector3.UP * 1.5)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
