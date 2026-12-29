extends CanvasLayer
## Touch input adapter (M2 prototype). Turns on-screen touch controls into the
## same InputMap actions gameplay already polls (move_*, run/boost/descend,
## jump/brake/climb, interact, punch); no gameplay script has a touch branch.
## The left virtual stick drives on-foot movement, vehicle steering/throttle
## and helicopter translation/yaw through move_*; the right-side drag area
## orbits the follow camera; context buttons map by control mode (on foot:
## jump/run, car: brake/boost, helicopter: climb/descend) so the helicopter
## gets controls without expanding its scope.
##
## Hidden unless a touchscreen is available or `--touch-controls` is passed
## (desktop test hook). Multi-touch: the stick, look area and each Button
## track independent touches, so e.g. steering + throttle + look can be held
## at once. Focus loss / pause releases every held action so nothing sticks.

const STICK_RADIUS := 70.0
const STICK_DEADZONE := 0.22

var _stick: _Stick
var _look_area: Control
var _mode_label: Label
var _btn_a: Button
var _btn_b: Button
var _btn_punch: Button
var _btn_pause: Button
var _pause_overlay: PanelContainer
var _game: GameState
var _camera: FollowCamera
var _held: Dictionary = {}  # action -> true, actions this adapter pressed
var _stick_value := Vector2.ZERO
var _forced := false


class _Stick:
	extends Control
	var value := Vector2.ZERO
	var knob_pos := Vector2.ZERO
	var _touch_index := -1

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			var t := event as InputEventScreenTouch
			if t.pressed and _touch_index == -1:
				_touch_index = t.index
				_update(t.position)
			elif not t.pressed and t.index == _touch_index:
				_touch_index = -1
				value = Vector2.ZERO
				knob_pos = Vector2.ZERO
				queue_redraw()
		elif event is InputEventScreenDrag:
			var d := event as InputEventScreenDrag
			if d.index == _touch_index:
				_update(d.position)

	func _update(local_pos: Vector2) -> void:
		var centre := size * 0.5
		var offset := local_pos - centre
		if offset.length() > STICK_RADIUS:
			offset = offset.normalized() * STICK_RADIUS
		knob_pos = centre + offset
		value = offset / STICK_RADIUS
		queue_redraw()

	func _draw() -> void:
		var centre := size * 0.5
		draw_circle(centre, STICK_RADIUS, Color(1, 1, 1, 0.10))
		draw_arc(centre, STICK_RADIUS, 0.0, TAU, 48, Color(1, 1, 1, 0.45), 3.0)
		var k := knob_pos if knob_pos != Vector2.ZERO else centre
		draw_circle(k, 28.0, Color(1, 1, 1, 0.35))
		draw_arc(k, 28.0, 0.0, TAU, 32, Color(1, 1, 1, 0.7), 3.0)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args() + OS.get_cmdline_args()
	_forced = "--touch-controls" in args or OS.has_feature("android")
	_build()
	visible = _forced or DisplayServer.is_touchscreen_available()
	get_viewport().size_changed.connect(_layout)
	_layout()


func is_touch_mode() -> bool:
	return visible


func _build() -> void:
	# Look area first so buttons/stick (later siblings) win touches over it.
	_look_area = Control.new()
	_look_area.name = "LookArea"
	_look_area.mouse_filter = Control.MOUSE_FILTER_STOP
	_look_area.gui_input.connect(_on_look_input)
	add_child(_look_area)

	_stick = _Stick.new()
	_stick.name = "Stick"
	add_child(_stick)

	_btn_a = _make_button("A")
	_btn_a.button_down.connect(func() -> void: _press(_action_a()))
	_btn_a.button_up.connect(func() -> void: _release(_action_a()))
	_btn_b = _make_button("B")
	_btn_b.button_down.connect(func() -> void: _press(_action_b()))
	_btn_b.button_up.connect(func() -> void: _release(_action_b()))

	var interact := _make_button("ENTER")
	interact.button_down.connect(func() -> void: _press("interact"))
	interact.button_up.connect(func() -> void: _release("interact"))

	_btn_punch = _make_button("PUNCH")
	_btn_punch.button_down.connect(func() -> void: _press("punch"))
	_btn_punch.button_up.connect(func() -> void: _release("punch"))

	_btn_pause = _make_button("II")
	_btn_pause.button_down.connect(_pause)

	_mode_label = Label.new()
	_mode_label.name = "ModeLabel"
	_mode_label.add_theme_font_size_override("font_size", 20)
	_mode_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	_mode_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	_mode_label.text = "ON FOOT"
	add_child(_mode_label)

	var resume := Button.new()
	resume.text = "RESUME"
	resume.pressed.connect(_resume)
	_pause_overlay = PanelContainer.new()
	_pause_overlay.add_theme_stylebox_override("panel", _panel_style())
	_pause_overlay.add_child(resume)
	_pause_overlay.visible = false
	add_child(_pause_overlay)


func _make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 22)
	b.modulate = Color(1, 1, 1, 0.85)
	add_child(b)
	return b


func _panel_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0, 0, 0, 0.55)
	s.corner_radius_top_left = 12
	s.corner_radius_top_right = 12
	s.corner_radius_bottom_left = 12
	s.corner_radius_bottom_right = 12
	s.content_margin_left = 24
	s.content_margin_right = 24
	s.content_margin_top = 16
	s.content_margin_bottom = 16
	return s


## Keep every control inside the display safe area and scale the layout from
## the viewport size (no fixed desktop pixel coordinates).
func _layout() -> void:
	if _stick == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var insets := _safe_insets()
	var s := clampf(minf(vp.x, vp.y) / 720.0, 0.8, 1.35)
	var stick_size := 2.0 * STICK_RADIUS * s

	_look_area.position = Vector2(vp.x * 0.42, insets.y)
	_look_area.size = Vector2(vp.x * 0.58 - insets.z, vp.y - insets.y - insets.w)

	_stick.position = Vector2(insets.x + 16.0, vp.y - insets.w - stick_size - 16.0)
	_stick.size = Vector2(stick_size, stick_size)

	var btn := 76.0 * s
	var edge_x := vp.x - insets.z - btn - 18.0
	var base_y := vp.y - insets.w - btn - 18.0
	_btn_a.position = Vector2(edge_x, base_y)
	_btn_a.size = Vector2(btn, btn)
	_btn_b.position = Vector2(edge_x - btn - 14.0, base_y)
	_btn_b.size = Vector2(btn, btn)
	var interact := _find_button("ENTER")
	if interact != null:
		interact.size = Vector2(btn * 1.25, btn * 0.75)
		interact.position = Vector2(vp.x - insets.z - interact.size.x - 18.0, base_y - btn - 14.0)
	_btn_punch.position = Vector2(edge_x - btn - 14.0, base_y - btn - 14.0)
	_btn_punch.size = Vector2(btn, btn * 0.75)
	_btn_pause.position = Vector2(vp.x - insets.z - 64.0, insets.y + 10.0)
	_btn_pause.size = Vector2(56, 48)
	# Top-centre: the desktop HUD labels occupy the top-left corner, so the
	# mode indicator must not overdraw them on touch devices.
	_mode_label.position = Vector2(vp.x * 0.5 - 60.0, insets.y + 8.0)
	_pause_overlay.position = (vp - _pause_overlay.get_combined_minimum_size()) * 0.5


func _find_button(text: String) -> Button:
	for child in get_children():
		var b := child as Button
		if b != null and b.text == text:
			return b
	return null


func _safe_insets() -> Vector4:
	# DisplayServer safe area is in screen-global pixels; only its insets
	# relative to the window are meaningful here. Fall back to small margins.
	var base := Vector4(14.0, 14.0, 14.0, 18.0)
	var safe := DisplayServer.get_display_safe_area()
	var win_pos := DisplayServer.window_get_position()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return base
	var left := float(safe.position.x - win_pos.x)
	var top := float(safe.position.y - win_pos.y)
	var right := float(win_pos.x + DisplayServer.window_get_size().x - (safe.position.x + safe.size.x))
	var bottom := float(win_pos.y + DisplayServer.window_get_size().y - (safe.position.y + safe.size.y))
	if left < 0.0 or top < 0.0 or right < 0.0 or bottom < 0.0:
		return base
	return Vector4(maxf(left, 8.0), maxf(top, 8.0), maxf(right, 8.0), maxf(bottom, 8.0))


func _process(_delta: float) -> void:
	if not visible:
		return
	if _game == null:
		_game = get_tree().get_first_node_in_group("game") as GameState
	if _camera == null:
		for n in get_tree().get_nodes_in_group("camera3d"):
			_camera = n as FollowCamera
		if _camera == null and get_tree().current_scene != null:
			_camera = get_tree().current_scene.find_child("FollowCamera", true, false) as FollowCamera
	var new_value := _stick.value
	if _stick_value.distance_squared_to(new_value) > 0.0001:
		_stick_value = new_value
		apply_stick_vector(new_value)
	_update_mode_label()


func _update_mode_label() -> void:
	if _game == null:
		return
	var driving := _game.is_driving()
	_btn_punch.visible = not driving
	if not driving:
		_mode_label.text = "ON FOOT"
		_btn_a.text = "JUMP"
		_btn_b.text = "RUN"
	elif _game.driving is ControllableRigidVehicle:
		_mode_label.text = "HELICOPTER"
		_btn_a.text = "UP"
		_btn_b.text = "DOWN"
	else:
		_mode_label.text = "DRIVING"
		_btn_a.text = "BRAKE"
		_btn_b.text = "BOOST"


func _action_a() -> String:
	if _game != null and _game.is_driving():
		return "climb" if _game.driving is ControllableRigidVehicle else "brake"
	return "jump"


func _action_b() -> String:
	if _game != null and _game.is_driving():
		return "descend" if _game.driving is ControllableRigidVehicle else "boost"
	return "run"


func _on_look_input(event: InputEvent) -> void:
	if event is InputEventScreenDrag and _camera != null:
		_camera.apply_look_delta((event as InputEventScreenDrag).relative)


## Map a stick vector (y down positive on screen) onto move_* actions.
## Public so unit tests can drive the adapter without synthesizing touches.
func apply_stick_vector(v: Vector2) -> void:
	_set_action("move_forward", v.y < -STICK_DEADZONE)
	_set_action("move_back", v.y > STICK_DEADZONE)
	_set_action("move_left", v.x < -STICK_DEADZONE)
	_set_action("move_right", v.x > STICK_DEADZONE)


func _press(action: String) -> void:
	_set_action(action, true)


func _release(action: String) -> void:
	_set_action(action, false)


func _set_action(action: String, pressed: bool) -> void:
	if pressed:
		_held[action] = true
	else:
		_held.erase(action)
	var ev := InputEventAction.new()
	ev.action = StringName(action)
	ev.pressed = pressed
	Input.parse_input_event(ev)


## Release everything this adapter pressed (focus loss, pause, hide).
func release_all() -> void:
	for action in _held.keys():
		var ev := InputEventAction.new()
		ev.action = StringName(action)
		ev.pressed = false
		Input.parse_input_event(ev)
	_held.clear()
	_stick_value = Vector2.ZERO


func _pause() -> void:
	release_all()
	get_tree().paused = true
	_pause_overlay.visible = true


func _resume() -> void:
	_pause_overlay.visible = false
	get_tree().paused = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		release_all()
