extends Node2D
## Tiny pooled pixel-particle system (no textures, no allocs per frame
## beyond the burst itself). Game calls burst(kind, pos); particles and
## explosion rings update here and draw with draw_rect/draw_circle.

var _parts: Array = []    ## {pos, vel, life, max_life, size, color, grav}
var _rings: Array = []    ## {pos, life, max_life, color}

const MAX_PARTS := 420


func burst(kind: String, at_pos: Vector2) -> void:
	match kind:
		"explosion":
			_spawn(at_pos, 26, Color(1.0, 0.45, 0.20), 260.0, 0.7, 5.0, 500.0)
			_spawn(at_pos, 14, Color(1.0, 0.82, 0.35), 180.0, 0.45, 4.0, 200.0)
			_spawn(at_pos, 10, Color(0.25, 0.24, 0.28), 120.0, 0.9, 6.0, -60.0)
			_rings.append({"pos": at_pos, "life": 0.35, "max_life": 0.35, "color": Color(1.0, 0.6, 0.3, 0.8)})
		"death":
			_spawn(at_pos, 8, Color(0.949, 0.949, 0.949), 170.0, 0.5, 4.0, 420.0)
			_spawn(at_pos, 6, Color(0.902, 0.224, 0.275), 140.0, 0.45, 3.0, 420.0)
		"key_burst":
			_spawn(at_pos, 22, UITheme.COL_KEY, 200.0, 0.7, 4.0, 60.0)
			_spawn(at_pos, 8, Color(1, 1, 1), 120.0, 0.5, 3.0, 0.0)
		"debris":
			_spawn(at_pos, 10, Color(0.45, 0.43, 0.48), 130.0, 0.55, 4.0, 700.0)
		"dust":
			_spawn(at_pos, 7, Color(0.62, 0.62, 0.68, 0.8), 70.0, 0.45, 5.0, -30.0)
		"puff":
			_spawn(at_pos, 8, Color(0.85, 0.85, 0.9, 0.85), 55.0, 0.4, 5.0, -80.0)
		"sparks":
			_spawn(at_pos, 12, Color(1.0, 0.82, 0.35), 220.0, 0.4, 3.0, 300.0)
		"sparkle":
			_spawn(at_pos, 12, Color(1.0, 0.85, 0.4), 110.0, 0.45, 3.0, 90.0)
		"spring":
			_spawn(at_pos, 10, Color(1, 1, 1, 0.9), 130.0, 0.35, 3.0, 60.0)
		"land_dust":
			_spawn(at_pos, 6, Color(0.62, 0.62, 0.68, 0.8), 80.0, 0.3, 4.0, 40.0)
		_:
			_spawn(at_pos, 8, Color(1, 1, 1), 120.0, 0.4, 3.0, 300.0)


func _spawn(at_pos: Vector2, count: int, col: Color, speed: float, life: float, size: float, grav: float) -> void:
	for i in count:
		if _parts.size() >= MAX_PARTS:
			return
		var a := randf() * TAU
		var sp := speed * randf_range(0.25, 1.0)
		var l := life * randf_range(0.5, 1.0)
		_parts.append({
			"pos": at_pos + Vector2(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0)),
			"vel": Vector2(cos(a) * sp, sin(a) * sp - speed * 0.25),
			"life": l, "max_life": l,
			"size": size * randf_range(0.6, 1.3),
			"color": col, "grav": grav,
		})


func _process(delta: float) -> void:
	if _parts.is_empty() and _rings.is_empty():
		return
	var i := _parts.size() - 1
	while i >= 0:
		var p: Dictionary = _parts[i]
		var life := float(p["life"]) - delta
		if life <= 0.0:
			_parts.remove_at(i)
		else:
			p["life"] = life
			var vel: Vector2 = p["vel"]
			vel.y += float(p["grav"]) * delta
			p["vel"] = vel
			p["pos"] = (p["pos"] as Vector2) + vel * delta
			_parts[i] = p
		i -= 1
	var j := _rings.size() - 1
	while j >= 0:
		var r: Dictionary = _rings[j]
		var rl := float(r["life"]) - delta
		if rl <= 0.0:
			_rings.remove_at(j)
		else:
			r["life"] = rl
			_rings[j] = r
		j -= 1
	queue_redraw()


func _draw() -> void:
	for p in _parts:
		var life_frac := float(p["life"]) / maxf(0.001, float(p["max_life"]))
		var col: Color = p["color"]
		col.a *= life_frac
		var s := float(p["size"]) * (0.4 + 0.6 * life_frac)
		var pos: Vector2 = p["pos"]
		draw_rect(Rect2(pos - Vector2(s, s) * 0.5, Vector2(s, s)), col)
	for r in _rings:
		var frac := 1.0 - float(r["life"]) / float(r["max_life"])
		var col2: Color = r["color"]
		col2.a = (1.0 - frac) * 0.8
		draw_arc(r["pos"], 8.0 + frac * 58.0, 0.0, TAU, 24, col2, 4.0)
