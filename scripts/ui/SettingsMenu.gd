extends Control
## Settings overlay: music/SFX volume, screen-shake toggle, save reset,
## and the hidden option: tap the version number 5 times to reveal
## the secret stage directly (for players who found all 10 keys but
## cannot reach the secret door). Instantiated by TitleScreen and HUD.

signal closed
signal secret_requested

var alpha_dim: float = 0.78

var _music_slider: HSlider
var _sfx_slider: HSlider
var _shake_check: CheckBox
var _music_value: Label
var _sfx_value: Label
var _secret_button: Button
var _version_note: Label
var _reset_button: Button
var _reset_armed: bool = false
var _reset_timer: float = 0.0
var _version_taps: int = 0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, alpha_dim)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.panel_box())
	panel.custom_minimum_size = Vector2(540, 0)
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	v.add_child(UITheme.make_label("SETTINGS", 34))

	var music_row := _make_slider_row(v, "MUSIC", func(f: float) -> void:
		SaveManager.set_music_volume(f)
		_music_value.text = "%d%%" % int(f * 100.0))
	_music_slider = music_row[0] as HSlider
	_music_value = music_row[1] as Label

	var sfx_row := _make_slider_row(v, "SFX", func(f: float) -> void:
		SaveManager.set_sfx_volume(f)
		_sfx_value.text = "%d%%" % int(f * 100.0))
	_sfx_slider = sfx_row[0] as HSlider
	_sfx_value = sfx_row[1] as Label

	var shake_row := HBoxContainer.new()
	v.add_child(shake_row)
	var shake_label := UITheme.make_label("SCREEN SHAKE", 22, UITheme.COL_TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	shake_label.custom_minimum_size = Vector2(180, 0)
	shake_row.add_child(shake_label)
	_shake_check = CheckBox.new()
	_shake_check.focus_mode = Control.FOCUS_NONE
	_shake_check.toggled.connect(func(on: bool) -> void: SaveManager.set_shake_enabled(on))
	shake_row.add_child(_shake_check)

	_reset_button = UITheme.make_button("RESET SAVE DATA", 22, Vector2(540, 50))
	_reset_button.pressed.connect(_on_reset_pressed)
	v.add_child(_reset_button)

	_secret_button = UITheme.make_button("PLAY SECRET STAGE", 24, Vector2(540, 54))
	_secret_button.add_theme_color_override("font_color", UITheme.COL_KEY)
	_secret_button.visible = SaveManager.secret_revealed or SaveManager.all_keys_found()
	_secret_button.pressed.connect(func() -> void:
		AudioManager.play_sfx("key")
		secret_requested.emit()
		closed.emit())
	v.add_child(_secret_button)

	_version_note = UITheme.make_label("", 18, UITheme.COL_KEY)
	_version_note.visible = false
	v.add_child(_version_note)

	var version_btn := Button.new()
	version_btn.text = "Trust Issues  v1.0.0"
	version_btn.focus_mode = Control.FOCUS_NONE
	version_btn.add_theme_font_size_override("font_size", 16)
	version_btn.add_theme_color_override("font_color", UITheme.COL_DIM)
	version_btn.add_theme_color_override("font_hover_color", UITheme.COL_TEXT)
	var empty := StyleBoxEmpty.new()
	version_btn.add_theme_stylebox_override("normal", empty)
	version_btn.add_theme_stylebox_override("hover", empty)
	version_btn.add_theme_stylebox_override("pressed", empty)
	version_btn.pressed.connect(_on_version_tapped)
	v.add_child(version_btn)

	var close_b := UITheme.make_button("CLOSE", 24, Vector2(540, 52))
	close_b.pressed.connect(func() -> void:
		AudioManager.play_sfx("click")
		closed.emit())
	v.add_child(close_b)

	refresh()


## Returns [slider, value_label] so callers never index into the row by position.
func _make_slider_row(parent: VBoxContainer, label_text: String, on_changed: Callable) -> Array:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lab := UITheme.make_label(label_text, 22, UITheme.COL_TEXT, HORIZONTAL_ALIGNMENT_LEFT)
	lab.custom_minimum_size = Vector2(180, 0)
	row.add_child(lab)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.custom_minimum_size = Vector2(240, 36)
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(on_changed)
	row.add_child(slider)
	var val := UITheme.make_label("70%", 20, UITheme.COL_DIM, HORIZONTAL_ALIGNMENT_LEFT)
	row.add_child(val)
	return [slider, val]


func refresh() -> void:
	if _music_slider == null:
		return
	_music_slider.set_value_no_signal(SaveManager.music_volume)
	_sfx_slider.set_value_no_signal(SaveManager.sfx_volume)
	if _music_value != null:
		_music_value.text = "%d%%" % int(SaveManager.music_volume * 100.0)
	if _sfx_value != null:
		_sfx_value.text = "%d%%" % int(SaveManager.sfx_volume * 100.0)
	_shake_check.set_pressed_no_signal(SaveManager.shake_enabled)
	_secret_button.visible = SaveManager.secret_revealed or SaveManager.all_keys_found()
	_reset_armed = false
	if _reset_button != null:
		_reset_button.text = "RESET SAVE DATA"


func _process(delta: float) -> void:
	if _reset_armed:
		_reset_timer -= delta
		if _reset_timer <= 0.0:
			_reset_armed = false
			_reset_button.text = "RESET SAVE DATA"


func _on_reset_pressed() -> void:
	AudioManager.play_sfx("death")
	if not _reset_armed:
		_reset_armed = true
		_reset_timer = 3.0
		_reset_button.text = "ARE YOU SURE? TAP AGAIN TO ERASE EVERYTHING"
		return
	SaveManager.reset_all()
	refresh()
	_version_taps = 0
	_version_note.visible = false


func _on_version_tapped() -> void:
	AudioManager.play_sfx("click")
	_version_taps += 1
	if _version_taps < 5:
		return
	_version_taps = 0
	if SaveManager.all_keys_found():
		SaveManager.set_secret_revealed(true)
		_secret_button.visible = true
		_version_note.visible = true
		_version_note.text = "Secret stage revealed. You earned this."
		AudioManager.play_sfx("key")
	else:
		_version_note.visible = true
		_version_note.text = "Nope. Keys found: %d/10. The version number isn't magic (yet)." % SaveManager.key_count()
