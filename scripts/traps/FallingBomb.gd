extends TrapBase
## falling_bomb - on_proximity (crossing trigger_x) - a bomb drops from
## the spawner but always drifts sideways, never straight down.
## It explodes on floor contact: lethal radius 62px. A shadow on the
## floor tracks it, so waiting for the boom is always the safe line.
## Origin: spawner cell (just under the ceiling). extra_params: trigger_x.

var _trigger_x: float = -1.0
var _state: int = 0            ## 0 waiting, 1 falling, 2 exploded
var _bomb: Vector2 = Vector2.ZERO   ## local offset of the bomb
var _vel: Vector2 = Vector2.ZERO
var _floor_y_global: float = 672.0


func _ready() -> void:
	action = "falling_bomb"
	trigger = "on_proximity"
	if extra_params.has("trigger_x"):
		_trigger_x = float(extra_params["trigger_x"])
	if extra_params.has("floor_y"):
		_floor_y_global = float(extra_params["floor_y"])
	if _trigger_x < 0.0:
		_trigger_x = global_position.x - 96.0
	_bomb = Vector2(0, 18)


func _reset_state() -> void:
	_state = 0
	_bomb = Vector2(0, 18)
	_vel = Vector2.ZERO
	queue_redraw()


func _trap_tick(delta: float) -> void:
	if _state == 0:
		for p in players():
			var n := p as Node2D
			if n != null and not _is_player_dead(n) and n.global_position.x >= _trigger_x:
				_state = 1
				fired = true
				_vel = Vector2(float(direction) * 125.0, 0.0)
				queue_redraw()
				break
	elif _state == 1:
		_vel.y = minf(_vel.y + 950.0 * delta, 640.0)
		_bomb += _vel * delta
		queue_redraw()
		if global_position.y + _bomb.y >= _floor_y_global - 8.0:
			_explode()
	elif _state == 2:
		queue_redraw()


func _explode() -> void:
	_state = 2
	var centre := global_position + _bomb
	AudioManager.play_sfx("explosion")
	fx_requested.emit("explosion", centre)
	fx_requested.emit("shake_small", centre)
	for p in players():
		var n := p as Node2D
		if n != null and not _is_player_dead(n) and n.global_position.distance_to(centre) < 62.0:
			kill_player(n)


func _draw() -> void:
	# spawner housing on the ceiling
	draw_rect(Rect2(-16, -16, 32, 18), Color(0.22, 0.22, 0.26))
	draw_rect(Rect2(-16, 0, 32, 3), UITheme.COL_HAZARD.darkened(0.2))
	# warning chevrons at the trigger line on the floor
	var tx := _trigger_x - global_position.x
	var fy := _floor_y_global - global_position.y
	var blink := 0.5 + 0.5 * sin(_anim_time * 6.0)
	if _state == 0:
		draw_rect(Rect2(tx - 2.0, fy - 34.0, 4.0, 34.0), Color(1.0, 0.82, 0.35, 0.25 + 0.35 * blink))
	if _state == 1:
		# shadow tracks the bomb on the floor
		var sh_alpha := clampf(1.0 - (_floor_y_global - (global_position.y + _bomb.y)) / 620.0, 0.15, 0.65)
		draw_ellipse_shadow(Vector2(_bomb.x, fy), 14.0, Color(0, 0, 0, sh_alpha))
		# landing marker where it will roughly come down
		var t_land := clampf((_floor_y_global - (global_position.y + _bomb.y)) / maxf(1.0, _vel.y), 0.0, 1.5)
		var lx := _bomb.x + _vel.x * t_land
		draw_rect(Rect2(lx - 16.0, fy - 3.0, 32.0, 3.0), Color(0.902, 0.224, 0.275, 0.35 + 0.4 * blink))
		# bomb body
		var bp := _bomb
		draw_circle(bp, 12.0, Color(0.08, 0.08, 0.10))
		draw_circle(bp + Vector2(-4, -4), 4.0, Color(0.35, 0.35, 0.40))
		draw_rect(Rect2(bp.x - 3.0, bp.y - 17.0, 6.0, 6.0), Color(0.30, 0.28, 0.22))
		var spark := Vector2(bp.x + 2.0 + sin(_anim_time * 31.0) * 3.0, bp.y - 20.0)
		draw_line(Vector2(bp.x, bp.y - 15.0), spark, Color(1.0, 0.75, 0.3), 2.0)
		draw_circle(spark, 2.6, Color(1.0, 0.6, 0.2))


func draw_ellipse_shadow(center: Vector2, radius: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 16:
		var a := TAU * float(i) / 16.0
		pts.append(center + Vector2(cos(a) * radius, sin(a) * radius * 0.32))
	draw_colored_polygon(pts, col)
