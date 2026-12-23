extends TrapBase
## spring_pad - on_step - launches the player at -980px/s: way too
## high for comfort, usually toward a ceiling hazard or a far ledge.
## Origin: pad centre on the floor surface.

var _cooldown: float = 0.0
var _compress: float = 0.0


func _ready() -> void:
	action = "spring_pad"
	trigger = "on_step"
	if speed == 200.0:
		speed = 980.0


func _reset_state() -> void:
	_cooldown = 0.0
	_compress = 0.0
	queue_redraw()


func _trap_tick(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	_compress = maxf(0.0, _compress - delta * 3.2)
	var zone := Rect2(global_position + Vector2(-18, -26), Vector2(36, 26))
	for p in players():
		var n := p as Node2D
		if n == null or _is_player_dead(n) or _cooldown > 0.0:
			continue
		var cb := n as CharacterBody2D
		if cb == null:
			continue
		if player_rect(n).intersects(zone) and cb.velocity.y > -220.0:
			_cooldown = 0.6
			_compress = 1.0
			fired = true
			if n.has_method("launch_from_spring"):
				n.call("launch_from_spring", speed)
			AudioManager.play_sfx("spring")
			fx_requested.emit("dust", global_position + Vector2(0, -6))
			queue_redraw()
			break


func _draw() -> void:
	var squash := 1.0 - 0.55 * _compress
	var spring_h := 14.0 * squash
	# base plate
	draw_rect(Rect2(-17, -4, 34, 4), Color(0.35, 0.35, 0.40))
	# coil (zig-zag)
	var col := Color(0.75, 0.75, 0.80)
	var y0 := -4.0
	var x := -12.0
	var pts := PackedVector2Array()
	pts.append(Vector2(x, y0))
	for i in 3:
		pts.append(Vector2(x + 8.0, y0 - spring_h * (0.33 * float(i) + 0.16)))
		pts.append(Vector2(x + 16.0, y0 - spring_h * (0.33 * float(i) + 0.33)))
		x += 0.0
	for i in pts.size() - 1:
		draw_line(pts[i], pts[i + 1], col, 2.5)
	# top plate, hazard red with white chevron (the warning that it throws you)
	var top_y := y0 - spring_h - 5.0
	draw_rect(Rect2(-17, top_y, 34, 6), UITheme.COL_HAZARD)
	draw_colored_polygon(PackedVector2Array([
		Vector2(-6, top_y + 4.0), Vector2(0, top_y - 1.0), Vector2(6, top_y + 4.0)]), Color.WHITE)
