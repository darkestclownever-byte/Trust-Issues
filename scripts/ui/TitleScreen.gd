extends Control
## Title screen. All art is drawn in _draw() (no textures).
## PLAY -> door select. 2 PLAYER -> door select in race mode.
## CONTINUE jumps straight to the first unfinished stage.

const SettingsMenuScript := preload("res://scripts/ui/SettingsMenu.gd")

var _settings: Control


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()


func _main() -> Node:
	return get_tree().get_first_node_in_group("scene_manager")


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UITheme.COL_BG)
	# faint tile grid
	var grid_col := Color(1, 1, 1, 0.03)
	var gx := 0.0
	while gx < size.x:
		draw_rect(Rect2(gx, 0, 1, size.y), grid_col)
		gx += 32.0
	var gy := 0.0
	while gy < size.y:
		draw_rect(Rect2(0, gy, size.x, 1), grid_col)
		gy += 32.0
	# floor strip with two doors: one gold (real), one cracked (fake)
	var floor_y := size.y - 56.0
	draw_rect(Rect2(0, floor_y, size.x, 5.0), UITheme.COL_TILE.lightened(0.3))
	draw_rect(Rect2(0, floor_y + 5.0, size.x, size.y - floor_y - 5.0), UITheme.COL_TILE.darkened(0.45))
	var door_pos := Vector2(size.x * 0.5 - 180.0, floor_y)
	_draw_door(door_pos, false)
	_draw_door(door_pos + Vector2(360, 0), true)
	# a tiny white player between the doors, deciding
	var p := door_pos + Vector2(180, -12)
	draw_rect(Rect2(p.x - 7, p.y - 10, 14, 20), UITheme.COL_PLAYER)
	draw_rect(Rect2(p.x - 1, p.y - 4, 2, 3), Color(0.05, 0.05, 0.07))
	draw_rect(Rect2(p.x + 3, p.y - 4, 2, 3), Color(0.05, 0.05, 0.07))


func _draw_door(bottom_center: Vector2, fake: bool) -> void:
	var w := 54.0
	var h := 84.0
	var rect := Rect2(bottom_center.x - w * 0.5, bottom_center.y - h, w, h)
	draw_rect(rect, Color(0.16, 0.13, 0.08))
	draw_rect(Rect2(rect.position + Vector2(6, 6), Vector2(w - 12, h - 6)), UITheme.COL_DOOR)
	draw_rect(Rect2(rect.position + Vector2(12, 14), Vector2(w - 24, h - 22)), UITheme.COL_DOOR.darkened(0.18))
	draw_circle(Vector2(rect.position.x + w - 14.0, bottom_center.y - 38.0), 4.0, Color(0.15, 0.12, 0.10))
	if fake:
		var c := Color(0.05, 0.05, 0.06, 0.9)
		draw_line(Vector2(rect.position.x + 4, bottom_center.y - 8), Vector2(rect.position.x + 11, bottom_center.y - 22), c, 2.0)
		draw_line(Vector2(rect.position.x + 11, bottom_center.y - 22), Vector2(rect.position.x + 8, bottom_center.y - 34), c, 2.0)


func _build() -> void:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 16)
	center.add_child(v)

	var title_settings := LabelSettings.new()
	title_settings.font_size = 96
	title_settings.font_color = Color(0.949, 0.949, 0.949)
	title_settings.outline_size = 10
	title_settings.outline_color = Color(0.55, 0.12, 0.18)
	var title := Label.new()
	title.text = "TRUST ISSUES"
	title.label_settings = title_settings
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)

	var tagline_settings := LabelSettings.new()
	tagline_settings.font_size = 30
	tagline_settings.font_color = UITheme.COL_DOOR
	var tag := Label.new()
	tag.text = "a platformer you can't trust"
	tag.label_settings = tagline_settings
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tag)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(1, 18)
	v.add_child(spacer)

	var play_b := UITheme.make_button("PLAY", 30, Vector2(360, 64))
	play_b.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		GameState.mode = GameState.MODE_SINGLE
		var m := _main()
		if m != null:
			m.call("show_doors"))
	v.add_child(play_b)

	if SaveManager.completed_count() > 0:
		var nxt := SaveManager.next_unfinished_stage()
		var cont_b := UITheme.make_button("CONTINUE  DOOR %d-%d" % [nxt.x, nxt.y], 24, Vector2(360, 56))
		cont_b.pressed.connect(func() -> void:
			AudioManager.play_sfx("click")
			GameState.start_single(nxt.x, nxt.y)
			var m := _main()
			if m != null:
				m.call("show_game"))
		v.add_child(cont_b)

	var race_b := UITheme.make_button("2 PLAYER RACE", 28, Vector2(360, 60))
	race_b.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		GameState.mode = GameState.MODE_RACE
		GameState.reset_race_match()
		var m := _main()
		if m != null:
			m.call("show_doors"))
	v.add_child(race_b)

	var settings_b := UITheme.make_button("SETTINGS", 26, Vector2(360, 58))
	settings_b.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		if _settings.has_method("refresh"):
			_settings.call("refresh")
		_settings.visible = true)
	v.add_child(settings_b)

	if SaveManager.all_keys_found() or SaveManager.secret_revealed:
		var secret_b := UITheme.make_button("SECRET STAGE", 24, Vector2(360, 54))
		secret_b.add_theme_color_override("font_color", UITheme.COL_KEY)
		secret_b.pressed.connect(func() -> void:
			AudioManager.play_sfx("key")
			GameState.start_single(GameState.SECRET_DOOR, 1)
			var m := _main()
			if m != null:
				m.call("show_game"))
		v.add_child(secret_b)

	if SaveManager.key_count() > 0:
		var keys_label := UITheme.make_label("PURPLE KEYS: %d / 10" % SaveManager.key_count(), 20, UITheme.COL_KEY)
		v.add_child(keys_label)

	var disclaimer := UITheme.make_label("not a troll game.  (it is.)", 17, UITheme.COL_DIM)
	disclaimer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	disclaimer.offset_top = -34
	disclaimer.offset_bottom = -6
	add_child(disclaimer)

	var version := UITheme.make_label("v1.0.0", 15, Color(0.35, 0.35, 0.40), HORIZONTAL_ALIGNMENT_RIGHT)
	version.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	version.position = Vector2(-90, -30)
	version.size = Vector2(80, 24)
	add_child(version)

	_settings = SettingsMenuScript.new()
	_settings.visible = false
	add_child(_settings)
	if _settings.has_signal("closed"):
		_settings.connect("closed", func() -> void: _settings.visible = false)
	if _settings.has_signal("secret_requested"):
		_settings.connect("secret_requested", func() -> void:
			GameState.start_single(GameState.SECRET_DOOR, 1)
			var m := _main()
			if m != null:
				m.call("show_game"))
