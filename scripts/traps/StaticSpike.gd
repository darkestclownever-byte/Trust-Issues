extends TrapBase
## The honest spike: always out, always lethal. Bright red, tall,
## sharp - deliberately distinct from FakeSpike's dull short stubs.
## Origin: bottom-centre of the spike cell (on the floor surface).

var _zone: Area2D


func _ready() -> void:
	action = "static_spike"
	trigger = "on_enter"
	one_shot = false
	# Forgiving hitbox (20x14 inside the 32x22 visual): with jump -430 /
	# gravity 1400 the feet are above 14px for ~104px of travel, which
	# makes a 3-tile strip clearable with a well-timed jump. A 26x22
	# hitbox would make 3-wide strips mathematically impossible.
	_zone = make_area(rect_shape(Vector2(20, 14)), Vector2(0, -7), "SpikeZone")
	_zone.body_entered.connect(_on_body)
	add_child(_zone)


func _on_body(body: Node2D) -> void:
	kill_player(body)


func _draw() -> void:
	draw_spike_row(Vector2(0, 0), 1, 22.0, UITheme.COL_HAZARD)
	draw_rect(Rect2(-16, -2, 32, 2), Color(0.20, 0.20, 0.23))
