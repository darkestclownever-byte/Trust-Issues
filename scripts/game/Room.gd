class_name Room
extends Node2D
## Builds a playable room from LevelData (ASCII). Static '#' tiles go to
## a TileMapLayer (procedural TileSet generated in code) + merged
## StaticBody2D runs for collision. Everything else becomes a trap /
## pickup node under Dynamics, on a separate layer from tile collision.
## reset_room() rebuilds Dynamics from the same data, which restores
## the exact room snapshot: trap states, timers, collapsed tiles,
## reversed controls, collected coins/keys - deterministically.

signal player_died(player: Node2D, at_pos: Vector2)
signal stage_cleared(player: Node2D)
signal coin_collected(at_pos: Vector2, room_total: int)
signal key_collected(key_id: int, at_pos: Vector2)
signal trap_message(text: String, color: Color)
signal fx(kind: String, at_pos: Vector2)

const TILE := 32
const ROOM_W := 1280.0
const ROOM_H := 720.0
const FLOOR_TOP := 672.0

const CollapseFloorS := preload("res://scripts/traps/CollapseFloor.gd")
const SlideSpikeS := preload("res://scripts/traps/SlideSpike.gd")
const FakeDoorS := preload("res://scripts/traps/FakeDoor.gd")
const ReverseControlsS := preload("res://scripts/traps/ReverseControls.gd")
const DropCeilingS := preload("res://scripts/traps/DropCeiling.gd")
const HideFloorS := preload("res://scripts/traps/HideFloor.gd")
const ChaseSpikeS := preload("res://scripts/traps/ChaseSpike.gd")
const FallingBombS := preload("res://scripts/traps/FallingBomb.gd")
const GravityFlipS := preload("res://scripts/traps/GravityFlip.gd")
const FakeSpikeS := preload("res://scripts/traps/FakeSpike.gd")
const TeleportWallS := preload("res://scripts/traps/TeleportWall.gd")
const SpringPadS := preload("res://scripts/traps/SpringPad.gd")
const DelaySpikeS := preload("res://scripts/traps/DelaySpike.gd")
const ExplodeCoinS := preload("res://scripts/traps/ExplodeCoin.gd")
const BlinkFloorS := preload("res://scripts/traps/BlinkFloor.gd")
const StaticSpikeS := preload("res://scripts/traps/StaticSpike.gd")
const MovingPlatformS := preload("res://scripts/traps/MovingPlatform.gd")
const SabotageButtonS := preload("res://scripts/traps/SabotageButton.gd")
const DoorS := preload("res://scripts/traps/Door.gd")
const CoinS := preload("res://scripts/game/Coin.gd")
const PurpleKeyS := preload("res://scripts/game/PurpleKey.gd")

@onready var tiles: TileMapLayer = $Tiles
@onready var solids: StaticBody2D = $Solids
@onready var dynamics: Node2D = $Dynamics

var level: LevelData = null
var players: Array = []
var race_mode: bool = false
var spawn_points: Dictionary = {}        ## player_index -> Vector2 (body centre)
var room_coins: int = 0

static var _shared_tileset: TileSet = null


func _ready() -> void:
	tiles.tile_set = _get_tileset()
	tiles.collision_enabled = false


func bind_players(list: Array) -> void:
	players = list.duplicate()
	for child in dynamics.get_children():
		if child.has_method("bind_players"):
			child.call("bind_players", players)


func load_level(new_level: LevelData, race: bool) -> void:
	level = new_level
	race_mode = race
	room_coins = 0
	_clear_layer(solids)
	tiles.clear()
	_clear_layer(dynamics)
	queue_redraw()
	if level == null:
		return
	_build_static()
	_build_dynamics()
	bind_players(players)


func reset_room() -> void:
	## Snapshot restore: rebuild every dynamic element from level data.
	if level != null:
		load_level(level, race_mode)


func get_spawn(player_index: int) -> Vector2:
	if spawn_points.has(player_index):
		return spawn_points[player_index] as Vector2
	if spawn_points.has(0):
		return spawn_points[0] as Vector2
	return Vector2(80, FLOOR_TOP - 10.0)


# --------------------------------------------------------------- construction
func _clear_layer(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


static func _get_tileset() -> TileSet:
	if _shared_tileset != null:
		return _shared_tileset
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	var base := Color(0.227, 0.227, 0.259)
	img.fill(base)
	for y in 32:
		for x in 32:
			var c := base
			if x < 2 or y < 2 or x > 29 or y > 29:
				c = base.darkened(0.35)
			elif y == 2:
				c = base.lightened(0.18)
			elif (x * 7 + y * 13) % 19 == 0:
				c = base.darkened(0.12)
			elif (x * 3 + y * 11) % 23 == 0:
				c = base.lightened(0.08)
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	var src := TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = Vector2i(32, 32)
	src.create_tile(Vector2i.ZERO)
	var ts := TileSet.new()
	ts.tile_size = Vector2i(32, 32)
	ts.add_source(src, 0)
	_shared_tileset = ts
	return ts


func _runs_for(ch: String) -> Array:
	## Returns [[row, col_start, col_end], ...] contiguous runs of ch.
	var out: Array = []
	if level == null:
		return out
	var size := level.grid_size()
	for r in size.y:
		var c := 0
		while c < size.x:
			if level.cell_at(c, r) == ch:
				var c0 := c
				while c < size.x and level.cell_at(c, r) == ch:
					c += 1
				out.append([r, c0, c - 1])
			else:
				c += 1
	return out


func _build_static() -> void:
	var size := level.grid_size()
	for r in size.y:
		var c := 0
		while c < size.x:
			if level.cell_at(c, r) == "#":
				var c0 := c
				while c < size.x and level.cell_at(c, r) == "#":
					tiles.set_cell(Vector2i(c, r), 0, Vector2i.ZERO)
					c += 1
				var length := float(c - c0) * float(TILE)
				var shape := RectangleShape2D.new()
				shape.size = Vector2(length, float(TILE))
				var cs := CollisionShape2D.new()
				cs.shape = shape
				cs.position = Vector2((float(c0) + float(c)) * 0.5 * float(TILE), (float(r) + 0.5) * float(TILE))
				solids.add_child(cs)
			else:
				c += 1


func _spawn(script_res: GDScript, pos: Vector2, p_trigger: String, p_action: String, params: Dictionary, preset: Dictionary) -> Node2D:
	var t: Node2D = script_res.new() as Node2D
	t.position = pos
	if t.has_method("setup"):
		t.call("setup", p_trigger, p_action, params)
	for key in preset.keys():
		t.set(key, preset[key])
	dynamics.add_child(t)
	_wire_trap(t)
	return t


func _wire_trap(t: Node2D) -> void:
	if t.has_signal("player_killed"):
		t.connect("player_killed", _on_trap_player_killed)
	if t.has_signal("fx_requested"):
		t.connect("fx_requested", func(kind: String, at_pos: Vector2) -> void: fx.emit(kind, at_pos))
	if t.has_signal("message_requested"):
		t.connect("message_requested", func(text: String, color: Color) -> void: trap_message.emit(text, color))
	if t.has_method("bind_players"):
		t.call("bind_players", players)


func _on_trap_player_killed(player: Node2D) -> void:
	if is_instance_valid(player):
		player_died.emit(player, player.global_position)


func _build_dynamics() -> void:
	var size := level.grid_size()
	spawn_points.clear()

	# trigger columns for paired traps
	var t_cols: Array = []        ## 't' bomb triggers (global x)
	var big_t_cols: Array = []    ## 'T' drop triggers (global x)
	for r in size.y:
		for c in size.x:
			var ch := level.cell_at(c, r)
			if ch == "t":
				t_cols.append((float(c) + 0.5) * float(TILE))
			elif ch == "T":
				big_t_cols.append((float(c) + 0.5) * float(TILE))

	# spawns
	for r in size.y:
		for c in size.x:
			var ch := level.cell_at(c, r)
			if ch == "P":
				spawn_points[0] = Vector2((float(c) + 0.5) * float(TILE), (float(r) + 1.0) * float(TILE) - 10.0)
			elif ch == "2":
				spawn_points[1] = Vector2((float(c) + 0.5) * float(TILE), (float(r) + 1.0) * float(TILE) - 10.0)
	if not spawn_points.has(0):
		spawn_points[0] = Vector2(80, FLOOR_TOP - 10.0)
	if not spawn_points.has(1):
		spawn_points[1] = spawn_points[0] + Vector2(36, 0)

	# real door (first D column wins; the cell above is part of it)
	var door_done := false
	var fake_done := false
	for c in size.x:
		for r in size.y:
			var ch := level.cell_at(c, r)
			if ch == "D" and not door_done:
				door_done = true
				var pos := Vector2((float(c) + 0.5) * float(TILE), FLOOR_TOP)
				var d := _spawn(DoorS, pos, "on_enter", "door", {}, {"purple": level.is_secret()})
				d.connect("door_entered", func(player: Node2D) -> void: stage_cleared.emit(player))
			elif ch == "F" and not fake_done:
				fake_done = true
				var pos2 := Vector2((float(c) + 0.5) * float(TILE), FLOOR_TOP)
				_spawn(FakeDoorS, pos2, "on_enter", "fake_door", {}, {})

	# collapse tiles (one trap per tile, on_step)
	for run in _runs_for("="):
		for c in range(int(run[1]), int(run[2]) + 1):
			var pos := level.cell_center(c, int(run[0]))
			_spawn(CollapseFloorS, pos, "on_step", "collapse_floor", {"delay": 0.15}, {})

	# segment traps built from runs
	for run in _runs_for("b"):
		var n := int(run[2]) - int(run[1]) + 1
		var pos := Vector2(float(int(run[1])) * float(TILE), (float(int(run[0]))) * float(TILE))
		_spawn(BlinkFloorS, pos, "on_timer", "blink_floor", {"tile_count": n, "on_time": 0.75, "off_time": 0.5}, {})

	for run in _runs_for("h"):
		var n := int(run[2]) - int(run[1]) + 1
		var pos := Vector2(float(int(run[1])) * float(TILE), float(int(run[0])) * float(TILE))
		_spawn(HideFloorS, pos, "on_land", "hide_floor", {"tile_count": n}, {})

	var drop_runs := _runs_for("g")
	drop_runs.sort_custom(func(a: Array, b: Array) -> bool: return int(a[1]) < int(b[1]))
	big_t_cols.sort()
	for i in drop_runs.size():
		var run: Array = drop_runs[i]
		var n := int(run[2]) - int(run[1]) + 1
		var slab_cx := (float(int(run[1])) + float(int(run[2]) + 1)) * 0.5 * float(TILE)
		var pos := Vector2(slab_cx, level.cell_center(0, int(run[0])).y)
		var trig_x := float(big_t_cols[i]) if i < big_t_cols.size() else pos.x - float(n) * 16.0 - 64.0
		_spawn(DropCeilingS, pos, "on_proximity", "drop_ceiling",
			{"slab_size": Vector2(float(n) * 32.0, 32.0), "trigger_x": trig_x, "land_center_y": FLOOR_TOP - 16.0}, {})

	for run in _runs_for("~"):
		var n := int(run[2]) - int(run[1]) + 1
		var cx := (float(int(run[1])) + float(int(run[2]) + 1)) * 0.5 * float(TILE)
		var top_y := float(int(run[0])) * float(TILE)
		_spawn(MovingPlatformS, Vector2(cx, top_y + 7.0), "on_timer", "move_platform",
			{"platform_size": Vector2(float(n) * 32.0, 14.0), "speed": 70.0, "distance": 64.0}, {})

	for run in _runs_for("s"):
		var n := int(run[2]) - int(run[1]) + 1
		var cx := (float(int(run[1])) + float(int(run[2]) + 1)) * 0.5 * float(TILE)
		var base_y := (float(int(run[0])) + 1.0) * float(TILE)
		_spawn(FakeSpikeS, Vector2(cx, base_y), "on_enter", "fake_spike", {"tile_count": n}, {"tile_count": n})

	# reverse zones (run of 'r' on the walking row)
	for run in _runs_for("r"):
		var n := int(run[2]) - int(run[1]) + 1
		var pos := Vector2(float(int(run[1])) * float(TILE), FLOOR_TOP - 192.0)
		_spawn(ReverseControlsS, pos, "on_enter", "reverse_controls",
			{"duration": 1.5, "zone_size": Vector2(float(n) * 32.0, 192.0)}, {})

	# single-cell traps
	t_cols.sort()
	for r in size.y:
		for c in size.x:
			var ch := level.cell_at(c, r)
			var center := level.cell_center(c, r)
			var base_y := (float(r) + 1.0) * float(TILE)
			match ch:
				"^":
					_spawn(StaticSpikeS, Vector2(center.x, base_y), "on_enter", "static_spike", {}, {})
				"d":
					_spawn(DelaySpikeS, Vector2(center.x, base_y), "on_step", "delay_spike", {"delay": 0.4, "duration": 1.1}, {})
				"S":
					_spawn(SpringPadS, Vector2(center.x, base_y), "on_step", "spring_pad", {"speed": 980.0}, {})
				"e":
					_spawn(ExplodeCoinS, center, "on_enter", "explode_coin", {}, {})
				"C":
					var coin := _spawn(CoinS, center, "on_enter", "coin", {}, {})
					coin.connect("coin_collected", _on_coin_collected)
				"K":
					var preset := {"key_id": level.key_id, "already_owned": SaveManager.has_key(level.key_id)}
					var key_node := _spawn(PurpleKeyS, center, "on_proximity", "purple_key", {}, preset)
					key_node.connect("key_collected", _on_key_collected)
				"L":
					var door_guard := c >= 38
					var params := {"direction": -1}
					if door_guard:
						# bait-safe guard: blade (58px) is shorter than the trigger
						# range (95px), so there is a safe distance to bait from.
						params["distance"] = 95.0
						params["ext_len"] = 58.0
						params["duration"] = 0.85
					_spawn(SlideSpikeS, center, "on_proximity", "slide_spike", params, {})
				"x":
					_spawn(ChaseSpikeS, Vector2(center.x, base_y - 15.0), "on_proximity", "chase_spike", {"speed": 175.0}, {})
				"o":
					var trig := center.x - 96.0
					for tx in t_cols:
						if float(tx) <= center.x:
							trig = float(tx)
					_spawn(FallingBombS, center, "on_proximity", "falling_bomb",
						{"trigger_x": trig, "floor_y": FLOOR_TOP, "direction": 1}, {})
				"v":
					_spawn(GravityFlipS, Vector2(center.x, FLOOR_TOP), "on_proximity", "gravity_flip", {"duration": 1.2}, {})
				"W":
					_spawn(TeleportWallS, Vector2(center.x, FLOOR_TOP), "on_proximity", "teleport_wall", {"duration": 2.2}, {})
				"B":
					_spawn(SabotageButtonS, Vector2(center.x, FLOOR_TOP), "on_step", "sabotage",
						{"floor_y": FLOOR_TOP}, {"active_in_race": race_mode})


func _on_coin_collected(_player: Node2D, at_pos: Vector2) -> void:
	room_coins += 1
	AudioManager.play_sfx("coin")
	fx.emit("sparkle", at_pos)
	coin_collected.emit(at_pos, room_coins)


func _on_key_collected(key_id: int, _player: Node2D, at_pos: Vector2) -> void:
	var is_new := SaveManager.collect_key(key_id)
	AudioManager.play_sfx("key")
	fx.emit("key_burst", at_pos)
	key_collected.emit(key_id, at_pos)
	if is_new and SaveManager.all_keys_found():
		trap_message.emit("ALL 10 KEYS! THE SECRET DOOR IS OPEN", UITheme.COL_KEY)


# --------------------------------------------------------------------- decor
func _draw() -> void:
	draw_rect(Rect2(0, 0, ROOM_W, ROOM_H), UITheme.COL_BG)
	# faint wall panels
	var panel_col := Color(1, 1, 1, 0.025)
	for i in 10:
		var x := float(i) * 128.0
		draw_rect(Rect2(x, 0, 1, ROOM_H), panel_col)
	# deterministic cracks (visual only, seeded by stage - never gameplay)
	if level != null:
		var seed_v := float(level.door_number * 31 + level.stage_number * 17)
		for i in 5:
			var cx := fmod(seed_v * 137.0 + float(i) * 251.0, 1200.0) + 40.0
			var cy := fmod(seed_v * 89.0 + float(i) * 173.0, 520.0) + 60.0
			var crack := Color(0, 0, 0, 0.35)
			var p := Vector2(cx, cy)
			for k in 4:
				var np := p + Vector2(sin(seed_v + float(i * 4 + k) * 2.1) * 14.0, 10.0 + float(k) * 7.0)
				draw_line(p, np, crack, 1.5)
				p = np
	# soft glow strip under the ceiling
	draw_rect(Rect2(0, 32, ROOM_W, 2), Color(1, 1, 1, 0.05))
