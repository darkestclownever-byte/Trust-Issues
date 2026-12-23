class_name TrapBase
extends Node2D
## Base class for every trap. Every trap in the game is data-driven:
##   trigger : on_enter | on_step | on_land | on_jump | on_timer |
##             on_proximity | on_death | on_exit
##   action  : collapse_floor | slide_spike | fake_door | ... (see subclasses)
##   params  : delay, speed, distance, duration, direction, one_shot
## Traps live on their own layer (the room's "Dynamics" node) completely
## separate from tile collision, and talk to the room only via signals.
## Room.gd instantiates a subclass, calls setup(), sets position, adds it.

signal player_killed(player: Node2D)
signal fx_requested(kind: String, world_pos: Vector2)
signal message_requested(text: String, color: Color)

@export var trigger: String = "on_enter"
@export var action: String = "trap"
@export var delay: float = 0.0
@export var speed: float = 200.0
@export var distance: float = 64.0
@export var duration: float = 1.0
@export var direction: int = 1
@export var one_shot: bool = true

var fired: bool = false
var extra_params: Dictionary = {}

var _time: float = 0.0        ## physics-time accumulator (reset by reset_trap)
var _anim_time: float = 0.0   ## wall/animation accumulator
var _bound_players: Array = []


func setup(p_trigger: String, p_action: String, params: Dictionary = {}) -> void:
	trigger = p_trigger
	action = p_action
	delay = float(params.get("delay", delay))
	speed = float(params.get("speed", speed))
	distance = float(params.get("distance", distance))
	duration = float(params.get("duration", duration))
	direction = int(params.get("direction", direction))
	one_shot = bool(params.get("one_shot", one_shot))
	extra_params = params.duplicate()


func bind_players(players: Array) -> void:
	_bound_players = players.duplicate()


func reset_trap() -> void:
	fired = false
	_time = 0.0
	for p in _bound_players:
		if is_instance_valid(p) and p.has_method("clear_trap_effects"):
			p.clear_trap_effects()
	_reset_state()
	queue_redraw()


func _reset_state() -> void:
	pass


func _physics_process(delta: float) -> void:
	_time += delta
	_trap_tick(delta)


func _process(delta: float) -> void:
	_anim_time += delta
	_trap_process(delta)


func _trap_tick(_delta: float) -> void:
	pass


func _trap_process(_delta: float) -> void:
	pass


# -------------------------------------------------------------- player util
func players() -> Array:
	var out: Array = []
	for p in _bound_players:
		if is_instance_valid(p):
			out.append(p)
	if out.is_empty() and is_inside_tree():
		out = get_tree().get_nodes_in_group("players")
	return out


func nearest_player(from_pos: Vector2) -> Node2D:
	var best: Node2D = null
	var best_d := INF
	for p in players():
		var n := p as Node2D
		if n == null or _is_player_dead(n):
			continue
		var d := n.global_position.distance_to(from_pos)
		if d < best_d:
			best_d = d
			best = n
	return best


func _is_player_dead(p: Node2D) -> bool:
	return bool(p.get("dead"))


func player_rect(p: Node2D) -> Rect2:
	var half := Vector2(7.0, 10.0)
	if p.has_method("get_body_size"):
		var s: Vector2 = p.call("get_body_size")
		half = s * 0.5
	return Rect2(p.global_position - half, half * 2.0)


func player_feet_on_floor(p: Node2D) -> bool:
	var cb := p as CharacterBody2D
	return cb != null and cb.is_on_floor()


func kill_player(p: Node2D) -> void:
	if p != null and not _is_player_dead(p):
		player_killed.emit(p)


# --------------------------------------------------------- collision makers
func make_area(shape: Shape2D, shape_pos: Vector2, area_name: String = "Area") -> Area2D:
	var area := Area2D.new()
	area.name = area_name
	area.collision_layer = 0
	area.collision_mask = 2            ## layer 2 = players
	area.monitoring = true
	area.monitorable = false
	var cs := CollisionShape2D.new()
	cs.shape = shape
	cs.position = shape_pos
	area.add_child(cs)
	return area


func rect_shape(size: Vector2) -> RectangleShape2D:
	var s := RectangleShape2D.new()
	s.size = size
	return s


func make_solid(size: Vector2, pos: Vector2, animatable: bool = false) -> CollisionObject2D:
	var body: CollisionObject2D
	if animatable:
		var ab := AnimatableBody2D.new()
		ab.sync_to_physics = true
		body = ab
	else:
		body = StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	var cs := CollisionShape2D.new()
	cs.shape = rect_shape(size)
	body.add_child(cs)
	add_child(body)
	return body


func solid_shape(body: CollisionObject2D) -> CollisionShape2D:
	if body.get_child_count() > 0:
		return body.get_child(0) as CollisionShape2D
	return null


func set_solid_enabled(body: CollisionObject2D, enabled: bool) -> void:
	var cs := solid_shape(body)
	if cs:
		cs.set_deferred("disabled", not enabled)


# ------------------------------------------------------------- draw helpers
func draw_spike_row(base_center: Vector2, count: int, h: float, col: Color, tile_w: float = 32.0) -> void:
	var per := tile_w / 2.0
	var x0 := base_center.x - tile_w * float(count) * 0.5
	for i in count * 2:
		var x := x0 + per * float(i)
		var pts := PackedVector2Array([
			Vector2(x, base_center.y),
			Vector2(x + per * 0.5, base_center.y - h),
			Vector2(x + per, base_center.y),
		])
		draw_colored_polygon(pts, col)


func draw_door_at(bottom_center: Vector2, fake: bool, open_amount: float = 0.0, purple: bool = false) -> void:
	var w := 46.0
	var h := 66.0
	var shrink := w * clampf(open_amount, 0.0, 1.0) * 0.8
	var rect := Rect2(bottom_center.x - w * 0.5, bottom_center.y - h, w, h)
	var frame_col := UITheme.COL_KEY if purple else Color(0.16, 0.13, 0.08)
	draw_rect(rect, frame_col)
	var inner := Rect2(rect.position + Vector2(5, 5), Vector2(w - 10 - shrink, h - 8))
	var panel_col := Color(0.72, 0.45, 0.95) if purple else UITheme.COL_DOOR
	draw_rect(inner, panel_col)
	draw_rect(Rect2(inner.position + Vector2(5, 8), Vector2(inner.size.x - 10, inner.size.y - 16)), panel_col.darkened(0.18))
	if purple:
		draw_rect(Rect2(bottom_center.x - 2.0, rect.position.y + 4.0, 4.0, h - 8.0), frame_col)
	var knob_pos := Vector2(inner.position.x + inner.size.x - 7.0, bottom_center.y - 30.0)
	draw_circle(knob_pos, 3.5, Color(0.15, 0.12, 0.10))
	if fake:
		# One-pixel crack low on the frame: the only tell. It never moves.
		var c := Color(0.05, 0.05, 0.06, 0.85)
		draw_line(Vector2(rect.position.x + 3, bottom_center.y - 6), Vector2(rect.position.x + 8, bottom_center.y - 16), c, 1.5)
		draw_line(Vector2(rect.position.x + 8, bottom_center.y - 16), Vector2(rect.position.x + 6, bottom_center.y - 24), c, 1.5)


func draw_coin_at(pos: Vector2, radius: float, spin: float, explode_variant: bool) -> void:
	var squish := absf(cos(spin)) * 0.7 + 0.3
	var col := Color(1.0, 0.55, 0.25) if explode_variant else Color(1.0, 0.82, 0.35)
	draw_circle(pos, radius, col.darkened(0.25))
	draw_circle(pos, radius * 0.78 * squish + radius * 0.22 * (1.0 - squish), col)
	draw_circle(pos, radius * 0.45, col.lightened(0.25))
	if explode_variant:
		draw_line(pos + Vector2(radius * 0.3, -radius * 0.8), pos + Vector2(radius * 0.7, -radius * 1.5), Color(0.2, 0.15, 0.1), 2.0)


func draw_key_at(pos: Vector2, alpha: float = 1.0) -> void:
	var col := Color(UITheme.COL_KEY.r, UITheme.COL_KEY.g, UITheme.COL_KEY.b, alpha)
	var glow := Color(col.r, col.g, col.b, alpha * 0.25)
	draw_circle(pos, 17.0, glow)
	draw_circle(pos + Vector2(-6, 0), 6.5, col)
	draw_circle(pos + Vector2(-6, 0), 3.0, Color(0.05, 0.05, 0.08, alpha))
	draw_rect(Rect2(pos.x - 3.0, pos.y - 2.5, 15.0, 5.0), col)
	draw_rect(Rect2(pos.x + 8.0, pos.y + 2.5, 4.0, 6.0), col)
	draw_rect(Rect2(pos.x + 3.0, pos.y + 2.5, 4.0, 5.0), col)


func draw_tile_rect(rect: Rect2, col: Color) -> void:
	draw_rect(rect, col)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x, 3.0)), col.lightened(0.25))
	draw_rect(Rect2(rect.position + Vector2(0, rect.size.y - 3.0), Vector2(rect.size.x, 3.0)), UITheme.COL_TILE.darkened(0.35))
