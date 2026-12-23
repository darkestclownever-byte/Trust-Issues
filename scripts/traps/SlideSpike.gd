extends TrapBase
## slide_spike - on_proximity - a spike shoots out of the wall mount
## when a player gets within `distance` px, stays out for `duration`,
## retracts, then has a cooldown before it can fire again.
## Origin: mount centre. `direction` -1 = shoots left, +1 = right.

var ext_len: float = 78.0    ## how far the blade shoots (extra_params "ext_len")

var _state: int = 0          ## 0 idle, 1 extended, 2 retracting, 3 cooldown
var _len: float = 6.0
var _timer: float = 0.0
var _hazard: Area2D
var _hazard_shape: CollisionShape2D


func _ready() -> void:
	action = "slide_spike"
	trigger = "on_proximity"
	if duration == 0.0 or duration == 1.0:
		duration = 0.85
	if distance == 64.0:
		distance = 70.0
	if extra_params.has("ext_len"):
		ext_len = float(extra_params["ext_len"])
	_hazard = make_area(rect_shape(Vector2(8, 18)), Vector2(direction * 4.0, 6.0), "Hazard")
	_hazard.body_entered.connect(_on_hazard_body)
	add_child(_hazard)
	_hazard_shape = _hazard.get_child(0) as CollisionShape2D
	_hazard_shape.set_deferred("disabled", true)


func _reset_state() -> void:
	_state = 0
	_len = 6.0
	_timer = 0.0
	if _hazard_shape:
		_hazard_shape.set_deferred("disabled", true)
	queue_redraw()


func _on_hazard_body(body: Node2D) -> void:
	if _state == 1 or _state == 2:
		kill_player(body)


func _trap_tick(delta: float) -> void:
	match _state:
		0:
			var p := nearest_player(global_position)
			if p != null and p.global_position.distance_to(global_position) <= distance:
				_state = 1
				_timer = duration
				fired = true
				AudioManager.play_sfx("trap_fire")
				fx_requested.emit("dust", global_position + Vector2(direction * 10.0, 6.0))
		1:
			_timer -= delta
			if _timer <= 0.0:
				_state = 2
		2:
			if _len <= 8.0:
				_state = 3
				_timer = 1.4            ## cooldown: the window to dash past
		3:
			_timer -= delta
			if _timer <= 0.0:
				_state = 0
	# animate the blade
	var target: float = ext_len if _state == 1 else 6.0
	var rate := 620.0 * delta
	if _len < target:
		_len = minf(target, _len + rate)
	elif _len > target:
		_len = maxf(target, _len - rate)
	# hazard follows the blade tip
	if _hazard_shape:
		var rs := _hazard_shape.shape as RectangleShape2D
		rs.size = Vector2(maxf(6.0, _len), 18.0)
		_hazard_shape.position = Vector2(direction * _len * 0.5, 6.0)
		_hazard_shape.set_deferred("disabled", _len < 24.0)
	queue_redraw()


func _draw() -> void:
	# wall mount plate + barrel
	draw_rect(Rect2(-9, -12, 18, 36), Color(0.20, 0.20, 0.23))
	draw_rect(Rect2(-9, -12, 18, 4), Color(0.45, 0.45, 0.52))
	draw_circle(Vector2(0, -6), 2.0, Color(0.05, 0.05, 0.06))
	draw_circle(Vector2(0, 6), 2.0, Color(0.05, 0.05, 0.06))
	draw_circle(Vector2(0, 18), 2.0, Color(0.05, 0.05, 0.06))
	# blade: shaft + triangular spikes pointing `direction`
	var tip_x := direction * _len
	var base_y := 6.0
	draw_rect(Rect2(minf(0.0, tip_x), base_y - 5.0, absf(tip_x), 10.0), Color(0.62, 0.62, 0.68))
	var n := int(_len / 16.0)
	for i in n:
		var fx := direction * (10.0 + float(i) * 16.0)
		var top := Vector2(fx, base_y - 12.0)
		var pts := PackedVector2Array([
			Vector2(fx - direction * 7.0, base_y - 4.0),
			top,
			Vector2(fx - direction * 7.0, base_y + 4.0),
		])
		draw_colored_polygon(pts, UITheme.COL_HAZARD)
	# idle "armed" glint so players learn the range
	if _state == 0 and fmod(_anim_time, 1.2) < 0.15:
		draw_circle(Vector2(direction * 12.0, -12.0), 2.4, Color(1, 1, 1, 0.8))
