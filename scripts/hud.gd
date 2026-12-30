extends CanvasLayer
## Readout for whatever the player is currently controlling, plus the
## context prompt for getting in and out of cars.

@onready var _speed: Label = $Speed
@onready var _prompt: Label = $Prompt

var _game: GameState


func _ready() -> void:
	_game = get_tree().get_first_node_in_group("game") as GameState


func _process(_delta: float) -> void:
	if _game == null:
		_game = get_tree().get_first_node_in_group("game") as GameState
		return

	if _game.get_active() == null:
		return

	if _game.is_driving():
		_speed.text = "%d km/h" % roundi(_game.get_active_speed_kmh())
		if _game.is_active_boosting():
			_speed.text += "   BOOST"
			_speed.modulate = Color(1.0, 0.72, 0.3)
		else:
			_speed.modulate = Color.WHITE
		var name_out := _game.get_vehicle_display_name(_game.driving) if _game.driving != null else ""
		_prompt.text = ("E   get out (%s)" % name_out) if name_out != "" else "E   get out"
	else:
		_speed.text = "on foot"
		_speed.modulate = Color.WHITE
		var near_name := _game.get_nearest_vehicle_name()
		# Keyboard E and the touch ENTER button press the same interact action.
		_prompt.text = ("E   get in (%s, driver side)" % near_name) if near_name != "" else ("E   get in" if _game.nearest_vehicle() != null else "")
