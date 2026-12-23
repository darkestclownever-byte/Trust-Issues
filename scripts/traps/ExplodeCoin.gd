extends TrapBase
## explode_coin - on_enter - a collectible coin that detonates on
## pickup. Tells: lit fuse with sparks, orange tint, slight pulse.
## Jump over it. Origin: coin centre.

var _dead_coin: bool = false
var _zone: Area2D


func _ready() -> void:
	action = "explode_coin"
	trigger = "on_enter"
	var circ := CircleShape2D.new()
	circ.radius = 16.0
	_zone = make_area(circ, Vector2.ZERO, "CoinZone")
	_zone.body_entered.connect(_on_body)
	add_child(_zone)


func _reset_state() -> void:
	_dead_coin = false
	visible = true
	_zone.monitoring = true
	queue_redraw()


func _on_body(body: Node2D) -> void:
	if _dead_coin:
		return
	_dead_coin = true
	visible = false
	_zone.monitoring = false
	AudioManager.play_sfx("explosion")
	fx_requested.emit("explosion", global_position)
	fx_requested.emit("shake_small", global_position)
	kill_player(body)


func _trap_process(_delta: float) -> void:
	if not _dead_coin:
		queue_redraw()


func _draw() -> void:
	if _dead_coin:
		return
	var pulse := 1.0 + 0.10 * sin(_anim_time * 9.0)
	draw_coin_at(Vector2.ZERO, 12.0 * pulse, _anim_time * 2.0, true)
	# fuse sparks
	var sp := Vector2(9.0, -17.0) + Vector2(sin(_anim_time * 23.0) * 2.5, cos(_anim_time * 19.0) * 2.0)
	draw_circle(sp, 2.2, Color(1.0, 0.7, 0.25))
	draw_circle(sp, 1.1, Color(1.0, 0.95, 0.7))
