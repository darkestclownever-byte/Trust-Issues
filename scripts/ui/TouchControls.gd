extends CanvasLayer
## Big semi-transparent touch buttons (min 96x96 logical px).
## LEFT/RIGHT bottom-left, JUMP bottom-right; in race mode a second,
## smaller set for P2 sits bottom-centre-right (on Android P2 uses a
## gamepad - see Player.gd). Godot GUI buttons track separate touch
## points, so hold-RIGHT + tap-JUMP multi-touch works naturally.
## 0.05s press feedback via scale/modulate tweens.

var _state: Array = [false, false, false, false, false, false]   ## P1 L/R/J, P2 L/R/J
var _buttons: Array = []
var _race_buttons: Array = []
var _tweens: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 20
	_build()


func _make_touch_button(text: String, pos: Vector2, sz: float, slot: int, font_size: int = 34) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.position = pos
	b.size = Vector2(sz, sz)
	b.pivot_offset = Vector2(sz, sz) * 0.5
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.95))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.16, 0.16, 0.20, 0.42)
	normal.border_color = Color(1, 1, 1, 0.45)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(14)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.90, 0.22, 0.27, 0.65)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", normal)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", normal)
	b.button_down.connect(func() -> void: _set_slot(slot, true, b))
	b.button_up.connect(func() -> void: _set_slot(slot, false, b))
	add_child(b)
	return b


func _build() -> void:
	var jump_y := 720.0 - 132.0
	var left_b := _make_touch_button("<", Vector2(20, jump_y), 112.0, 0)
	var right_b := _make_touch_button(">", Vector2(146, jump_y), 112.0, 1)
	var jump_b := _make_touch_button("JUMP", Vector2(1280.0 - 172.0, jump_y - 8.0), 128.0, 2, 30)
	_buttons = [left_b, right_b, jump_b]
	# P2 (race only): smaller set, bottom centre-right, cyan tint
	var p2_y := 720.0 - 112.0
	var l2 := _make_touch_button("<", Vector2(760, p2_y), 88.0, 3, 28)
	var r2 := _make_touch_button(">", Vector2(858, p2_y), 88.0, 4, 28)
	var j2 := _make_touch_button("JUMP", Vector2(956, p2_y - 6.0), 96.0, 5, 22)
	for b in [l2, r2, j2]:
		(b as Button).modulate = Color(0.75, 0.95, 1.0, 0.95)
		_race_buttons.append(b)
	set_race_mode(false)


func _set_slot(slot: int, down: bool, b: Button) -> void:
	_state[slot] = down
	var key := b.get_instance_id()
	if _tweens.has(key) and (_tweens[key] as Tween).is_valid():
		(_tweens[key] as Tween).kill()
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(b, "scale", Vector2(0.90, 0.90) if down else Vector2.ONE, 0.05)
	_tweens[key] = tw


func set_race_mode(on: bool) -> void:
	for b in _race_buttons:
		(b as CanvasItem).visible = on
	if not on:
		_state[3] = false
		_state[4] = false
		_state[5] = false


func set_controls_visible(on: bool) -> void:
	visible = on
	if not on:
		for i in _state.size():
			_state[i] = false


func _slot_for(player_index: int, kind: int) -> int:
	return player_index * 3 + kind


func is_touch_left(player_index: int) -> bool:
	return bool(_state[_slot_for(player_index, 0)])


func is_touch_right(player_index: int) -> bool:
	return bool(_state[_slot_for(player_index, 1)])


func is_touch_jump(player_index: int) -> bool:
	return bool(_state[_slot_for(player_index, 2)])
