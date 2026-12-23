extends Node
## Global run-time state: which stage/mode we are in, race score,
## per-attempt death counter (drives the SKIP button), and the
## InputMap actions (registered in code so project.godot stays tiny
## and nothing depends on editor-serialized input events).

const MODE_SINGLE := 0
const MODE_RACE := 1
const SECRET_DOOR := 17

var mode: int = MODE_SINGLE
var current_door: int = 1
var current_stage: int = 1
var race_wins: Array[int] = [0, 0]
var attempt_deaths: int = 0


func _ready() -> void:
	_register_inputs()


func _register_inputs() -> void:
	_add_keys("p1_left", [KEY_LEFT])
	_add_keys("p1_right", [KEY_RIGHT])
	_add_keys("p1_jump", [KEY_UP, KEY_SPACE])
	_add_keys("p2_left", [KEY_A])
	_add_keys("p2_right", [KEY_D])
	_add_keys("p2_jump", [KEY_W])
	_add_keys("pause_game", [KEY_ESCAPE])
	_add_keys("restart_stage", [KEY_R])
	if not InputMap.has_action("ui_accept"):
		_add_keys("ui_accept", [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE])
	if not InputMap.has_action("ui_cancel"):
		_add_keys("ui_cancel", [KEY_ESCAPE])


func _add_keys(action_name: String, keys: Array) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name, 0.2)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action_name, ev)


func is_race() -> bool:
	return mode == MODE_RACE


func start_single(door: int, stage: int) -> void:
	mode = MODE_SINGLE
	current_door = door
	current_stage = stage
	attempt_deaths = 0


func start_race_match(door: int, stage: int) -> void:
	mode = MODE_RACE
	current_door = door
	current_stage = stage
	race_wins = [0, 0]
	attempt_deaths = 0


func reset_race_match() -> void:
	race_wins = [0, 0]


func reset_attempt() -> void:
	attempt_deaths = 0


func register_death() -> int:
	attempt_deaths += 1
	return attempt_deaths


## Where progression goes after clearing the current stage.
## Returns the same position for the two terminal stages (16-5, secret).
func next_position() -> Vector2i:
	if current_door == SECRET_DOOR:
		return Vector2i(SECRET_DOOR, 1)
	if current_stage < 5:
		return Vector2i(current_door, current_stage + 1)
	if current_door < 16:
		return Vector2i(current_door + 1, 1)
	return Vector2i(16, 5)


func is_final_stage() -> bool:
	return (current_door == 16 and current_stage == 5) or current_door == SECRET_DOOR


func stage_label() -> String:
	if current_door == SECRET_DOOR:
		return "SECRET STAGE"
	return "DOOR %d - STAGE %d / 5" % [current_door, current_stage]
