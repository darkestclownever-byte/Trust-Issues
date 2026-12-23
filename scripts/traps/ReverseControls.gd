extends TrapBase
## reverse_controls - on_enter - left/right swap for `duration` (1.5s),
## then swap back. One-shot per room reset.
## Origin: top-left of the trigger zone. Size comes from extra_params.

var _zone_size: Vector2 = Vector2(128, 192)
var _timer: float = 0.0
var _active: bool = false
var _affected: Array = []


func _ready() -> void:
	action = "reverse_controls"
	trigger = "on_enter"
	if duration == 1.0:
		duration = 1.5
	if extra_params.has("zone_size"):
		_zone_size = extra_params["zone_size"] as Vector2


func _reset_state() -> void:
	_active = false
	_timer = 0.0
	_affected.clear()


func _zone_rect_global() -> Rect2:
	return Rect2(global_position, _zone_size)


func _trap_tick(delta: float) -> void:
	if _active:
		_timer -= delta
		queue_redraw()
		if _timer <= 0.0:
			for p in _affected:
				if is_instance_valid(p):
					p.set("controls_reversed", false)
			_affected.clear()
			_active = false
			queue_redraw()
		return
	if fired or one_shot and fired:
		return
	for p in players():
		var n := p as Node2D
		if n == null or _is_player_dead(n):
			continue
		if player_rect(n).intersects(_zone_rect_global()):
			fired = true
			_active = true
			_timer = duration
			_affected = [n]
			n.set("controls_reversed", true)
			AudioManager.play_sfx("reverse")
			message_requested.emit("CONTROLS REVERSED!", Color(0.45, 0.75, 1.0))
			queue_redraw()
			break


func _draw() -> void:
	var z := _zone_size
	if _active:
		draw_rect(Rect2(Vector2.ZERO, z), Color(0.30, 0.55, 1.0, 0.10))
	elif not fired:
		draw_rect(Rect2(Vector2.ZERO, z), Color(0.30, 0.55, 1.0, 0.04))
	# signpost at the zone edge: two arrows, swapped colours = the tell
	var bx := 2.0
	var by := z.y - 4.0
	draw_rect(Rect2(bx, by - 26.0, 4.0, 26.0), Color(0.35, 0.35, 0.40))
	draw_rect(Rect2(bx - 13.0, by - 42.0, 30.0, 18.0), Color(0.16, 0.16, 0.20))
	var swap_col := Color(0.45, 0.75, 1.0) if _active else UITheme.COL_DIM
	draw_line(Vector2(bx - 8, by - 31), Vector2(bx + 9, by - 31), swap_col, 2.5)
	draw_colored_polygon(PackedVector2Array([Vector2(bx - 11, by - 31), Vector2(bx - 6, by - 35), Vector2(bx - 6, by - 27)]), swap_col)
	draw_colored_polygon(PackedVector2Array([Vector2(bx + 12, by - 31), Vector2(bx + 7, by - 35), Vector2(bx + 7, by - 27)]), swap_col)
