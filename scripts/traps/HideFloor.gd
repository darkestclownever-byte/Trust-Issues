extends TrapBase
## hide_floor - on_land - the floor is fully solid but invisible until
## a player lands on a tile; that tile then stays visible forever
## (per room attempt). Origin: top-left of the segment, row = floor top.
## extra_params: tile_count.

var _tiles: int = 5
var _revealed: Array[bool] = []
var _body: StaticBody2D


func _ready() -> void:
	action = "hide_floor"
	trigger = "on_land"
	if extra_params.has("tile_count"):
		_tiles = int(extra_params["tile_count"])
	_revealed.resize(_tiles)
	for i in _tiles:
		_revealed[i] = false
	_body = make_solid(Vector2(32.0 * float(_tiles), 32), Vector2(16.0 * float(_tiles), 16)) as StaticBody2D


func _reset_state() -> void:
	for i in _revealed.size():
		_revealed[i] = false
	queue_redraw()


func _trap_tick(_delta: float) -> void:
	for p in players():
		var n := p as Node2D
		if n == null or _is_player_dead(n) or not player_feet_on_floor(n):
			continue
		var pr := player_rect(n)
		for i in _tiles:
			if _revealed[i]:
				continue
			var tile_rect := Rect2(global_position + Vector2(32.0 * float(i), -20.0), Vector2(32, 24))
			if pr.intersects(tile_rect):
				_revealed[i] = true
				fired = true
				fx_requested.emit("puff", global_position + Vector2(32.0 * float(i) + 16.0, 0.0))
				queue_redraw()


func _draw() -> void:
	for i in _tiles:
		if not _revealed[i]:
			# barely-there dust shimmer so a careful eye can find the edge
			var a := 0.05 + 0.03 * sin(_anim_time * 2.0 + float(i))
			draw_rect(Rect2(32.0 * float(i) + 2.0, 1.0, 28.0, 2.0), Color(0.7, 0.7, 0.75, a))
			continue
		var rect := Rect2(32.0 * float(i), 0, 32, 32)
		draw_tile_rect(rect, UITheme.COL_TILE)
		draw_rect(Rect2(rect.position + Vector2(2, 2), Vector2(28, 3)), Color(0.85, 0.80, 1.0, 0.35))
