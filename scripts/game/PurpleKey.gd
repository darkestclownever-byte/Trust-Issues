extends TrapBase
## One of the 10 hidden purple keys. Keys sit in places a normal
## player never looks (behind spawn, ceiling corners, before fake
## doors...). They shimmer only faintly until a player is near.
## If the key was already banked in a previous run it shows as a
## ghost and cannot be collected twice.

signal key_collected(key_id: int, player: Node2D, key_pos: Vector2)

var key_id: int = 0
var already_owned: bool = false

var _taken: bool = false
var _zone: Area2D


func _ready() -> void:
	action = "purple_key"
	trigger = "on_proximity"
	one_shot = true
	var circ := CircleShape2D.new()
	circ.radius = 18.0
	_zone = make_area(circ, Vector2.ZERO, "KeyZone")
	_zone.body_entered.connect(_on_body)
	add_child(_zone)
	if already_owned:
		_zone.monitoring = false


func _reset_state() -> void:
	_taken = false
	visible = true
	_zone.monitoring = not already_owned


func _on_body(body: Node2D) -> void:
	if _taken or already_owned:
		return
	_taken = true
	visible = false
	_zone.monitoring = false
	key_collected.emit(key_id, body, global_position)


func _trap_process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _taken:
		return
	var bob := sin(_anim_time * 2.2) * 2.0
	var pos := Vector2(0, bob)
	if already_owned:
		draw_key_at(pos, 0.14)
		return
	var p := nearest_player(global_position)
	var alpha := 0.18
	if p != null:
		var d := p.global_position.distance_to(global_position)
		alpha = clampf(1.15 - d / 150.0, 0.18, 1.0)
	draw_key_at(pos, alpha)
	if alpha > 0.5 and fmod(_anim_time, 0.7) < 0.15:
		draw_circle(pos + Vector2(12, -10), 2.0, Color(0.85, 0.7, 1.0, 0.9))
