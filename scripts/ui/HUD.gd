extends CanvasLayer
## In-game HUD: stage/deaths/timer/coins/keys, race pips, banners,
## hint line, SKIP button (after 5 deaths in one attempt), pause
## menu, end-of-stage/match panel, red death flash, vignette.
## process_mode ALWAYS so pause menus work while the tree is paused.

signal pause_requested
signal resume_requested
signal restart_requested
signal quit_requested
signal skip_requested
signal end_primary_requested
signal end_secondary_requested
signal secret_requested

const SettingsMenuScript := preload("res://scripts/ui/SettingsMenu.gd")
const VignetteScript := preload("res://scripts/ui/Vignette.gd")

var _stage_label: Label
var _title_label: Label
var _deaths_label: Label
var _timer_label: Label
var _coins_label: Label
var _keys_label: Label
var _race_label: Label
var _message_label: Label
var _hint_label: Label
var _skip_button: Button
var _flash: ColorRect
var _pause_panel: PanelContainer
var _end_panel: PanelContainer
var _end_title: Label
var _end_stats: Label
var _end_primary: Button
var _end_secondary: Button
var _settings: Control
var _message_tween: Tween
var _hint_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	_build()


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_flash = ColorRect.new()
	_flash.color = Color(0.90, 0.22, 0.27, 0.0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_flash)

	var vignette: Control = VignetteScript.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(vignette)

	_stage_label = UITheme.make_label("DOOR 1-1", 30, UITheme.COL_TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	_stage_label.position = Vector2(18, 8)
	root.add_child(_stage_label)

	_title_label = UITheme.make_label("", 17, UITheme.COL_DIM, HORIZONTAL_ALIGNMENT_LEFT)
	_title_label.position = Vector2(18, 46)
	root.add_child(_title_label)

	var right := VBoxContainer.new()
	right.position = Vector2(1010, 6)
	right.custom_minimum_size = Vector2(230, 90)
	right.alignment = BoxContainer.ALIGNMENT_BEGIN
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(right)

	_timer_label = UITheme.make_label("0:00.0", 26, UITheme.COL_TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	right.add_child(_timer_label)
	_deaths_label = UITheme.make_label("DEATHS 0", 20, UITheme.COL_DOOR, HORIZONTAL_ALIGNMENT_RIGHT)
	right.add_child(_deaths_label)
	_coins_label = UITheme.make_label("COINS 0", 20, Color(1.0, 0.82, 0.35), HORIZONTAL_ALIGNMENT_RIGHT)
	right.add_child(_coins_label)
	_keys_label = UITheme.make_label("KEYS 0/10", 20, UITheme.COL_KEY, HORIZONTAL_ALIGNMENT_RIGHT)
	right.add_child(_keys_label)

	_race_label = UITheme.make_label("", 24, UITheme.COL_TEXT)
	_race_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_race_label.position = Vector2(-260, 6)
	_race_label.size = Vector2(520, 32)
	_race_label.visible = false
	root.add_child(_race_label)

	var pause_btn := UITheme.make_button("II", 22, Vector2(52, 52))
	pause_btn.anchor_left = 1.0
	pause_btn.anchor_right = 1.0
	pause_btn.offset_left = -64
	pause_btn.offset_right = -12
	pause_btn.offset_top = 100
	pause_btn.offset_bottom = 152
	pause_btn.tooltip_text = "Pause (Esc)"
	pause_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		pause_requested.emit())
	root.add_child(pause_btn)

	_message_label = UITheme.make_label("", 44, Color.WHITE)
	_message_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_message_label.position = Vector2(-400, 86)
	_message_label.size = Vector2(800, 56)
	_message_label.modulate.a = 0.0
	root.add_child(_message_label)

	_hint_label = UITheme.make_label("", 21, Color(1.0, 0.9, 0.6))
	_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_label.position = Vector2(-420, -150)
	_hint_label.size = Vector2(840, 30)
	_hint_label.modulate.a = 0.0
	root.add_child(_hint_label)

	_skip_button = UITheme.make_button("SKIP STAGE", 24, Vector2(240, 58))
	_skip_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_skip_button.position = Vector2(-120, -196)
	_skip_button.size = Vector2(240, 58)
	_skip_button.visible = false
	_skip_button.pressed.connect(func() -> void:
		AudioManager.play_sfx("skip")
		skip_requested.emit())
	root.add_child(_skip_button)

	_build_pause_panel(root)
	_build_end_panel(root)

	_settings = SettingsMenuScript.new()
	_settings.visible = false
	_settings.set("alpha_dim", 0.55)
	add_child(_settings)
	if _settings.has_signal("closed"):
		_settings.connect("closed", func() -> void: _settings.visible = false)
	if _settings.has_signal("secret_requested"):
		_settings.connect("secret_requested", func() -> void:
			secret_requested.emit())


func _build_pause_panel(root: Control) -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.add_theme_stylebox_override("panel", UITheme.panel_box())
	_pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	_pause_panel.position = Vector2(-170, -180)
	_pause_panel.size = Vector2(340, 360)
	_pause_panel.visible = false
	root.add_child(_pause_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	_pause_panel.add_child(v)
	var title := UITheme.make_label("PAUSED", 34)
	v.add_child(title)
	var resume_b := UITheme.make_button("RESUME", 26)
	resume_b.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		resume_requested.emit())
	v.add_child(resume_b)
	var restart_b := UITheme.make_button("RESTART STAGE", 26)
	restart_b.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		restart_requested.emit())
	v.add_child(restart_b)
	var settings_b := UITheme.make_button("SETTINGS", 26)
	settings_b.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		open_settings())
	v.add_child(settings_b)
	var quit_b := UITheme.make_button("QUIT TO DOORS", 26)
	quit_b.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		quit_requested.emit())
	v.add_child(quit_b)


func _build_end_panel(root: Control) -> void:
	_end_panel = PanelContainer.new()
	_end_panel.add_theme_stylebox_override("panel", UITheme.panel_box())
	_end_panel.set_anchors_preset(Control.PRESET_CENTER)
	_end_panel.position = Vector2(-270, -190)
	_end_panel.size = Vector2(540, 380)
	_end_panel.visible = false
	root.add_child(_end_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	_end_panel.add_child(v)
	_end_title = UITheme.make_label("STAGE CLEAR!", 38)
	v.add_child(_end_title)
	_end_stats = UITheme.make_label("", 22, UITheme.COL_DIM)
	_end_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_end_stats)
	_end_primary = UITheme.make_button("NEXT >", 27)
	_end_primary.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		end_primary_requested.emit())
	v.add_child(_end_primary)
	_end_secondary = UITheme.make_button("DOOR SELECT", 27)
	_end_secondary.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		end_secondary_requested.emit())
	v.add_child(_end_secondary)


# ------------------------------------------------------------------- public
func open_settings() -> void:
	if _settings.has_method("refresh"):
		_settings.call("refresh")
	_settings.visible = true


func set_stage(level: LevelData) -> void:
	_stage_label.text = level.stage_label()
	_title_label.text = "%s   |   deaths this stage: %d" % [level.title, SaveManager.get_deaths(level.door_number, level.stage_number)]
	_times_reset()
	set_keys(SaveManager.key_count())
	show_hint(level.hint)


func _times_reset() -> void:
	_timer_label.text = "0:00.0"
	_coins_label.text = "COINS 0"
	set_attempt_deaths(0)


func set_deaths_total(n: int) -> void:
	_deaths_label.text = "DEATHS %d" % n


func set_attempt_deaths(n: int) -> void:
	_skip_button.visible = n >= 5
	if _skip_button.visible:
		_skip_button.text = "SKIP STAGE (%d deaths)" % n


func set_timer(sec: float) -> void:
	_timer_label.text = SaveManager.format_time(sec)


func set_coins(n: int) -> void:
	_coins_label.text = "COINS %d" % n


func set_keys(n: int) -> void:
	_keys_label.text = "KEYS %d/10" % n


func set_race_wins(p1: int, p2: int) -> void:
	_race_label.visible = true
	_race_label.text = "P1 %s    vs    %s P2" % [_pips(p1), _pips(p2)]


func hide_race_wins() -> void:
	_race_label.visible = false


func _pips(wins: int) -> String:
	var s := ""
	for i in 5:
		s += "[X]" if i < wins else "[ ]"
	return s


func show_message(text: String, color: Color = Color.WHITE, hold_sec: float = 1.6) -> void:
	_message_label.text = text
	_message_label.add_theme_color_override("font_color", color)
	if _message_tween and _message_tween.is_valid():
		_message_tween.kill()
	_message_label.modulate.a = 1.0
	_message_tween = create_tween()
	_message_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_message_tween.tween_interval(hold_sec)
	_message_tween.tween_property(_message_label, "modulate:a", 0.0, 0.4)


func show_hint(text: String) -> void:
	if text.is_empty():
		return
	_hint_label.text = text
	if _hint_tween and _hint_tween.is_valid():
		_hint_tween.kill()
	_hint_label.modulate.a = 1.0
	_hint_tween = create_tween()
	_hint_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_hint_tween.tween_interval(4.0)
	_hint_tween.tween_property(_hint_label, "modulate:a", 0.0, 0.8)


func flash_red(strength: float = 0.35) -> void:
	_flash.color.a = strength
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_flash, "color:a", 0.0, 0.25)


func show_pause(on: bool) -> void:
	_pause_panel.visible = on
	if not on:
		_settings.visible = false


func show_end(title: String, stats: String, primary_text: String, secondary_text: String = "DOOR SELECT") -> void:
	_end_title.text = title
	_end_stats.text = stats
	_end_primary.text = primary_text
	_end_secondary.text = secondary_text
	_end_panel.visible = true


func hide_end() -> void:
	_end_panel.visible = false


func is_end_visible() -> bool:
	return _end_panel.visible


func is_pause_visible() -> bool:
	return _pause_panel.visible
