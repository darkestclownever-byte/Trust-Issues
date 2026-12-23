extends Control
## Boot scene. Owns the screen root and swaps Title / DoorSelect / Game.
## Screens reach this node through the "scene_manager" group.
## Dev smoke test:  godot --path . -- --autotest [--door=N --stage=N --race]

const TitleScene := preload("res://scenes/title/TitleScreen.tscn")
const DoorSelectScene := preload("res://scenes/doors/DoorSelect.tscn")
const GameScene := preload("res://scenes/game/Game.tscn")

@onready var screen_root: Control = %ScreenRoot


func _ready() -> void:
	add_to_group("scene_manager")
	var args := OS.get_cmdline_user_args()
	if args.has("--autotest"):
		_autotest.call_deferred(args)
		return
	show_title()


func _swap(scene: PackedScene) -> void:
	for child in screen_root.get_children():
		screen_root.remove_child(child)
		child.queue_free()
	var inst := scene.instantiate()
	screen_root.add_child(inst)


func show_title() -> void:
	_swap(TitleScene)


func show_doors() -> void:
	_swap(DoorSelectScene)


func show_game() -> void:
	_swap(GameScene)


func _arg_value(args: PackedStringArray, name: String, fallback: int) -> int:
	for a in args:
		if a.begins_with(name + "="):
			return int(a.trim_prefix(name + "="))
	return fallback


func _autotest(args: PackedStringArray) -> void:
	var door := clampi(_arg_value(args, "--door", 1), 1, 17)
	var stage := clampi(_arg_value(args, "--stage", 1), 1, 5)
	if args.has("--race"):
		GameState.start_race_match(door, stage)
	else:
		GameState.start_single(door, stage)
	show_game()
	await get_tree().create_timer(2.5).timeout
	print("[autotest] door %d stage %d mode %d reached without errors" % [door, stage, GameState.mode])
	get_tree().quit()
