extends TrapBase
## drop_ceiling - on_proximity (crossing trigger_x) - the hanging slab
## falls. While falling it crushes. Where it lands it becomes a bridge
## across the pit, so baiting it is also the solution.
## Origin: slab centre (initial). extra_params: slab_size, trigger_x,
## land_center_y.

var _slab_size: Vector2 = Vector2(192, 32)
var _trigger_x: float = -1.0
var _land_center_y: float = 656.0
var _body: AnimatableBody2D
var _hazard: Area2D
var _state: int = 0            ## 0 hanging, 1 falling, 2 landed
var _vy: float = 0.0


func _ready() -> void:
	action = "drop_ceiling"
	trigger = "on_proximity"
	if extra_params.has("slab_size"):
		_slab_size = extra_params["slab_size"] as Vector2
	if extra_params.has("trigger_x"):
		_trigger_x = float(extra_params["trigger_x"])
	if extra_params.has("land_center_y"):
		_land_center_y = float(extra_params["land_center_y"])
	_body = make_solid(_slab_size, Vector2.ZERO, true) as AnimatableBody2D
	_hazard = make_area(rect_shape(_slab_size), Vector2.ZERO, "CrushZone")
	_hazard.body_entered.connect(_on_hazard_body)
	_body.add_child(_hazard)
	var hs := _hazard.get_child(0) as CollisionShape2D
	hs.set_deferred("disabled", true)
	if _trigger_x < 0.0:
		_trigger_x = global_position.x - _slab_size.x * 0.5 - 64.0


func _on_hazard_body(body: Node2D) -> void:
	if _state == 1:
		kill_player(body)


func _reset_state() -> void:
	_state = 0
	_vy = 0.0
	if _body:
		_body.position = Vector2.ZERO
	var hs := _hazard.get_child(0) as CollisionShape2D
	if hs:
		hs.set_deferred("disabled", true)
	queue_redraw()


func _trap_tick(delta: float) -> void:
	if _state == 0:
		for p in players():
			var n := p as Node2D
			if n != null and not _is_player_dead(n) and n.global_position.x >= _trigger_x:
				_state = 1
				_vy = 0.0
				fired = true
				AudioManager.play_sfx("trap_fire")
				var hs := _hazard.get_child(0) as CollisionShape2D
				hs.set_deferred("disabled", false)
				break
	elif _state == 1:
		_vy = minf(_vy + 1400.0 * delta, 900.0)
		_body.position.y += _vy * delta
		queue_redraw()
		if global_position.y + _body.position.y >= _land_center_y:
			_body.position.y = _land_center_y - global_position.y
			_state = 2
			var hs := _hazard.get_child(0) as CollisionShape2D
			hs.set_deferred("disabled", true)
			AudioManager.play_sfx("land")
			fx_requested.emit("shake_small", global_position + _body.position)
			fx_requested.emit("dust", global_position + _body.position + Vector2(0, 14))
			queue_redraw()


func _draw() -> void:
	var off := _body.position if _body else Vector2.ZERO
	var w := _slab_size.x
	var h := _slab_size.y
	# chains up to the ceiling
	var top_y := -global_position.y
	var chain_col := Color(0.45, 0.45, 0.50, 0.8)
	for i in range(1, 4):
		var cx := -w * 0.5 + w * float(i) / 4.0
		draw_line(Vector2(cx, top_y), Vector2(cx, off.y - h * 0.5), chain_col, 2.0)
	# slab
	var rect := Rect2(-w * 0.5 + off.x, off.y - h * 0.5, w, h)
	draw_rect(rect, Color(0.30, 0.28, 0.32))
	draw_rect(Rect2(rect.position, Vector2(w, 4.0)), Color(0.48, 0.44, 0.50))
	draw_rect(Rect2(rect.position + Vector2(0, h - 4.0), Vector2(w, 4.0)), Color(0.18, 0.17, 0.20))
	# hazard stripes on the underside = the tell
	for i in int(w / 24.0):
		var x := rect.position.x + 6.0 + float(i) * 24.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(x, rect.position.y + h - 4.0),
			Vector2(x + 10.0, rect.position.y + h - 12.0),
			Vector2(x + 16.0, rect.position.y + h - 12.0),
			Vector2(x + 6.0, rect.position.y + h - 4.0),
		]), UITheme.COL_HAZARD.darkened(0.25))
	# crack lines
	var c := Color(0.08, 0.08, 0.10, 0.8)
	draw_line(rect.position + Vector2(w * 0.3, 4), rect.position + Vector2(w * 0.42, h * 0.6), c, 1.5)
	draw_line(rect.position + Vector2(w * 0.7, h - 4), rect.position + Vector2(w * 0.6, h * 0.45), c, 1.5)
