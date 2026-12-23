extends Node2D
## Procedural pixel character, drawn with draw_rect in _draw().
## White 14x20 body, two black eyes that look toward movement.
## P2 wears a cyan cap/trim so the two racers are readable at a glance.
## Squash & stretch animates THIS node only (0.12s tweens), never the
## CharacterBody2D - scaling the body would rescale its collision shape.

var player_index: int = 0
var _look: float = 1.0
var _vx: float = 0.0
var _vy: float = 0.0
var _on_floor: bool = true
var _reversed: bool = false
var _gravity_dir: int = 1
var _run_phase: float = 0.0

var _tween: Tween


func set_motion(look: float, vx: float, vy: float, on_floor: bool, reversed: bool, gravity_dir: int) -> void:
	_look = look
	_vx = vx
	_vy = vy
	_on_floor = on_floor
	_reversed = reversed
	_gravity_dir = gravity_dir


func reset_visual() -> void:
	scale = Vector2.ONE
	rotation = 0.0
	if _tween and _tween.is_valid():
		_tween.kill()


func stretch_jump() -> void:
	_kill_tween()
	var sy := 1.22 if _gravity_dir > 0 else 0.82
	scale = Vector2(0.85, sy)
	_tween = create_tween()
	_tween.tween_property(self, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func squash_land(strength: float) -> void:
	_kill_tween()
	var sy := lerpf(1.0, 0.68, strength)
	var sx := lerpf(1.0, 1.28, strength)
	scale = Vector2(sx, sy)
	_tween = create_tween()
	_tween.tween_property(self, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _kill_tween() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()


func _process(delta: float) -> void:
	if _on_floor and absf(_vx) > 12.0:
		_run_phase += delta * absf(_vx) * 0.055
	else:
		_run_phase = 0.0
	queue_redraw()


func _draw() -> void:
	var flip := -1.0 if _gravity_dir < 0 else 1.0
	var body_cols := Color(0.949, 0.949, 0.949) if player_index == 0 else Color(0.62, 0.88, 1.0)
	if _reversed:
		body_cols = body_cols.lerp(Color(0.45, 0.75, 1.0), 0.55)
	# legs first (behind body), animated scissor while running
	var leg_phase := int(_run_phase) % 2
	var leg_l := 0
	var leg_r := 0
	if not _on_floor:
		leg_l = -1
		leg_r = 1
	elif absf(_vx) > 12.0:
		leg_l = 2 if leg_phase == 0 else -1
		leg_r = -1 if leg_phase == 0 else 2
	var leg_col := body_cols.darkened(0.35)
	# two-frame run cycle (feet offset), tucked up while airborne
	var foot_y := 8.0
	if not _on_floor:
		foot_y = 6.0
	draw_rect(Rect2(-5.0 + float(leg_l) * 0.5, foot_y, 4, 2), leg_col)
	draw_rect(Rect2(1.0 + float(leg_r) * 0.5, foot_y, 4, 2), leg_col.darkened(0.2))
	# body
	draw_rect(Rect2(-7, -10, 14, 19), body_cols)
	# subtle top shade + outline pixels
	draw_rect(Rect2(-7, -10, 14, 2), body_cols.lightened(0.12))
	draw_rect(Rect2(-7, 8, 14, 1), body_cols.darkened(0.25))
	# headband / cap: P2 cyan cap makes racers distinguishable
	if player_index == 1:
		draw_rect(Rect2(-7, -10, 14, 4), Color(0.20, 0.55, 0.85))
	else:
		draw_rect(Rect2(-7, -10, 14, 2), Color(0.75, 0.25, 0.30))
	# eyes: black 2x3, shifted toward look direction
	var ex := 2.0 * _look
	var ey := clampf(_vy * 0.004, -1.5, 1.5) * flip
	draw_rect(Rect2(-4 + ex, -4 + ey, 2, 3), Color(0.05, 0.05, 0.07))
	draw_rect(Rect2(2 + ex, -4 + ey, 2, 3), Color(0.05, 0.05, 0.07))
	# reversed-controls tell: arrows over the head pointing the WRONG way
	if _reversed:
		var bob := sin(Time.get_ticks_msec() * 0.012) * 1.0
		var ac := Color(0.45, 0.75, 1.0)
		var y := -16.0 + bob
		draw_line(Vector2(-7, y), Vector2(7, y), ac, 2.0)
		draw_colored_polygon(PackedVector2Array([Vector2(9, y), Vector2(5, y - 3), Vector2(5, y + 3)]), ac)
		draw_colored_polygon(PackedVector2Array([Vector2(-9, y), Vector2(-5, y - 3), Vector2(-5, y + 3)]), ac)
