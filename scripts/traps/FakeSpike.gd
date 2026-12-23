extends TrapBase
## fake_spike - no trigger, no hazard. Pure psychological warfare:
## a visible spike that does nothing. Tells: slightly duller colour,
## shorter and rounder tips than the real thing (StaticSpike).
## Origin: bottom-centre of the spike cell (on the floor surface).

var tile_count: int = 1


func _ready() -> void:
	action = "fake_spike"
	trigger = "on_enter"        ## it pretends, but never fires
	one_shot = true


func _draw() -> void:
	var dull := Color(0.52, 0.30, 0.34)
	draw_spike_row(Vector2(0, 0), tile_count, 13.0, dull)
	# a tiny grey base plate the real spikes don't have
	draw_rect(Rect2(-16.0 * float(tile_count), -3.0, 32.0 * float(tile_count), 3.0), Color(0.30, 0.30, 0.34))
