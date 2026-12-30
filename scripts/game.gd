class_name GameState
extends Node3D
## Owns the on-foot / in-car state. Everything that needs to know "what is the
## player controlling right now" asks here rather than guessing from groups,
## through the typed contract accessors below.
##
## Typed vehicle contract: cars/trucks are ControllableVehicleBody
## (VehicleBody3D), the helicopter is ControllableRigidVehicle (RigidBody3D).
## GDScript single inheritance gives them no common script base, so `driving`
## is stored as their common engine supertype RigidBody3D and every contract
## access goes through the `is`-checked helpers in this file -- statically
## checked casts, no duck-typed `.active` / `.get_speed_kmh()` / `.boosting`
## access on untyped group members.

signal active_changed(node: Node3D)

## How close you have to be to a car to get in.
@export var enter_distance := 4.5

@onready var player: OnFootPlayer = $Player

## The vehicle currently being driven, or null on foot. Contract members are
## only touched via set_vehicle_active()/get_active_speed_kmh()/
## is_active_boosting() below.
var driving: RigidBody3D = null


func _ready() -> void:
	add_to_group("game")
	# Cars sit in the world unattended until someone gets in.
	for vehicle in _contract_vehicles():
		set_vehicle_active(vehicle, false)


func _process(_delta: float) -> void:
	# A driven vehicle that is freed (scene reload, streamed cleanup)
	# must never leave the player hidden/controlled-by-nothing.
	if driving != null and not is_instance_valid(driving):
		driving = null
		_set_player_present(true)
		player.reset_locomotion()
		active_changed.emit(player)
		return
	# Keep the (hidden) player attached at the driver anchor while driving
	# so state is always at the correct seat, never stale inside old bodywork.
	if driving is ControllableVehicleBody:
		place_player_at_driver_anchor()


## Typed display name for HUD prompts ("" for non-roster vehicles).
func get_vehicle_display_name(vehicle: RigidBody3D) -> String:
	if vehicle is ControllableVehicleBody:
		return (vehicle as ControllableVehicleBody).get_display_name()
	return ""


func get_nearest_vehicle_name() -> String:
	var v := nearest_vehicle()
	return get_vehicle_display_name(v) if v != null else ""


## Snap the on-foot body to the driven vehicle's driver anchor, facing
## along vehicle forward. Returns false when not in a roster vehicle.
func place_player_at_driver_anchor() -> bool:
	if driving is ControllableVehicleBody:
		var vb := driving as ControllableVehicleBody
		var anchor_tf := vb.global_transform * Transform3D(Basis.IDENTITY, vb.get_driver_anchor_local())
		player.global_position = anchor_tf.origin
		player.rotation = Vector3(0.0, vb.global_rotation.y, 0.0)
		player.velocity = Vector3.ZERO
		return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and not (event is InputEventKey and event.echo):
		if driving != null:
			exit_vehicle()
		else:
			enter_nearest_vehicle()
	elif event.is_action_pressed("respawn") and not (event is InputEventKey and event.echo) and driving == null:
		# On foot: Harare spawn (vehicle respawn is car.gd's own R handling).
		var harare := get_tree().get_first_node_in_group("harare_world") as HarareWorldRuntime
		if harare != null:
			harare.respawn_player()


## What the camera should follow and the HUD should report on.
func get_active() -> Node3D:
	return driving if driving != null else player


func is_driving() -> bool:
	return driving != null


## Speed of whatever is currently controlled (player or vehicle), km/h.
func get_active_speed_kmh() -> float:
	var subject := get_active()
	if subject is OnFootPlayer:
		return subject.get_speed_kmh()
	if subject is ControllableVehicleBody:
		return subject.get_speed_kmh()
	if subject is ControllableRigidVehicle:
		return subject.get_speed_kmh()
	return 0.0


## True only while a powered vehicle is boosting; false on foot/in the heli.
func is_active_boosting() -> bool:
	if driving is ControllableVehicleBody:
		return driving.boosting
	if driving is ControllableRigidVehicle:
		return driving.boosting
	return false


## Activate/deactivate a vehicle through its typed contract.
func set_vehicle_active(vehicle: RigidBody3D, value: bool) -> void:
	if vehicle is ControllableVehicleBody:
		vehicle.active = value
	elif vehicle is ControllableRigidVehicle:
		vehicle.active = value
	else:
		push_warning("game.gd: 'vehicle' group member %s does not implement a vehicle contract" % vehicle)


## Every enterable vehicle, typed. Group members that are not RigidBody3D
## contract vehicles are skipped (and would warn on activation attempts).
func _contract_vehicles() -> Array[RigidBody3D]:
	var vehicles: Array[RigidBody3D] = []
	for node in get_tree().get_nodes_in_group("vehicle"):
		var vehicle := node as RigidBody3D
		if vehicle != null:
			vehicles.append(vehicle)
	return vehicles


## Nearest vehicle in range, or null. Also used to decide whether to show the prompt.
## Range is per-category (VehicleRoster enter_distance_m; GameState's
## enter_distance export remains the fallback for non-roster vehicles).
func nearest_vehicle() -> RigidBody3D:
	var best: RigidBody3D = null
	var best_distance := INF
	for vehicle in _contract_vehicles():
		if vehicle == driving:
			continue
		var limit := enter_distance
		if vehicle is ControllableVehicleBody:
			limit = float((vehicle as ControllableVehicleBody).get_vehicle_config().get("enter_distance_m", limit))
		var distance := player.global_position.distance_to(vehicle.global_position)
		if distance < limit and distance < best_distance:
			best_distance = distance
			best = vehicle
	return best


func enter_nearest_vehicle() -> void:
	var vehicle := nearest_vehicle()
	if vehicle == null:
		return

	driving = vehicle
	set_vehicle_active(vehicle, true)
	# Place (hidden) at the correct RHD driver seat first, then disable
	# on-foot control: never simultaneous player + vehicle control.
	place_player_at_driver_anchor()
	player.reset_locomotion()
	_set_player_present(false)
	active_changed.emit(vehicle)


func exit_vehicle() -> void:
	if driving == null:
		return

	# Step out beside the vehicle. In the dense Harare world a fixed offset
	# can land inside a building footprint or off terrain, so prefer the
	# runtime's validated candidates (terrain + footprint + ground ray +
	# obstacle capsule); the roster driver-side candidate is the
	# no-runtime fallback (still validated clear of the vehicle proxy).
	var harare := get_tree().get_first_node_in_group("harare_world") as HarareWorldRuntime
	if harare != null and harare.ready_ok:
		player.global_position = harare.find_safe_exit_position(driving)
	else:
		player.global_position = _fallback_exit_position(driving)
	player.velocity = Vector3.ZERO

	set_vehicle_active(driving, false)
	if driving is ControllableVehicleBody:
		driving.engine_force = 0.0
	driving = null
	_set_player_present(true)
	player.reset_locomotion()
	active_changed.emit(player)


## No-Harare-runtime exit: first roster candidate (driver side, scaled to
## the category's collision proxy) that is clear of the vehicle body.
func _fallback_exit_position(vehicle: RigidBody3D) -> Vector3:
	var cfg: Dictionary = VehicleRoster.get_config("sedan")
	if vehicle is ControllableVehicleBody:
		cfg = (vehicle as ControllableVehicleBody).get_vehicle_config()
	for cand in VehicleRoster.exit_candidates(vehicle.global_transform, cfg):
		if not VehicleRoster.is_point_inside_vehicle(cand, vehicle.global_transform, cfg, 0.35):
			return cand + Vector3.UP * 0.2
	var side := vehicle.global_transform.basis.x.normalized()
	return vehicle.global_position + side * 2.2 + Vector3.UP * 0.4


func _set_player_present(present: bool) -> void:
	player.visible = present
	player.set_physics_process(present)
	# Deferred because collision state can't change during a physics callback.
	player.get_node("Collision").set_deferred("disabled", not present)
