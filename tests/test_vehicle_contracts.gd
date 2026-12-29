extends GutTest
## M1 contracts: car/truck scenes conform to ControllableVehicleBody and
## expose safe typed access (speed/boosting/active) without duck-typing.

func _instantiate(path: String) -> Node:
	var scene := load(path) as PackedScene
	assert_not_null(scene, "scene loads: %s" % path)
	var node := scene.instantiate()
	add_child_autofree(node)
	return node


func test_car_conforms_to_vehicle_body_contract() -> void:
	var car := _instantiate("res://scenes/car.tscn")
	assert_true(car is ControllableVehicleBody)
	var body := car as ControllableVehicleBody
	assert_false(body.active, "parked car starts inactive")
	assert_false(body.boosting)
	assert_true(body.get_speed_kmh() >= 0.0)
	body.active = true
	assert_true(body.active)
	body.active = false
	assert_false(body.active)


func test_truck_conforms_to_vehicle_body_contract() -> void:
	var truck := _instantiate("res://scenes/truck.tscn")
	assert_true(truck is ControllableVehicleBody)
	var body := truck as ControllableVehicleBody
	assert_true(body.get_speed_kmh() >= 0.0)
	body.active = true
	assert_true(body.active)


func test_game_state_safe_accessors_on_foot() -> void:
	# GameState's checked accessors must report sane values with nobody
	# driving, without touching untyped members. Uses a minimal stand-in
	# scene entry: the real world is covered end-to-end by --contract-check.
	# Detached (not added to the tree): GameState._ready expects a $Player
	# child, which the real world scene provides and --contract-check covers.
	var game := GameState.new()
	assert_false(game.is_driving())
	assert_almost_eq(game.get_active_speed_kmh(), 0.0, 0.001)
	assert_false(game.is_active_boosting())
	game.free()
