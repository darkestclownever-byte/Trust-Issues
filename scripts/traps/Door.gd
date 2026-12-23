extends TrapBase
## The real door. Touching the zone wins the stage. After the first
## touch it plays a quick open animation while the game banks the clear.
## The secret stage's door is the double-purple door (purple=true).
## Origin: bottom-centre of the door, on the floor surface line.

signal door_entered(player: Node2D)

var purple: bool = false
var _open_t: float = 0.0
var _opened: bool = false
var _zone: Area2D


func _ready() -> void:
	action = "door"
	trigger = "on_enter"
	_zone = make_area(rect_shape(Vector2(34, 130)), Vector2(0, -65), "DoorZone")
	_zone.body_entered.connect(_on_body)
	add_child(_zone)


func _reset_state() -> void:
	_open_t = 0.0
	_opened = false
	_zone.monitoring = true
	queue_redraw()


func open_door() -> void:
	_opened = true


func _on_body(body: Node2D) -> void:
	if _opened:
		return
	_opened = true
	door_entered.emit(body)


func _trap_process(_delta: float) -> void:
	if _opened and _open_t < 1.0:
		_open_t = minf(1.0, _open_t + _delta * 3.2)
		queue_redraw()


func _draw() -> void:
	draw_door_at(Vector2.ZERO, false, _open_t, purple)
	if purple:
		# second gold handle for the double door
		draw_circle(Vector2(-12, -30), 3.5, Color(0.15, 0.12, 0.10))
	# gentle glow pulse so the goal reads at a glance
	var a := 0.10 + 0.05 * sin(_anim_time * 2.4)
	draw_rect(Rect2(-30, -72, 60, 72), Color(1.0, 0.82, 0.35, a), false, 2.0)
