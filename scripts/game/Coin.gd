extends TrapBase
## A harmless coin: +1 to the room counter, sparkle, gone.
## (ExplodeCoin is the same idea gone wrong.)

signal coin_collected(player: Node2D, coin_pos: Vector2)

var _taken: bool = false
var _zone: Area2D


func _ready() -> void:
	action = "coin"
	trigger = "on_enter"
	one_shot = true
	var circ := CircleShape2D.new()
	circ.radius = 15.0
	_zone = make_area(circ, Vector2.ZERO, "CoinZone")
	_zone.body_entered.connect(_on_body)
	add_child(_zone)


func _reset_state() -> void:
	_taken = false
	visible = true
	_zone.monitoring = true


func _on_body(body: Node2D) -> void:
	if _taken:
		return
	_taken = true
	visible = false
	_zone.monitoring = false
	coin_collected.emit(body, global_position)


func _trap_process(_delta: float) -> void:
	if not _taken:
		queue_redraw()


func _draw() -> void:
	if _taken:
		return
	draw_coin_at(Vector2.ZERO, 11.0, _anim_time * 3.0, false)
	if fmod(_anim_time, 0.9) < 0.12:
		draw_circle(Vector2(-9, -10), 1.8, Color(1, 1, 1, 0.9))
