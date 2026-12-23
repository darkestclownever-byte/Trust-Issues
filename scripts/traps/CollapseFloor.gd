extends TrapBase
## collapse_floor - on_step - tile vanishes `delay` (0.15s) after being
## stepped on, sheds debris, and only returns when the room resets.
## Origin: tile centre. Solid is a 32x32 tile.

var _state: int = 0            ## 0 idle, 1 shaking, 2 gone
var _timer: float = 0.0
var _body: StaticBody2D


func _ready() -> void:
	action = "collapse_floor"
	trigger = "on_step"
	if delay == 0.0:
		delay = 0.15
	_body = make_solid(Vector2(32, 32), Vector2.ZERO) as StaticBody2D


func _reset_state() -> void:
	_state = 0
	_timer = 0.0
	visible = true
	if _body:
		set_solid_enabled(_body, true)


func _trap_tick(delta: float) -> void:
	if _state == 0:
		var tile_rect := Rect2(global_position + Vector2(-16, -34), Vector2(32, 34))
		for p in players():
			var n := p as Node2D
			if n == null or _is_player_dead(n):
				continue
			if player_feet_on_floor(n) and player_rect(n).intersects(tile_rect):
				_state = 1
				_timer = delay
				fx_requested.emit("debris", global_position + Vector2(0, 12))
				break
	elif _state == 1:
		_timer -= delta
		queue_redraw()
		if _timer <= 0.0:
			_state = 2
			visible = false
			set_solid_enabled(_body, false)
			fx_requested.emit("debris", global_position + Vector2(0, 16))


func _draw() -> void:
	if _state == 2:
		return
	var off := Vector2.ZERO
	if _state == 1:
		off = Vector2(sin(_anim_time * 55.0) * 1.4, cos(_anim_time * 47.0) * 1.2)
	var rect := Rect2(Vector2(-16, -16) + off, Vector2(32, 32))
	var col := UITheme.COL_TILE.darkened(0.08)
	draw_tile_rect(rect, col)
	draw_rect(Rect2(rect.position + Vector2(2, 2), Vector2(28, 3)), Color(1, 1, 1, 0.10))
	# rivets + a hairline crack that grows while shaking (the visual tell)
	draw_circle(rect.position + Vector2(5, 5), 1.6, Color(0, 0, 0, 0.5))
	draw_circle(rect.position + Vector2(27, 5), 1.6, Color(0, 0, 0, 0.5))
	draw_circle(rect.position + Vector2(5, 27), 1.6, Color(0, 0, 0, 0.5))
	draw_circle(rect.position + Vector2(27, 27), 1.6, Color(0, 0, 0, 0.5))
	if _state == 1:
		var c := Color(0.05, 0.05, 0.06, 0.9)
		draw_line(Vector2(-8, -10) + off, Vector2(-1, -2) + off, c, 1.5)
		draw_line(Vector2(-1, -2) + off, Vector2(5, 6) + off, c, 1.5)
