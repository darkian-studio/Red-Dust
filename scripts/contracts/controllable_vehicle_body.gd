class_name ControllableVehicleBody
extends VehicleBody3D
## Typed contract for enterable vehicles built on VehicleBody3D (car/truck).
##
## Godot/GDScript has single inheritance: VehicleBody3D and the helicopter's
## plain RigidBody3D share no script base that both could extend while the car
## keeps its VehicleBody3D physics. So the common vehicle contract exists as
## two sibling bases with an identical API -- this one, and
## ControllableRigidVehicle (extends RigidBody3D) for the helicopter.
## game.gd accesses either through statically checked `is` casts to one of
## these classes instead of duck-typed property access on group members.

## Paint job for the "Body" mesh, applied on spawn. Lives on the contract so
## parked_cars.gd can set it on a typed reference.
@export var body_color := Color(0.72, 0.19, 0.16)

## Ticket 008 roster category id ("sedan"/"pickup"/"kombi"/"truck"; empty
## legacy scenes resolve to the sedan baseline in VehicleRoster). The
## authoritative handling/collision/anchor/camera data lives in
## VehicleRoster.CONFIGS, not in per-scene conditionals.
@export var vehicle_type_id := ""


## Roster config for this vehicle (duplicate; sedan baseline if unknown).
func get_vehicle_config() -> Dictionary:
	return VehicleRoster.get_config(vehicle_type_id)


func get_display_name() -> String:
	return str(get_vehicle_config().get("display_name", "Vehicle"))


## Vehicle-local driver seat anchor (RHD: +X for Zimbabwe LHT).
func get_driver_anchor_local() -> Vector3:
	var marker := get_node_or_null("DriverAnchor") as Node3D
	if marker != null:
		return marker.position
	return get_vehicle_config().get("driver_anchor_local", Vector3(0.45, 0.35, -0.35))


func get_driver_anchor_global() -> Vector3:
	return global_transform * get_driver_anchor_local()


## Entry point just outside the driver door (driver side), for prompts
## and scripted entry: anchor pushed out to the collision proxy side.
func get_entry_point_global() -> Vector3:
	var anchor := get_driver_anchor_local()
	var size: Vector3 = get_vehicle_config().get("collision_size_m", Vector3(1.9, 1.1, 4.2))
	var side := 1.0 if anchor.x >= 0.0 else -1.0
	var local := Vector3(side * (size.x * 0.5 + 0.6), 0.3, anchor.z)
	return global_transform * local


func get_camera_distance() -> float:
	return float(get_vehicle_config().get("camera_distance_m", 9.0))


func get_camera_height() -> float:
	return float(get_vehicle_config().get("camera_height_m", 3.4))

## Set by game.gd when the player gets in. Parked vehicles ignore input.
var active := false:
	set(value):
		active = value
		_apply_active(value)

## True while boost input is engaged (only meaningful for powered vehicles;
## the helicopter never boosts and leaves this false).
var boosting := false


## Hook for subclasses whose activation affects physics (e.g. the
## helicopter's gravity_scale). Intentionally a no-op here.
func _apply_active(_value: bool) -> void:
	pass


func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6
