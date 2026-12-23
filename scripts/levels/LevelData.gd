class_name LevelData
extends Resource
## One stage of Trust Issues, stored as pure data.
## The map is an array of ASCII rows (40x22). Room.gd turns this into
## tiles, traps and pickups - no per-level node logic anywhere.

@export var door_number: int = 1
@export var stage_number: int = 1
@export var title: String = ""
@export var hint: String = ""
@export var key_id: int = 0            ## 1..10 secret purple key in this stage, 0 = none
@export var fake_door_x: int = 0       ## column of a fake door, 0 = none
@export var slide_guard: int = 0       ## 1 = slide spike guards the real door
@export var sabotage: int = 0          ## 1 = stage has a race sabotage button
@export var map_lines: PackedStringArray = PackedStringArray()

const TILE := 32


static func from_text(text: String) -> LevelData:
	var data := LevelData.new()
	var parts := text.split("\n")
	if parts.is_empty():
		return data
	var f := parts[0].split("|")
	if f.size() >= 8:
		data.door_number = int(f[0])
		data.stage_number = int(f[1])
		data.title = f[2]
		data.hint = f[3]
		data.key_id = int(f[4])
		data.fake_door_x = int(f[5])
		data.slide_guard = int(f[6])
		data.sabotage = int(f[7])
	for i in range(1, parts.size()):
		var line: String = parts[i]
		if line.length() > 0:
			data.map_lines.append(line)
	return data


func grid_size() -> Vector2i:
	var h := map_lines.size()
	var w := 0
	for line in map_lines:
		w = maxi(w, line.length())
	return Vector2i(w, h)


func cell_at(col: int, row: int) -> String:
	if row < 0 or row >= map_lines.size():
		return "."
	var line: String = map_lines[row]
	if col < 0 or col >= line.length():
		return "."
	return line.substr(col, 1)


func cell_center(col: int, row: int) -> Vector2:
	return Vector2((float(col) + 0.5) * float(TILE), (float(row) + 0.5) * float(TILE))


func is_secret() -> bool:
	return door_number == 17


func stage_label() -> String:
	if is_secret():
		return "SECRET"
	return "DOOR %d-%d" % [door_number, stage_number]
