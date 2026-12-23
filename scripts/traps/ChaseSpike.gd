extends TrapBase
## chase_spike - on_proximity - looks like a static spiked ball.
## When a player comes within 170px it shudders for 0.5s (the tell),
## then accelerates toward them (capped below run speed: jump it, or
## simply outrun it). It dies rolling into a wall. One-shot per reset,
## but lethal even while still "sleeping" if you walk into it.
## Origin: ball centre. The trap node itself moves.

var _state: int = 0           ## 0 sleeping, 1 arming, 2 rolling, 3 done
var _timer: float = 0.0
var _vx: float = 0.0
var _angle: float = 0.0
var _hazard: Area2D


func _ready() -> void:
	action = "chase_spike"
	trigger = "on_proximity"
	if speed == 200.0:
		speed = 175.0           ## cap: always out-runnable
	var circ := CircleShape2D.new()
	circ.radius = 15.0
	_hazard = make_area(circ, Vector2.ZERO, "BallHazard")
	_hazard.body_entered.connect(_on_hazard_body)
	add_child(_hazard)


func _on_hazard_body(body: Node2D) -> void:
	if _state != 3:
		kill_player(body)


func _reset_state() -> void:
	_state = 0
	_timer = 0.0
	_vx = 0.0
	_angle = 0.0
	visible = true
	queue_redraw()


func _trap_tick(delta: float) -> void:
	if _state == 3:
		return
	var p := nearest_player(global_position)
	if _state == 0:
		if p != null and p.global_position.distance_to(global_position) < 170.0:
			_state = 1
			_timer = 0.5
	elif _state == 1:
		_timer -= delta
		queue_redraw()
		if _timer <= 0.0:
			_state = 2
			fired = true
			var dir_to := 1.0
			if p != null:
				dir_to = signf(p.global_position.x - global_position.x)
				if dir_to == 0.0:
					dir_to = -1.0
			direction = int(dir_to)
			_vx = 40.0 * float(direction)
			AudioManager.play_sfx("trap_fire")
	elif _state == 2:
		_vx = move_toward(_vx, float(direction) * speed, 280.0 * delta)
		global_position.x += _vx * delta
		_angle += _vx * delta / 15.0
		queue_redraw()
		if global_position.x < 52.0 or global_position.x > 1228.0:
			_state = 3
			visible = false
			fx_requested.emit("sparks", global_position)
			AudioManager.play_sfx("land")


func _draw() -> void:
	if _state == 3:
		return
	var jitter := Vector2.ZERO
	if _state == 1:
		jitter = Vector2(sin(_anim_time * 60.0) * 1.6, 0.0)
	var c := global_position * 0.0 + jitter   # local centre is (0,0)
	var r := 15.0
	# spikes around the rim
	for i in 8:
		var a := _angle + TAU * float(i) / 8.0
		var tip := c + Vector2(cos(a), sin(a)) * (r + 8.0)
		var base1 := c + Vector2(cos(a - 0.24), sin(a - 0.24)) * r
		var base2 := c + Vector2(cos(a + 0.24), sin(a + 0.24)) * r
		draw_colored_polygon(PackedVector2Array([base1, tip, base2]), UITheme.COL_HAZARD)
	draw_circle(c, r, Color(0.24, 0.24, 0.28))
	draw_circle(c, r - 3.0, Color(0.34, 0.34, 0.40))
	draw_circle(c + Vector2(-3, -3), 4.0, Color(0.55, 0.55, 0.62))
	if _state == 1:
		# sweat drops: it is awake and ANGRY
		draw_circle(c + Vector2(-10, -16), 2.2, Color(0.6, 0.85, 1.0, 0.9))
		draw_circle(c + Vector2(9, -18), 1.8, Color(0.6, 0.85, 1.0, 0.9))
	elif _state == 0:
		# sleeping Zzz - fair warning it is not scenery
		draw_circle(c + Vector2(14, -18), 1.6, Color(0.8, 0.8, 0.85, 0.7))
		draw_circle(c + Vector2(19, -24), 2.2, Color(0.8, 0.8, 0.85, 0.7))
