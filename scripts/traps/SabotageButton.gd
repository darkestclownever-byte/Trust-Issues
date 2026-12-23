extends TrapBase
## Race-mode sabotage button. Stand on it for 0.25s and a bomb drops
## on your opponent (dodgeable: it tracks position only at drop time).
## Inactive in single-player. Origin: button centre on the floor.
## extra_params: floor_y.

var active_in_race: bool = false
var _floor_y: float = 672.0
var _cooldown: float = 0.0
var _hold_t: float = 0.0
var _holder: Node2D = null
var _bombs: Array = []          ## each: {pos_global: Vector2, vel: Vector2, target: Node2D}


func _ready() -> void:
	action = "sabotage"
	trigger = "on_step"
	one_shot = false
	if extra_params.has("floor_y"):
		_floor_y = float(extra_params["floor_y"])


func _reset_state() -> void:
	_cooldown = 0.0
	_hold_t = 0.0
	_holder = null
	_bombs.clear()
	queue_redraw()


func _opponent_of(p: Node2D) -> Node2D:
	for q in players():
		var n := q as Node2D
		if n != null and n != p:
			return n
	return null


func _trap_tick(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	# --- button hold test
	var standing_on: Node2D = null
	if active_in_race and _cooldown <= 0.0:
		var zone := Rect2(global_position + Vector2(-20, -18), Vector2(40, 18))
		for p in players():
			var n := p as Node2D
			if n != null and not _is_player_dead(n) and player_rect(n).intersects(zone):
				standing_on = n
				break
	if standing_on != null:
		if _holder == standing_on:
			_hold_t += delta
		else:
			_holder = standing_on
			_hold_t = 0.0
		if _hold_t >= 0.25:
			_fire(standing_on)
	else:
		_holder = null
		_hold_t = 0.0
	# --- bombs
	var i := _bombs.size() - 1
	while i >= 0:
		var b: Dictionary = _bombs[i]
		var vel: Vector2 = b["vel"]
		vel.y = minf(vel.y + 950.0 * delta, 620.0)
		var pos: Vector2 = b["pos"]
		pos += vel * delta
		b["vel"] = vel
		b["pos"] = pos
		_bombs[i] = b
		if pos.y >= _floor_y - 8.0:
			_explode(b, pos)
			_bombs.remove_at(i)
		i -= 1
	queue_redraw()


func _fire(presser: Node2D) -> void:
	var opp := _opponent_of(presser)
	_cooldown = 3.0
	_hold_t = 0.0
	_holder = null
	fired = true
	AudioManager.play_sfx("trap_fire")
	if opp == null:
		return
	var dir_to := 0.0
	var cb := opp as CharacterBody2D
	if cb != null:
		dir_to = signf(cb.velocity.x) * 40.0
	_bombs.append({
		"pos": Vector2(opp.global_position.x, 44.0),
		"vel": Vector2(dir_to, 0.0),
		"target": opp,
	})
	message_requested.emit("SABOTAGE!", UITheme.COL_HAZARD)
	fx_requested.emit("dust", global_position + Vector2(0, -10))


func _explode(b: Dictionary, pos: Vector2) -> void:
	AudioManager.play_sfx("explosion")
	fx_requested.emit("explosion", pos)
	fx_requested.emit("shake_small", pos)
	var target: Node2D = b.get("target")
	if is_instance_valid(target) and not _is_player_dead(target):
		if target.global_position.distance_to(pos) < 58.0:
			kill_player(target)


func _draw() -> void:
	var ready := active_in_race and _cooldown <= 0.0
	# base + big red button
	draw_rect(Rect2(-22, -4, 44, 4), Color(0.32, 0.32, 0.37))
	var press := 0.0
	if _holder != null and is_instance_valid(_holder):
		press = clampf(_hold_t / 0.25, 0.0, 1.0)
	var col := UITheme.COL_HAZARD if ready else Color(0.40, 0.36, 0.38)
	if ready and fmod(_anim_time, 1.0) < 0.5:
		col = col.lightened(0.25)
	draw_rect(Rect2(-18, -12.0 + press * 4.0, 36, 9.0 - press * 4.0), col)
	draw_line(Vector2(-18, -12.0 + press * 4.0), Vector2(18, -12.0 + press * 4.0), Color(1, 1, 1, 0.35), 2.0)
	# label plate: "B!" so race players learn what it does (icon only)
	draw_rect(Rect2(-13, -30, 26, 14), Color(0.13, 0.13, 0.16))
	draw_rect(Rect2(-13, -30, 26, 14), col.darkened(0.2), false, 1.5)
	draw_line(Vector2(0, -16), Vector2(0, -12.0 + press * 4.0), Color(0.5, 0.5, 0.55), 2.0)
	for dx in [-5.0, 0.0, 5.0]:
		draw_rect(Rect2(dx - 1.5, -26, 3, 8), col)
	# falling sabotage bombs (screen->local)
	for b in _bombs:
		var pos: Vector2 = b["pos"]
		var lp := pos - global_position
		draw_circle(lp, 11.0, Color(0.08, 0.08, 0.10))
		draw_circle(lp + Vector2(-4, -4), 3.5, Color(0.38, 0.38, 0.43))
		draw_line(lp + Vector2(0, -11), lp + Vector2(3, -18), Color(1.0, 0.75, 0.3), 2.0)
		var sh_y := _floor_y - global_position.y
		var pts := PackedVector2Array()
		for k in 12:
			var a := TAU * float(k) / 12.0
			pts.append(Vector2(lp.x + cos(a) * 13.0, sh_y + sin(a) * 4.0))
		draw_colored_polygon(pts, Color(0, 0, 0, 0.35))
