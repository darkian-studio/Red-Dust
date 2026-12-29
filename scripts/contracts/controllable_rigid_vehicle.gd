class_name ControllableRigidVehicle
extends RigidBody3D
## Typed contract for enterable vehicles built on a plain RigidBody3D
## (the helicopter). See ControllableVehicleBody for why the contract is
## split into two sibling bases: GDScript single inheritance cannot give
## VehicleBody3D and RigidBody3D a common script base.
##
## The API matches ControllableVehicleBody member for member:
## `active`, `boosting`, `get_speed_kmh()`, `_apply_active()`.

## Set by game.gd when the player gets in.
var active := false:
	set(value):
		active = value
		_apply_active(value)

## The helicopter has no boost; game/HUD code can still read this safely.
var boosting := false


## Hook for subclasses whose activation affects physics (e.g. the
## helicopter's gravity_scale). Intentionally a no-op here.
func _apply_active(_value: bool) -> void:
	pass


func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6
