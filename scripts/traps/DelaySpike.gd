extends TrapBase
## delay_spike - on_step - fires 0.4s AFTER you pass over it,
## punishing players who stop to "check" the room. Keep moving and
## it pops up harmlessly behind you. One-shot per room reset,
## lethal for 1.1s while extended. Origin: bottom-centre of the cell.

var _state: int = 0            ## 0 hidden, 1 armed, 2 extended, 3 spent
var _timer: float = 0.0
var _ext: float = 0.0          ## 0..1 extension animation


func _ready() -> void:
	action = "delay_spike"
	trigger = "on_step"
	if delay == 0.0:
		delay = 0.4
	if duration == 1.0:
		duration = 1.1


func _reset_state() -> void:
	_state = 0
	_timer = 0.0
	_ext = 0.0
	queue_redraw()


func _trap_tick(delta: float) -> void:
	if _state == 0:
		var zone := Rect2(global_position + Vector2(-16, -34), Vector2(32, 34))
		for p in players():
			var n := p as Node2D
			if n == null or _is_player_dead(n):
				continue
			if player_feet_on_floor(n) and player_rect(n).intersects(zone):
				_state = 1
				_timer = delay
				fired = true
				AudioManager.play_sfx("click")
				queue_redraw()
				break
	elif _state == 1:
		_timer -= delta
		queue_redraw()
		if _timer <= 0.0:
			_state = 2
			_timer = duration
			AudioManager.play_sfx("trap_fire")
			fx_requested.emit("dust", global_position + Vector2(0, -4))
	elif _state == 2:
		_timer -= delta
		_ext = minf(1.0, _ext + delta * 7.0)
		queue_redraw()
		if _ext > 0.65:
			var kill_rect := Rect2(global_position + Vector2(-13, -24.0 * _ext), Vector2(26, 24.0 * _ext))
			for p in players():
				var n := p as Node2D
				if n != null and not _is_player_dead(n) and player_rect(n).intersects(kill_rect):
					kill_player(n)
		if _timer <= 0.0:
			_state = 3
	elif _state == 3:
		_ext = maxf(0.0, _ext - delta * 5.0)
		if _ext <= 0.0:
			_state = 3
		queue_redraw()


func _draw() -> void:
	# floor plate with a seam: the tell that this tile is "loaded"
	draw_rect(Rect2(-16, -3, 32, 3), Color(0.28, 0.28, 0.32))
	draw_rect(Rect2(-16, -3, 32, 1), Color(0.55, 0.55, 0.62))
	if _state == 1:
		# armed: a hairline of red light in the seam + faint ticking shake
		var j := sin(_anim_time * 40.0) * 0.6
		draw_rect(Rect2(-14 + j, -4, 28, 1.5), UITheme.COL_HAZARD)
	elif _ext > 0.02:
		draw_spike_row(Vector2(0, 0), 1, 24.0 * _ext, UITheme.COL_HAZARD)
