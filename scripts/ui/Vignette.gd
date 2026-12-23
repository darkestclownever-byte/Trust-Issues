extends Control
## Subtle CRT-ish vignette drawn with plain rects (no shaders,
## no post-processing cost). Redraws only on resize.

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var steps := 18
	var max_inset := 46.0
	for i in steps:
		var t := float(i) / float(steps)
		var inset := t * max_inset
		var a := 0.16 * (1.0 - t * t)
		if a <= 0.004:
			continue
		var c := Color(0, 0, 0, a)
		var rect := Rect2(inset, inset, size.x - inset * 2.0, size.y - inset * 2.0)
		# four border bands for this step
		draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, 3.0), c)
		draw_rect(Rect2(rect.position.x, rect.position.y + rect.size.y - 3.0, rect.size.x, 3.0), c)
		draw_rect(Rect2(rect.position.x, rect.position.y, 3.0, rect.size.y), c)
		draw_rect(Rect2(rect.position.x + rect.size.x - 3.0, rect.position.y, 3.0, rect.size.y), c)
