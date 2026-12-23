extends TrapBase
## fake_door - on_enter - looks exactly like the real door (bar the
## 1px crack low on the frame). Walking into it is instant death.
## Jumpable: the kill zone is only the lower 44px of the door.
## Origin: bottom-centre of the door (on the floor surface line).

var _zone: Area2D


func _ready() -> void:
	action = "fake_door"
	trigger = "on_enter"
	_zone = make_area(rect_shape(Vector2(28, 44)), Vector2(0, -22), "FakeDoorZone")
	_zone.body_entered.connect(_on_body)
	add_child(_zone)


func _on_body(body: Node2D) -> void:
	kill_player(body)


func _draw() -> void:
	draw_door_at(Vector2.ZERO, true, 0.0, false)
