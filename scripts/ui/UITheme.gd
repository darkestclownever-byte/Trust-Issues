class_name UITheme
extends RefCounted
## Shared colours/styles. Palette (per spec):
## bg #0d0d0f, tiles #3a3a42, player #f2f2f2, hazards #e63946,
## door #ffd166, purple key #9d4edd.

const COL_BG := Color(0.051, 0.051, 0.059)
const COL_TILE := Color(0.227, 0.227, 0.259)
const COL_PLAYER := Color(0.949, 0.949, 0.949)
const COL_HAZARD := Color(0.902, 0.224, 0.275)
const COL_DOOR := Color(1.0, 0.820, 0.400)
const COL_KEY := Color(0.616, 0.306, 0.867)
const COL_TEXT := Color(0.949, 0.949, 0.949)
const COL_DIM := Color(0.55, 0.55, 0.60)
const COL_PANEL := Color(0.09, 0.09, 0.11, 0.92)
const COL_BUTTON := Color(0.14, 0.14, 0.17, 0.95)
const COL_BUTTON_HOVER := Color(0.22, 0.22, 0.27, 0.98)
const COL_BUTTON_PRESS := Color(0.55, 0.16, 0.20, 0.98)
const COL_BORDER := Color(0.42, 0.42, 0.48)


static func panel_box() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = COL_PANEL
	s.border_color = COL_BORDER
	s.set_border_width_all(2)
	s.set_corner_radius_all(10)
	s.set_content_margin_all(18.0)
	return s


static func box(bg: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = COL_BORDER
	s.set_border_width_all(2)
	s.set_corner_radius_all(8)
	s.set_content_margin_all(10.0)
	return s


static func make_button(text: String, font_size: int = 26, min_size: Vector2 = Vector2(240, 58)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", COL_TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", box(COL_BUTTON))
	b.add_theme_stylebox_override("hover", box(COL_BUTTON_HOVER))
	b.add_theme_stylebox_override("pressed", box(COL_BUTTON_PRESS))
	b.add_theme_stylebox_override("focus", box(COL_BUTTON_HOVER))
	b.add_theme_stylebox_override("disabled", box(Color(0.08, 0.08, 0.10, 0.9)))
	b.add_theme_color_override("font_disabled_color", COL_DIM)
	return b


static func make_label(text: String, font_size: int = 24, color: Color = COL_TEXT,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func center_in(parent: Control, control: Control) -> void:
	control.set_anchors_preset(Control.PRESET_CENTER)
	parent.add_child(control)
