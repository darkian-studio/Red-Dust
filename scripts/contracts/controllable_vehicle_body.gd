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
