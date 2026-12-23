extends Control
## Door select: 16 doors in a grid (locked greyed with a lock), and a
## stage panel for the selected door showing its 5 stages with deaths,
## best times, clear ticks - and which stages hide a purple key.

var _selected_door: int = 1
var _door_buttons: Array = []
var _stage_box: VBoxContainer
var _panel_title: Label
var _play_button: Button
var _secret_button: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_selected_door = clampi(SaveManager.next_unfinished_stage().x, 1, 16)
	if not SaveManager.is_door_unlocked(_selected_door):
		_selected_door = SaveManager.highest_unlocked_door()
	_build()


func _main() -> Node:
	return get_tree().get_first_node_in_group("scene_manager")


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UITheme.COL_BG)


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = UITheme.COL_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var title_text := "SELECT A DOOR" + ("  (2P RACE)" if GameState.is_race() else "")
	var title := UITheme.make_label(title_text, 40)
	title.position = Vector2(0, 14)
	title.size = Vector2(size.x, 52)
	add_child(title)

	var sub := UITheme.make_label(
		"Keys: %d/10      Stages cleared: %d/80      Total deaths: %d" % [SaveManager.key_count(), SaveManager.completed_count(), SaveManager.total_deaths()],
		20, UITheme.COL_DIM)
	sub.position = Vector2(0, 66)
	sub.size = Vector2(size.x, 28)
	add_child(sub)

	# door grid (left)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.position = Vector2(48, 120)
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	add_child(grid)
	for d in range(1, 17):
		var unlocked := SaveManager.is_door_unlocked(d) or GameState.is_race()
		var cleared := 0
		for s in range(1, 6):
			if SaveManager.is_completed(d, s):
				cleared += 1
		var b := UITheme.make_button("", 24, Vector2(148, 104))
		var txt := "DOOR %d" % d
		if not unlocked:
			txt += "\nLOCKED"
		else:
			txt += "\n%d/5" % cleared
			if cleared == 5:
				txt += "  *"
		b.text = txt
		b.disabled = not unlocked
		var door_no := d
		b.pressed.connect(func() -> void:
			AudioManager.play_sfx("click")
			_select_door(door_no))
		grid.add_child(b)
		_door_buttons.append(b)

	# stage panel (right)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.panel_box())
	panel.position = Vector2(790, 120)
	panel.size = Vector2(446, 500)
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	_panel_title = UITheme.make_label("DOOR 1", 30)
	v.add_child(_panel_title)
	_stage_box = VBoxContainer.new()
	_stage_box.add_theme_constant_override("separation", 8)
	v.add_child(_stage_box)

	_play_button = UITheme.make_button("PLAY", 26, Vector2(400, 54))
	_play_button.pressed.connect(_on_play_pressed)
	v.add_child(_play_button)

	_secret_button = UITheme.make_button("??  SECRET DOOR  ??", 24, Vector2(400, 52))
	_secret_button.add_theme_color_override("font_color", UITheme.COL_KEY)
	_secret_button.visible = SaveManager.all_keys_found() or SaveManager.secret_revealed
	_secret_button.pressed.connect(func() -> void:
		AudioManager.play_sfx("key")
		GameState.start_single(GameState.SECRET_DOOR, 1)
		var m := _main()
		if m != null:
			m.call("show_game"))
	v.add_child(_secret_button)

	var back_b := UITheme.make_button("< TITLE", 24, Vector2(200, 54))
	back_b.position = Vector2(48, 640)
	back_b.size = Vector2(200, 54)
	back_b.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		var m := _main()
		if m != null:
			m.call("show_title"))
	add_child(back_b)

	var how := UITheme.make_label(
		"Clear stage 5 to unlock the next door.  Race: first to the door wins the round, best of 5." if GameState.is_race() else
		"Clear stage 5 to unlock the next door.  Purple keys hide in 10 stages.",
		19, UITheme.COL_DIM)
	how.set_anchors_preset(Control.PRESET_TOP_WIDE)
	how.offset_left = 270
	how.offset_right = -40
	how.offset_top = 652
	how.offset_bottom = 682
	add_child(how)

	_select_door(_selected_door)


func _select_door(d: int) -> void:
	_selected_door = d
	for i in _door_buttons.size():
		var b := _door_buttons[i] as Button
		b.modulate = Color(1.35, 1.25, 1.0) if i + 1 == d else Color.WHITE
	_panel_title.text = "DOOR %d" % d
	# rebuild stage rows
	for child in _stage_box.get_children():
		_stage_box.remove_child(child)
		child.queue_free()
	var first_unfinished := 1
	for s in range(1, 6):
		var done := SaveManager.is_completed(d, s)
		if s == first_unfinished and done:
			first_unfinished = s + 1
		var lv := LevelDatabase.get_level(d, s)
		var parts: Array[String] = []
		parts.append("STAGE %d" % s)
		if done:
			parts.append("[CLEAR]")
		var deaths := SaveManager.get_deaths(d, s)
		if deaths > 0:
			parts.append("deaths %d" % deaths)
		var best := SaveManager.get_best_time(d, s)
		if best >= 0.0:
			parts.append(SaveManager.format_time(best))
		if lv.key_id > 0:
			if SaveManager.has_key(lv.key_id):
				parts.append("[KEY %d GOT]" % lv.key_id)
			else:
				parts.append("[KEY ?]")
		var b := UITheme.make_button("   ".join(PackedStringArray(parts)), 21, Vector2(398, 46))
		if lv.key_id > 0 and not SaveManager.has_key(lv.key_id):
			b.add_theme_color_override("font_color", Color(0.85, 0.70, 1.0))
		var stage_no := s
		b.pressed.connect(func() -> void:
			AudioManager.play_sfx("click")
			_launch(stage_no))
		_stage_box.add_child(b)
	var play_stage := clampi(first_unfinished, 1, 5)
	_play_button.text = ("START RACE (STAGE %d)" % play_stage) if GameState.is_race() else ("PLAY STAGE %d" % play_stage)
	_play_button.set_meta("stage", play_stage)


func _on_play_pressed() -> void:
	AudioManager.play_sfx("click")
	_launch(int(_play_button.get_meta("stage", 1)))


func _launch(stage: int) -> void:
	if GameState.is_race():
		GameState.start_race_match(_selected_door, stage)
	else:
		GameState.start_single(_selected_door, stage)
	var m := _main()
	if m != null:
		m.call("show_game")
