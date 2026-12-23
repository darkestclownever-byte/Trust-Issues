extends TrapBase
## teleport_wall - on_proximity - a 56px-high solid wall appears
## instantly (no animation) ~4 tiles ahead of the player, stays for
## `duration`, then vanishes. Jump it (56px < 66px jump apex) or
## wait it out. Origin: trigger column at floor level.

var _state: int = 0            ## 0 waiting, 1 up, 2 gone
var _timer: float = 0.0
var _body: StaticBody2D
var _wall_size: Vector2 = Vector2(64, 56)
var _floor_y_global: float = 672.0


func _ready() -> void:
	action = "teleport_wall"
	trigger = "on_proximity"
	if duration == 1.0:
		duration = 2.2
	var ahead_x := clampf(global_position.x + 128.0, 80.0, 1160.0)
	var local := Vector2(ahead_x - global_position.x, _floor_y_global - 28.0 - global_position.y)
	_body = make_solid(_wall_size, local) as StaticBody2D
	set_solid_enabled(_body, false)
	_body.visible = false


func _reset_state() -> void:
	_state = 0
	_timer = 0.0
	if _body:
		set_solid_enabled(_body, false)
		_body.visible = false
	queue_redraw()


func _trap_tick(delta: float) -> void:
	if _state == 0:
		for p in players():
			var n := p as Node2D
			if n != null and not _is_player_dead(n) and n.global_position.x >= global_position.x - 6.0:
				_state = 1
				_timer = duration
				fired = true
				set_solid_enabled(_body, true)
				_body.visible = true
				AudioManager.play_sfx("teleport")
				var wp: Vector2 = _body.global_position
				fx_requested.emit("dust", wp + Vector2(0, 26))
				queue_redraw()
				break
	elif _state == 1:
		_timer -= delta
		if _timer <= 0.0:
			_state = 2
			set_solid_enabled(_body, false)
			_body.visible = false
			fx_requested.emit("puff", _body.global_position)
			queue_redraw()


func _draw() -> void:
	if _state != 1 or _body == null:
		return
	var c: Vector2 = _body.position
	var rect := Rect2(c - _wall_size * 0.5, _wall_size)
	# bricks in a slightly wrong shade of grey-purple: it does not belong here
	draw_rect(rect, Color(0.30, 0.27, 0.36))
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 3.0)), Color(0.42, 0.39, 0.50))
	for row in 3:
		var y := rect.position.y + 6.0 + float(row) * 18.0
		draw_line(Vector2(rect.position.x + 2, y), Vector2(rect.position.x + rect.size.x - 2, y), Color(0.16, 0.15, 0.20), 2.0)
	draw_line(Vector2(rect.position.x + 32, rect.position.y + 4), Vector2(rect.position.x + 32, rect.position.y + 22), Color(0.16, 0.15, 0.20), 2.0)
	draw_line(Vector2(rect.position.x + 16, rect.position.y + 22), Vector2(rect.position.x + 16, rect.position.y + 40), Color(0.16, 0.15, 0.20), 2.0)
	draw_line(Vector2(rect.position.x + 48, rect.position.y + 22), Vector2(rect.position.x + 48, rect.position.y + 40), Color(0.16, 0.15, 0.20), 2.0)
