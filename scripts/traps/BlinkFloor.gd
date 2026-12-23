extends TrapBase
## blink_floor - on_timer - floor alternates solid/visible (0.75s)
## and gone (0.5s). The rhythm is fixed and resets with the room:
## memorise where you are in the cycle, then commit and run+jump.
## Origin: top-left of the segment (floor row). extra_params: tile_count.

var on_time: float = 0.75
var off_time: float = 0.5

var _tiles: int = 4
var _phase_t: float = 0.0
var _is_on: bool = true
var _body: StaticBody2D
var _shape: CollisionShape2D


func _ready() -> void:
	action = "blink_floor"
	trigger = "on_timer"
	if extra_params.has("tile_count"):
		_tiles = int(extra_params["tile_count"])
	if extra_params.has("on_time"):
		on_time = float(extra_params["on_time"])
	if extra_params.has("off_time"):
		off_time = float(extra_params["off_time"])
	_body = make_solid(Vector2(32.0 * float(_tiles), 32), Vector2(16.0 * float(_tiles), 16)) as StaticBody2D
	_shape = solid_shape(_body)


func _reset_state() -> void:
	_phase_t = 0.0
	_is_on = true
	if _shape:
		_shape.set_deferred("disabled", false)
	queue_redraw()


func _trap_tick(delta: float) -> void:
	_phase_t += delta
	if _is_on and _phase_t >= on_time:
		_is_on = false
		_phase_t = 0.0
		if _shape:
			_shape.set_deferred("disabled", true)
		queue_redraw()
	elif not _is_on and _phase_t >= off_time:
		_is_on = true
		_phase_t = 0.0
		if _shape:
			_shape.set_deferred("disabled", false)
		queue_redraw()


func _draw() -> void:
	for i in _tiles:
		var rect := Rect2(32.0 * float(i), 0, 32, 32)
		if _is_on:
			draw_tile_rect(rect, UITheme.COL_TILE)
			# countdown edge glow: the tile dims as its phase expires (the tell)
			var remain := clampf(1.0 - _phase_t / on_time, 0.0, 1.0)
			if remain < 0.35:
				draw_rect(Rect2(rect.position + Vector2(1, 1), Vector2(30, 2)), Color(1.0, 0.82, 0.35, 0.7 * (1.0 - remain)))
		else:
			# ghost outline so the rhythm stays readable while "off"
			draw_rect(rect, Color(0.55, 0.55, 0.62, 0.10), false, 1.5)
			draw_circle(rect.position + Vector2(16, 16), 1.8, Color(0.75, 0.75, 0.82, 0.25))
