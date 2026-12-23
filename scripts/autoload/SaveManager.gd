extends Node
## Persists everything that must survive an app restart:
## settings, per-stage deaths, completed stages, best times,
## the 10 purple keys, secret-stage reveal + true-ending flag.
## Backed by a ConfigFile at user://save.cfg. No network, zero permissions.

signal save_changed

const SAVE_PATH := "user://save.cfg"
const TOTAL_KEYS := 10

var music_volume: float = 0.7
var sfx_volume: float = 0.9
var shake_enabled: bool = true

var _deaths: Dictionary = {}        ## "door_stage" -> int
var _completed: Dictionary = {}     ## "door_stage" -> bool
var _best_times: Dictionary = {}    ## "door_stage" -> float seconds
var _keys: Array[int] = []          ## collected purple key ids (1..10)
var secret_revealed: bool = false   ## set by tapping the version label 5x in Settings
var true_ending_seen: bool = false
var race_matches_won: int = 0


func _ready() -> void:
	load_save()


func _skey(door: int, stage: int) -> String:
	return "%d_%d" % [door, stage]


# ------------------------------------------------------------------ storage
func load_save() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	music_volume = clampf(float(cfg.get_value("settings", "music_volume", 0.7)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("settings", "sfx_volume", 0.9)), 0.0, 1.0)
	shake_enabled = bool(cfg.get_value("settings", "shake_enabled", true))
	var d = cfg.get_value("progress", "deaths", {})
	if d is Dictionary:
		_deaths = (d as Dictionary).duplicate()
	var c = cfg.get_value("progress", "completed", {})
	if c is Dictionary:
		_completed = (c as Dictionary).duplicate()
	var b = cfg.get_value("progress", "best_times", {})
	if b is Dictionary:
		_best_times = (b as Dictionary).duplicate()
	_keys.clear()
	var ka = cfg.get_value("progress", "keys", [])
	if ka is Array:
		for v in ka:
			_keys.append(int(v))
	secret_revealed = bool(cfg.get_value("meta", "secret_revealed", false))
	true_ending_seen = bool(cfg.get_value("meta", "true_ending_seen", false))
	race_matches_won = int(cfg.get_value("meta", "race_matches_won", 0))


func persist() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("settings", "music_volume", music_volume)
	cfg.set_value("settings", "sfx_volume", sfx_volume)
	cfg.set_value("settings", "shake_enabled", shake_enabled)
	cfg.set_value("progress", "deaths", _deaths)
	cfg.set_value("progress", "completed", _completed)
	cfg.set_value("progress", "best_times", _best_times)
	cfg.set_value("progress", "keys", _keys)
	cfg.set_value("meta", "secret_revealed", secret_revealed)
	cfg.set_value("meta", "true_ending_seen", true_ending_seen)
	cfg.set_value("meta", "race_matches_won", race_matches_won)
	cfg.save(SAVE_PATH)
	save_changed.emit()


func reset_all() -> void:
	music_volume = 0.7
	sfx_volume = 0.9
	shake_enabled = true
	_deaths.clear()
	_completed.clear()
	_best_times.clear()
	_keys.clear()
	secret_revealed = false
	true_ending_seen = false
	race_matches_won = 0
	persist()
	if has_node("/root/AudioManager"):
		AudioManager.set_music_volume(music_volume)
		AudioManager.set_sfx_volume(sfx_volume)


func set_music_volume(v: float) -> void:
	music_volume = clampf(v, 0.0, 1.0)
	persist()
	if has_node("/root/AudioManager"):
		AudioManager.set_music_volume(music_volume)


func set_sfx_volume(v: float) -> void:
	sfx_volume = clampf(v, 0.0, 1.0)
	persist()
	if has_node("/root/AudioManager"):
		AudioManager.set_sfx_volume(sfx_volume)


func set_shake_enabled(v: bool) -> void:
	shake_enabled = v
	persist()


# ----------------------------------------------------------------- progress
func add_death(door: int, stage: int) -> int:
	var k := _skey(door, stage)
	var n := int(_deaths.get(k, 0)) + 1
	_deaths[k] = n
	persist()
	return n


func get_deaths(door: int, stage: int) -> int:
	return int(_deaths.get(_skey(door, stage), 0))


func total_deaths() -> int:
	var t := 0
	for k in _deaths.keys():
		t += int(_deaths[k])
	return t


func mark_completed(door: int, stage: int, time_sec: float = -1.0) -> void:
	var k := _skey(door, stage)
	_completed[k] = true
	if time_sec >= 0.0:
		var prev := float(_best_times.get(k, -1.0))
		if prev < 0.0 or time_sec < prev:
			_best_times[k] = time_sec
	persist()


func is_completed(door: int, stage: int) -> bool:
	return bool(_completed.get(_skey(door, stage), false))


func completed_count() -> int:
	var n := 0
	for d in range(1, 17):
		for s in range(1, 6):
			if is_completed(d, s):
				n += 1
	return n


func get_best_time(door: int, stage: int) -> float:
	return float(_best_times.get(_skey(door, stage), -1.0))


func highest_unlocked_door() -> int:
	var u := 1
	for d in range(1, 16):
		if is_completed(d, 5):
			u = d + 1
	return u


func is_door_unlocked(door: int) -> bool:
	if door <= 1:
		return true
	return door <= highest_unlocked_door()


func next_unfinished_stage() -> Vector2i:
	for d in range(1, 17):
		for s in range(1, 6):
			if not is_completed(d, s):
				return Vector2i(d, s)
	return Vector2i(16, 5)


# --------------------------------------------------------------------- keys
func collect_key(key_id: int) -> bool:
	if key_id <= 0 or _keys.has(key_id):
		return false
	_keys.append(key_id)
	_keys.sort()
	persist()
	return true


func has_key(key_id: int) -> bool:
	return _keys.has(key_id)


func key_count() -> int:
	return _keys.size()


func all_keys_found() -> bool:
	return _keys.size() >= TOTAL_KEYS


func set_secret_revealed(v: bool) -> void:
	secret_revealed = v
	persist()


func mark_true_ending() -> void:
	true_ending_seen = true
	persist()


func add_race_match_win() -> void:
	race_matches_won += 1
	persist()


static func format_time(sec: float) -> String:
	if sec < 0.0:
		return "--:--"
	var total := int(sec)
	var tenth := int((sec - float(total)) * 10.0)
	return "%d:%02d.%d" % [total / 60, total % 60, tenth]
