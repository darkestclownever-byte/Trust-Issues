extends TrapBase
## gravity_flip - on_proximity (entering the column) - gravity inverts
## for `duration` (1.2s). Jump timing must be relearned mid-flight.
## Built for: spike strip on the floor + flat ceiling to walk on.
## Origin: centre of the trigger column at floor level.

var _timer: float = 0.0
var _affected: Node2D = null


func _ready() -> void:
	action = "gravity_flip"
	trigger = "on_proximity"
	if duration == 1.0:
		duration = 1.2


func _reset_state() -> void:
	_timer = 0.0
	if is_instance_valid(_affected) and _affected.has_method("set_gravity_flip"):
		_affected.call("set_gravity_flip", false)
	_affected = null
	queue_redraw()


func _trap_tick(delta: float) -> void:
	if is_instance_valid(_affected):
		_timer -= delta
		queue_redraw()
		if _timer <= 0.0:
			_affected.call("set_gravity_flip", false)
			_affected = null
			queue_redraw()
		return
	if fired:
		return
	var zone := Rect2(global_position + Vector2(-16, -700), Vector2(32, 712))
	for p in players():
		var n := p as Node2D
		if n == null or _is_player_dead(n):
			continue
		if player_rect(n).intersects(zone):
			fired = true
			_affected = n
			_timer = duration
			if n.has_method("set_gravity_flip"):
				n.call("set_gravity_flip", true)
			AudioManager.play_sfx("flip")
			message_requested.emit("GRAVITY FLIPPED!", Color(0.75, 0.6, 1.0))
			fx_requested.emit("puff", n.global_position)
			queue_redraw()
			break


func _draw() -> void:
	var up_col := Color(0.75, 0.6, 1.0, 0.9 if is_instance_valid(_affected) else 0.45)
	# up/down rune pair beside the trigger tile on the floor
	var base := Vector2(0, 0)
	draw_line(base + Vector2(-10, -6), base + Vector2(-10, -26), up_col, 3.0)
	draw_colored_polygon(PackedVector2Array([
		base + Vector2(-15, -24), base + Vector2(-5, -24), base + Vector2(-10, -34)]), up_col)
	draw_line(base + Vector2(10, -26), base + Vector2(10, -6), up_col.darkened(0.3), 3.0)
	draw_colored_polygon(PackedVector2Array([
		base + Vector2(5, -8), base + Vector2(15, -8), base + Vector2(10, 2)]), up_col.darkened(0.3))
	if is_instance_valid(_affected):
		# shimmering column of flipped space
		var a := 0.06 + 0.03 * sin(_anim_time * 9.0)
		draw_rect(Rect2(-16, -700, 32, 700), Color(0.75, 0.6, 1.0, a))
