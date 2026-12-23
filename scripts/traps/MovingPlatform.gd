extends TrapBase
## move_platform - on_timer - an AnimatableBody2D platform ping-pongs
## horizontally (`distance` = amplitude px, `speed` = cruise px/s).
## AnimatableBody carries the CharacterBody standing on it.
## Origin: platform centre. extra_params: platform_size.

var _size: Vector2 = Vector2(96, 14)
var _body: AnimatableBody2D


func _ready() -> void:
	action = "move_platform"
	trigger = "on_timer"
	one_shot = false
	if extra_params.has("platform_size"):
		_size = extra_params["platform_size"] as Vector2
	if speed == 200.0:
		speed = 70.0
	if distance == 64.0:
		distance = 64.0
	_body = make_solid(_size, Vector2.ZERO, true) as AnimatableBody2D


func _reset_state() -> void:
	if _body:
		_body.position = Vector2.ZERO
	queue_redraw()


func _trap_tick(_delta: float) -> void:
	if _body == null:
		return
	var period := (4.0 * distance) / maxf(1.0, speed)
	var off := sin(TAU * _time / period) * distance
	_body.position = Vector2(off, 0)
	queue_redraw()


func _draw() -> void:
	var off: Vector2 = _body.position if _body else Vector2.ZERO
	# dotted travel track
	var step := 12.0
	var x := -distance
	while x <= distance:
		draw_circle(Vector2(x, 0), 1.6, Color(0.55, 0.55, 0.62, 0.5))
		x += step
	var rect := Rect2(off - _size * 0.5, _size)
	draw_rect(rect, Color(0.30, 0.50, 0.55))
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 4.0)), Color(0.45, 0.68, 0.72))
	draw_rect(Rect2(rect.position + Vector2(0, rect.size.y - 3.0), Vector2(rect.size.x, 3.0)), Color(0.18, 0.30, 0.33))
	# bolts
	draw_circle(rect.position + Vector2(6, rect.size.y * 0.5), 2.0, Color(0.10, 0.16, 0.18))
	draw_circle(rect.position + Vector2(rect.size.x - 6.0, rect.size.y * 0.5), 2.0, Color(0.10, 0.16, 0.18))
