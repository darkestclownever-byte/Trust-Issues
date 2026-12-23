extends Node2D
## Trust Issues - game scene root.
## Owns: player count (1P / 2P race), the death -> respawn loop
## (0.15s hitstop + 0.2s flash/shake, back in <0.4s), stage timer,
## pause/restart/skip wiring, round/match flow, true ending.
## The Game node itself runs ALWAYS (for pause-key polling while the
## tree is paused); World is explicitly PAUSABLE so all gameplay -
## physics, traps, timers - freezes correctly in the pause menu.

const PlayerScene := preload("res://scenes/game/Player.tscn")

@onready var world: Node2D = $World
@onready var room: Room = $World/Room
@onready var players_holder: Node2D = $World/PlayersHolder
@onready var effects: Node2D = $World/Effects
@onready var hud: CanvasLayer = $HUD
@onready var touch: CanvasLayer = $TouchControls

var level: LevelData = null
var players: Array = []
var stage_time: float = 0.0
var running: bool = false

var _shake_mag: float = 0.0
var _respawning: Dictionary = {}       ## instance_id -> true
var _clear_pending: bool = false
var _panel_mode: String = ""           ## "", "true_ending", "game_complete", "race_match"
var _prev_pause: bool = false
var _prev_restart: bool = false
var _last_tenth_shown: int = -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	randomize()
	room.player_died.connect(_on_room_player_died)
	room.stage_cleared.connect(_on_stage_cleared)
	room.fx.connect(_on_room_fx)
	room.trap_message.connect(func(text: String, color: Color) -> void: hud.call("show_message", text, color, 1.5))
	room.coin_collected.connect(func(_pos: Vector2, total: int) -> void: hud.call("set_coins", total))
	room.key_collected.connect(_on_key_collected)
	hud.connect("pause_requested", _on_pause_requested)
	hud.connect("resume_requested", func() -> void: set_pause(false))
	hud.connect("restart_requested", restart_stage)
	hud.connect("quit_requested", _goto_doors)
	hud.connect("skip_requested", _on_skip)
	hud.connect("end_primary_requested", _on_end_primary)
	hud.connect("end_secondary_requested", _goto_doors)
	hud.connect("secret_requested", _on_secret_requested)
	load_current_stage()


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false


# --------------------------------------------------------------- stage flow
func load_current_stage() -> void:
	_clear_pending = false
	_panel_mode = ""
	_respawning.clear()
	stage_time = 0.0
	_last_tenth_shown = -1
	_shake_mag = 0.0
	world.position = Vector2.ZERO
	level = LevelDatabase.get_level(GameState.current_door, GameState.current_stage)
	_ensure_players()
	room.load_level(level, GameState.is_race())
	_place_players_at_spawns()
	hud.call("hide_end")
	hud.call("show_pause", false)
	hud.call("set_stage", level)
	hud.call("set_deaths_total", SaveManager.get_deaths(level.door_number, level.stage_number))
	if GameState.is_race():
		hud.call("set_race_wins", GameState.race_wins[0], GameState.race_wins[1])
		touch.call("set_race_mode", true)
	else:
		hud.call("hide_race_wins")
		touch.call("set_race_mode", false)
	touch.call("set_controls_visible", true)
	running = true
	get_tree().paused = false
	Engine.time_scale = 1.0


func _ensure_players() -> void:
	var wanted := 2 if GameState.is_race() else 1
	while players.size() < wanted:
		var idx := players.size()
		var p: Player = PlayerScene.instantiate() as Player
		p.set_player_index(idx)
		players_holder.add_child(p)
		p.set_touch_source(touch, idx)
		players.append(p)
		p.landed.connect(_on_player_landed.bind(p))
	while players.size() > wanted:
		var extra: Player = players.pop_back() as Player
		players_holder.remove_child(extra)
		extra.queue_free()
	room.bind_players(players)


func _place_players_at_spawns() -> void:
	for i in players.size():
		var p := players[i] as Player
		p.respawn(room.get_spawn(i))
		p.frozen = false


func restart_stage() -> void:
	if _clear_pending:
		return
	set_pause(false)
	room.reset_room()
	_place_players_at_spawns()
	stage_time = 0.0
	_last_tenth_shown = -1
	running = true


func _process(delta: float) -> void:
	# Pause / restart keys work even while paused (this node is ALWAYS).
	var pause_now := Input.is_action_pressed("pause_game")
	if pause_now and not _prev_pause:
		if get_tree().paused:
			set_pause(false)
		elif not _clear_pending and not bool(hud.call("is_end_visible")):
			set_pause(true)
	_prev_pause = pause_now
	var restart_now := Input.is_action_pressed("restart_stage")
	if restart_now and not _prev_restart and not get_tree().paused:
		restart_stage()
	_prev_restart = restart_now

	if get_tree().paused or not running:
		return

	stage_time += delta
	var tenth := int(stage_time * 10.0)
	if tenth != _last_tenth_shown:
		_last_tenth_shown = tenth
		hud.call("set_timer", stage_time)

	if _shake_mag > 0.05:
		world.position = Vector2(randf_range(-_shake_mag, _shake_mag), randf_range(-_shake_mag, _shake_mag))
		_shake_mag = lerpf(_shake_mag, 0.0, clampf(delta * 7.0, 0.0, 1.0))
	else:
		world.position = Vector2.ZERO

	# Falling below the room = death (checked here, traps stay decoupled).
	for p in players:
		var pl := p as Player
		if pl != null and not pl.dead and pl.global_position.y > 790.0:
			_on_room_player_died(pl, Vector2(clampf(pl.global_position.x, 20.0, 1260.0), 700.0))


func _on_pause_requested() -> void:
	if _clear_pending or bool(hud.call("is_end_visible")):
		return
	set_pause(true)


func set_pause(on: bool) -> void:
	if _clear_pending and on:
		return
	get_tree().paused = on
	hud.call("show_pause", on)
	touch.call("set_controls_visible", not on)


func _main() -> Node:
	return get_tree().get_first_node_in_group("scene_manager")


func _goto_doors() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	var m := _main()
	if m != null and m.has_method("show_doors"):
		m.call("show_doors")


func _goto_title() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	var m := _main()
	if m != null and m.has_method("show_title"):
		m.call("show_title")


func _on_secret_requested() -> void:
	set_pause(false)
	GameState.start_single(GameState.SECRET_DOOR, 1)
	load_current_stage()


# ------------------------------------------------------------------- death
func _on_room_player_died(player: Node2D, at_pos: Vector2) -> void:
	if not is_instance_valid(player) or _clear_pending:
		return
	var id := player.get_instance_id()
	if _respawning.has(id):
		return
	_respawning[id] = true
	var pl := player as Player
	var idx := players.find(player)
	var attempts := GameState.register_death()

	# --- juice: hitstop, flash, shake, burst (all overlapping, <0.4s total)
	player.call("kill")
	if is_instance_valid(effects):
		effects.call("burst", "death", at_pos)
	AudioManager.play_sfx("death")
	hud.call("flash_red", 0.38)
	if SaveManager.shake_enabled:
		_shake_mag = 6.0
	Engine.time_scale = 0.05
	await get_tree().create_timer(0.15, true, false, true).timeout
	if not is_inside_tree():
		return
	Engine.time_scale = 1.0
	await get_tree().create_timer(0.20).timeout
	if not is_inside_tree():
		return

	if not GameState.is_race():
		# Single-player: restore the ENTIRE room snapshot, then respawn.
		var total := SaveManager.add_death(level.door_number, level.stage_number)
		hud.call("set_deaths_total", total)
		hud.call("set_attempt_deaths", attempts)
		room.reset_room()
		hud.call("set_coins", room.room_coins)
	else:
		# Race: the shared room keeps running for the other player.
		hud.call("show_message", "P%d DOWN!" % (idx + 1), UITheme.COL_HAZARD, 0.8)
	if is_instance_valid(pl):
		pl.respawn(room.get_spawn(maxi(0, idx)))
		pl.frozen = false
	_respawning.erase(id)


func _on_player_landed(_fall_speed: float, player: Player) -> void:
	if is_instance_valid(effects) and is_instance_valid(player):
		effects.call("burst", "land_dust", player.global_position + Vector2(0, 10))


# -------------------------------------------------------------------- traps
func _on_room_fx(kind: String, at_pos: Vector2) -> void:
	if kind == "shake_small":
		if SaveManager.shake_enabled:
			_shake_mag = maxf(_shake_mag, 3.0)
		return
	if is_instance_valid(effects):
		effects.call("burst", kind, at_pos)


func _on_key_collected(key_id: int, _at_pos: Vector2) -> void:
	hud.call("set_keys", SaveManager.key_count())
	if SaveManager.all_keys_found():
		hud.call("show_message", "ALL 10 KEYS FOUND!", UITheme.COL_KEY, 2.2)
	else:
		hud.call("show_message", "PURPLE KEY %d/10 (%d this run)" % [SaveManager.key_count(), key_id], UITheme.COL_KEY, 1.6)


# ---------------------------------------------------------------------- win
func _on_stage_cleared(player: Node2D) -> void:
	if _clear_pending or not is_instance_valid(player):
		return
	_clear_pending = true
	running = false
	# door open animation
	for child in room.dynamics.get_children():
		if child.get("action") == "door" and child.has_method("open_door"):
			child.call("open_door")
	AudioManager.play_sfx("door")
	if is_instance_valid(effects):
		effects.call("burst", "sparkle", player.global_position)
	for p in players:
		(p as Player).frozen = true

	if GameState.is_race():
		_race_round_won(player)
		return

	SaveManager.mark_completed(level.door_number, level.stage_number, stage_time)
	if level.is_secret():
		SaveManager.mark_true_ending()
		AudioManager.play_sfx("win")
		_panel_mode = "true_ending"
		hud.call("show_end", "TRUE ENDING",
			"Door %d-5 cleared. The double-purple door closes behind you.\n\nTotal deaths: %d    Purple keys: %d/10\nBest time on this stage: %s\n\nThanks for playing TRUST ISSUES.\nEvery death taught you something. You trusted nothing. It worked."
			% [16, SaveManager.total_deaths(), SaveManager.key_count(), SaveManager.format_time(SaveManager.get_best_time(17, 1))],
			"TITLE", "DOOR SELECT")
		return
	if GameState.is_final_stage():
		AudioManager.play_sfx("win")
		_panel_mode = "game_complete"
		var key_line := "All 80 doors cleared!" if SaveManager.completed_count() >= 80 else "All 16 doors cleared!"
		if SaveManager.all_keys_found():
			key_line += "\nThe SECRET DOOR (door 17) is open in door select."
		else:
			key_line += "\n%d/10 purple keys found. 10 secrets remain hidden..." % SaveManager.key_count()
		hud.call("show_end", "YOU BEAT TRUST ISSUES!",
			"%s\n\nTotal deaths: %d\nStages cleared: %d/80" % [key_line, SaveManager.total_deaths(), SaveManager.completed_count()],
			"TITLE", "DOOR SELECT")
		return

	AudioManager.play_sfx("win")
	hud.call("show_message", "STAGE CLEAR!", UITheme.COL_DOOR, 0.9)
	_advance_after_delay(0.9)


func _race_round_won(player: Node2D) -> void:
	var winner := players.find(player)
	if winner < 0:
		winner = 0
	GameState.race_wins[winner] += 1
	hud.call("set_race_wins", GameState.race_wins[0], GameState.race_wins[1])
	if GameState.race_wins[winner] >= 3:
		AudioManager.play_sfx("win")
		_panel_mode = "race_match"
		if winner == 0:
			SaveManager.add_race_match_win()
		hud.call("show_end", "P%d WINS THE MATCH!" % (winner + 1),
			"P1 %d - %d P2\nBest of 5 rounds on Door %d-%d. Loser buys the rematch."
			% [GameState.race_wins[0], GameState.race_wins[1], GameState.current_door, GameState.current_stage],
			"REMATCH", "TITLE")
	else:
		AudioManager.play_sfx("win")
		hud.call("show_message", "ROUND TO P%d!" % (winner + 1), UITheme.COL_DOOR, 1.0)
		_advance_after_delay(1.1)


func _advance_after_delay(sec: float) -> void:
	await get_tree().create_timer(sec).timeout
	if not is_inside_tree() or not _clear_pending:
		return
	if GameState.is_race():
		# Same room, next round: full reset, race score kept.
		_clear_pending = false
		room.reset_room()
		_place_players_at_spawns()
		stage_time = 0.0
		_last_tenth_shown = -1
		running = true
		return
	var nxt := GameState.next_position()
	GameState.start_single(nxt.x, nxt.y)
	load_current_stage()


func _on_skip() -> void:
	if GameState.is_race() or _clear_pending:
		return
	SaveManager.mark_completed(GameState.current_door, GameState.current_stage)
	_clear_pending = true
	running = false
	if level != null and level.is_secret():
		SaveManager.mark_true_ending()
		_panel_mode = "true_ending"
		hud.call("show_end", "TRUE ENDING (SKIPPED TO)",
			"The double-purple door closes behind you.\n\nTotal deaths: %d    Purple keys: %d/10\n\nThanks for playing TRUST ISSUES."
			% [SaveManager.total_deaths(), SaveManager.key_count()],
			"TITLE", "DOOR SELECT")
		return
	if GameState.is_final_stage():
		_panel_mode = "game_complete"
		hud.call("show_end", "YOU BEAT TRUST ISSUES! (SKIPPED TO)",
			"All 16 doors cleared.\n\nTotal deaths: %d\nStages cleared: %d/80" % [SaveManager.total_deaths(), SaveManager.completed_count()],
			"TITLE", "DOOR SELECT")
		return
	hud.call("show_message", "SKIPPED. We won't tell.", UITheme.COL_DIM, 1.2)
	_advance_after_delay(0.4)


func _on_end_primary() -> void:
	AudioManager.play_sfx("click")
	if _panel_mode == "race_match":
		hud.call("hide_end")
		GameState.reset_race_match()
		hud.call("set_race_wins", 0, 0)
		_clear_pending = false
		room.reset_room()
		_place_players_at_spawns()
		stage_time = 0.0
		running = true
		_panel_mode = ""
		return
	_goto_title()


func _on_player_died_signal(player: Node2D) -> void:
	# Fallback path if Player.kill() was ever triggered directly.
	_on_room_player_died(player, player.global_position)
