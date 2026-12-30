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
func nearest_vehicle() -> RigidBody3D:
	var best: RigidBody3D = null
	var best_distance := enter_distance
	for vehicle in _contract_vehicles():
		var distance := player.global_position.distance_to(vehicle.global_position)
		if distance < best_distance:
			best_distance = distance
			best = vehicle
	return best


func enter_nearest_vehicle() -> void:
	var vehicle := nearest_vehicle()
	if vehicle == null:
		return

	driving = vehicle
	set_vehicle_active(vehicle, true)
	_set_player_present(false)
	active_changed.emit(vehicle)


func exit_vehicle() -> void:
	if driving == null:
		return

	# Step out beside the vehicle. In the dense Harare world a fixed offset
	# can land inside a building footprint or off terrain, so prefer the
	# runtime's validated candidates (terrain + footprint + ground ray);
	# the legacy left-side offset is only the no-runtime fallback.
	var side := driving.global_transform.basis.x.normalized()
	var harare := get_tree().get_first_node_in_group("harare_world") as HarareWorldRuntime
	if harare != null and harare.ready_ok:
		player.global_position = harare.find_safe_exit_position(driving)
	else:
		player.global_position = driving.global_position - side * 2.2 + Vector3.UP * 0.4
	player.velocity = Vector3.ZERO

	set_vehicle_active(driving, false)
	if driving is ControllableVehicleBody:
		driving.engine_force = 0.0
	driving = null
	_set_player_present(true)
	active_changed.emit(player)


func _set_player_present(present: bool) -> void:
	player.visible = present
	player.set_physics_process(present)
	# Deferred because collision state can't change during a physics callback.
	player.get_node("Collision").set_deferred("disabled", not present)
