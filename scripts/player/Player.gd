class_name Player
extends CharacterBody2D
## Trust Issues player. CharacterBody2D + move_and_slide() only.
## Spec numbers: run 190, accel 2400, friction 3000, gravity 1400,
## max fall 700, jump -430 (variable: release cuts rise to 40%),
## coyote 0.10s, jump buffer 0.10s, delta capped at 1/30s.
## Squash & stretch is applied to the Visual child ONLY (never the
## body, which would rescale the collision shape).

signal jumped
signal landed(fall_speed: float)
signal died(player: Node2D)

const RUN_SPEED := 190.0
const ACCEL := 2400.0
const FRICTION := 3000.0
const GRAVITY := 1400.0
const MAX_FALL := 700.0
const JUMP_VELOCITY := 430.0
const SPRING_VELOCITY := 980.0
const COYOTE_TIME := 0.10
const JUMP_BUFFER := 0.10
const JUMP_CUT := 0.4
const BODY_SIZE := Vector2(14, 20)

var player_index: int = 0           ## 0 = P1 (touch/arrows/gamepad-free), 1 = P2 (WASD/gamepad)
var dead: bool = false
var controls_reversed: bool = false
var gravity_dir: int = 1            ## +1 normal, -1 flipped (trap-driven)
var frozen: bool = false            ## set by Game during death/win/pause cinematics

var _coyote: float = 0.0
var _jump_buffer: float = 0.0
var _prev_jump_held: bool = false
var _jump_cut_done: bool = false
var _was_on_floor: bool = false
var _touch: Node = null             ## TouchControls (duck-typed)
var _touch_index: int = 0
var _fall_before_move: float = 0.0

@onready var visual: Node2D = $Visual


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 12.0
	add_to_group("players")
	if visual:
		visual.set("player_index", player_index)


func get_body_size() -> Vector2:
	return BODY_SIZE


func set_touch_source(touch: Node, idx: int) -> void:
	_touch = touch
	_touch_index = idx


func set_player_index(idx: int) -> void:
	player_index = idx
	_touch_index = idx
	if visual:
		visual.set("player_index", idx)


func clear_trap_effects() -> void:
	controls_reversed = false
	set_gravity_flip(false)


func set_gravity_flip(on: bool) -> void:
	gravity_dir = -1 if on else 1
	up_direction = Vector2(0, -float(gravity_dir))
	if on:
		_coyote = COYOTE_TIME
		_jump_cut_done = true


func launch_from_spring(power: float = SPRING_VELOCITY) -> void:
	if dead:
		return
	velocity.y = -power * float(gravity_dir)
	_jump_cut_done = true
	_coyote = 0.0
	_jump_buffer = 0.0
	if visual and visual.has_method("stretch_jump"):
		visual.call("stretch_jump")


func kill() -> void:
	if dead:
		return
	dead = true
	velocity = Vector2.ZERO
	died.emit(self)


func respawn(at_pos: Vector2) -> void:
	dead = false
	controls_reversed = false
	gravity_dir = 1
	up_direction = Vector2.UP
	velocity = Vector2.ZERO
	global_position = at_pos
	_coyote = 0.0
	_jump_buffer = 0.0
	_prev_jump_held = false
	_jump_cut_done = false
	visible = true
	if visual:
		visual.visible = true
		if visual.has_method("reset_visual"):
			visual.call("reset_visual")


# ------------------------------------------------------------------- input
func _read_input() -> Vector2:
	## returns (move_x, jump_held_as_float_handled_separately)
	var ix := 0.0
	var jump := false
	if player_index == 0:
		if Input.is_action_pressed("p1_left"):
			ix -= 1.0
		if Input.is_action_pressed("p1_right"):
			ix += 1.0
		if Input.is_action_pressed("p1_jump"):
			jump = true
		# Single-player keyboard fallback: A/D + W also drive P1.
		# (In race mode P1 is arrows/touch only, P2 owns WASD.)
		if not GameState.is_race():
			if Input.is_physical_key_pressed(KEY_A):
				ix -= 1.0
			if Input.is_physical_key_pressed(KEY_D):
				ix += 1.0
			if Input.is_physical_key_pressed(KEY_W):
				jump = true
	else:
		if Input.is_action_pressed("p2_left"):
			ix -= 1.0
		if Input.is_action_pressed("p2_right"):
			ix += 1.0
		if Input.is_action_pressed("p2_jump"):
			jump = true
		# Gamepad: first connected pad drives P2 (spec: P1 touch, P2 pad).
		var pads := Input.get_connected_joypads()
		if not pads.is_empty():
			var dev := int(pads[0])
			var axis := Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)
			if absf(axis) > 0.22:
				ix = signf(axis)
			if Input.is_joy_button_pressed(dev, JOY_BUTTON_A):
				jump = true
			if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_LEFT):
				ix -= 1.0
			if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_RIGHT):
				ix += 1.0
			if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_UP):
				jump = true
	# Touch buttons (set by TouchControls through Game)
	if _touch != null and is_instance_valid(_touch):
		if bool(_touch.call("is_touch_left", _touch_index)):
			ix -= 1.0
		if bool(_touch.call("is_touch_right", _touch_index)):
			ix += 1.0
		if bool(_touch.call("is_touch_jump", _touch_index)):
			jump = true
	ix = clampf(ix, -1.0, 1.0)
	if controls_reversed:
		ix = -ix
	return Vector2(ix, 1.0 if jump else 0.0)


func _physics_process(delta: float) -> void:
	if dead or frozen:
		velocity = Vector2.ZERO
		return
	delta = minf(delta, 1.0 / 30.0)     ## spec: cap delta, never tunnel

	var input := _read_input()
	var ix := input.x
	var jump_held := input.y > 0.5

	# timers: coyote + buffer
	if is_on_floor():
		_coyote = COYOTE_TIME
	else:
		_coyote = maxf(0.0, _coyote - delta)
	if jump_held and not _prev_jump_held:
		_jump_buffer = JUMP_BUFFER
	else:
		_jump_buffer = maxf(0.0, _jump_buffer - delta)

	# gravity (direction-aware for gravity_flip traps)
	velocity.y += GRAVITY * float(gravity_dir) * delta
	if gravity_dir > 0:
		velocity.y = minf(velocity.y, MAX_FALL)
	else:
		velocity.y = maxf(velocity.y, -MAX_FALL)

	# horizontal: accelerate / friction
	if ix != 0.0:
		velocity.x = move_toward(velocity.x, ix * RUN_SPEED, ACCEL * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, FRICTION * delta)

	# variable jump height: releasing while rising cuts velocity to 40%
	if not jump_held and _prev_jump_held and not _jump_cut_done:
		var rising := velocity.y * float(gravity_dir) < 0.0
		if rising:
			velocity.y *= JUMP_CUT
			_jump_cut_done = true

	# jump (buffered + coyote)
	if _jump_buffer > 0.0 and (is_on_floor() or _coyote > 0.0):
		velocity.y = -JUMP_VELOCITY * float(gravity_dir)
		_jump_buffer = 0.0
		_coyote = 0.0
		_jump_cut_done = false
		jumped.emit()
		AudioManager.play_sfx("jump")
		if visual and visual.has_method("stretch_jump"):
			visual.call("stretch_jump")

	_fall_before_move = velocity.y
	_was_on_floor = is_on_floor()
	move_and_slide()

	if is_on_floor() and not _was_on_floor:
		var impact := absf(_fall_before_move)
		landed.emit(impact)
		if impact > 140.0:
			AudioManager.play_sfx("land")
		if visual and visual.has_method("squash_land"):
			visual.call("squash_land", clampf(impact / 700.0, 0.0, 1.0))

	_prev_jump_held = jump_held
	if visual and visual.has_method("set_motion"):
		var look := 0.0
		if ix != 0.0:
			look = ix
		elif absf(velocity.x) > 8.0:
			look = signf(velocity.x)
		visual.call("set_motion", look, velocity.x, velocity.y, is_on_floor(), controls_reversed, gravity_dir)
