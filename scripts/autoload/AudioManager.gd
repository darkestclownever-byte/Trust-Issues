extends Node
## All audio is synthesized here at boot into AudioStreamWAV buffers.
## No audio files, no buses config, no external assets.
##   jump  = short square blip rising in pitch
##   death = descending sawtooth + noise burst
##   door  = two-note chime, key = little arpeggio
##   ambient = very quiet looping low drone (55/110/165 Hz, seamless loop)

const SAMPLE_RATE := 22050
const PLAYER_COUNT := 10

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _music_player: AudioStreamPlayer
var _next_player: int = 0

var music_volume: float = 0.7
var sfx_volume: float = 0.9


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if has_node("/root/SaveManager"):
		music_volume = SaveManager.music_volume
		sfx_volume = SaveManager.sfx_volume
	for i in PLAYER_COUNT:
		var p := AudioStreamPlayer.new()
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_players.append(p)
	_music_player = AudioStreamPlayer.new()
	_music_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_music_player)

	_streams["jump"] = _make_tone(280.0, 660.0, 0.12, "square", 0.35)
	_streams["spring"] = _make_tone(180.0, 920.0, 0.22, "square", 0.35)
	_streams["death"] = _make_tone(620.0, 70.0, 0.30, "saw", 0.55, 0.45)
	_streams["explosion"] = _make_tone(240.0, 40.0, 0.45, "noise", 0.8)
	_streams["door"] = _make_melody([659.0, 988.0], 0.09, "sine", 0.5)
	_streams["key"] = _make_melody([523.0, 659.0, 784.0, 1047.0], 0.07, "square", 0.32)
	_streams["coin"] = _make_tone(880.0, 1420.0, 0.09, "square", 0.3)
	_streams["click"] = _make_tone(760.0, 760.0, 0.045, "square", 0.3)
	_streams["land"] = _make_tone(140.0, 65.0, 0.07, "sine", 0.4)
	_streams["trap_fire"] = _make_tone(210.0, 90.0, 0.09, "saw", 0.4)
	_streams["reverse"] = _make_melody([440.0, 330.0, 440.0], 0.07, "square", 0.32)
	_streams["flip"] = _make_tone(300.0, 900.0, 0.18, "sine", 0.4)
	_streams["teleport"] = _make_tone(1200.0, 200.0, 0.12, "saw", 0.35)
	_streams["win"] = _make_melody([523.0, 659.0, 784.0, 1047.0, 1319.0], 0.10, "square", 0.35)
	_streams["lose"] = _make_melody([392.0, 330.0, 262.0, 196.0], 0.12, "saw", 0.3)
	_streams["skip"] = _make_melody([784.0, 523.0], 0.09, "sine", 0.4)

	_music_player.stream = _make_drone()
	set_music_volume(music_volume)
	set_sfx_volume(sfx_volume)
	_music_player.play()


func set_music_volume(v: float) -> void:
	music_volume = clampf(v, 0.0, 1.0)
	if _music_player:
		_music_player.volume_db = _to_db(music_volume * 0.45)


func set_sfx_volume(v: float) -> void:
	sfx_volume = clampf(v, 0.0, 1.0)


func _to_db(v: float) -> float:
	if v <= 0.01:
		return -60.0
	return linear_to_db(clampf(v, 0.01, 1.0))


func play_sfx(sound_name: String) -> void:
	if not _streams.has(sound_name):
		return
	var p := _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.stop()
	p.stream = _streams[sound_name] as AudioStream
	p.volume_db = _to_db(sfx_volume)
	p.pitch_scale = 1.0
	p.play()


# ------------------------------------------------------------- synthesis
func _wave_value(wave: String, phase_cycles: float, noise_state: Array) -> float:
	var frac: float = phase_cycles - floorf(phase_cycles)
	match wave:
		"square":
			return 1.0 if frac < 0.5 else -1.0
		"saw":
			return 2.0 * frac - 1.0
		"sine":
			return sin(TAU * phase_cycles)
		"noise":
			var n := float(noise_state[0]) * 0.5 + 0.5
			# cheap deterministic pseudo-noise from a hashed phase
			var h := sin(phase_cycles * 127.1 + float(noise_state[1]) * 311.7) * 43758.5453
			noise_state[1] = float(noise_state[1]) + 1.0
			return lerpf(n - 0.5, h - floor(h) - 0.5, 0.7) * 2.0
	return 0.0


func _make_tone(freq_from: float, freq_to: float, dur: float, wave: String, vol: float, noise_mix: float = 0.0) -> AudioStreamWAV:
	var frames := maxi(1, int(float(SAMPLE_RATE) * dur))
	var data := PackedByteArray()
	data.resize(frames)
	var phase := 0.0
	var noise_state: Array = [0.0, 0.0]
	for i in frames:
		var t := float(i) / float(maxi(1, frames - 1))
		var freq := lerpf(freq_from, freq_to, t)
		phase += freq / float(SAMPLE_RATE)
		var s := _wave_value(wave, phase, noise_state)
		if noise_mix > 0.0:
			var n := _wave_value("noise", phase * 1.7, noise_state)
			s = lerpf(s, n, noise_mix)
		var env: float = minf(1.0, t * 30.0) * float(pow(1.0 - t, 1.4))
		data[i] = int(clampf(128.0 + s * vol * env * 126.0, 0.0, 255.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_8_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = data
	return stream


func _make_melody(notes: Array, dur_each: float, wave: String, vol: float) -> AudioStreamWAV:
	var note_frames := maxi(1, int(float(SAMPLE_RATE) * dur_each))
	var frames := note_frames * notes.size()
	var data := PackedByteArray()
	data.resize(frames)
	var phase := 0.0
	var noise_state: Array = [0.0, 0.0]
	for i in frames:
		var idx := mini(notes.size() - 1, i / note_frames)
		var local := float(i - idx * note_frames) / float(maxi(1, note_frames - 1))
		var freq := float(notes[idx])
		phase += freq / float(SAMPLE_RATE)
		var s := _wave_value(wave, phase, noise_state)
		var env: float = minf(1.0, local * 18.0) * float(pow(1.0 - local, 1.1))
		data[i] = int(clampf(128.0 + s * vol * env * 126.0, 0.0, 255.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_8_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = data
	return stream


func _make_drone() -> AudioStreamWAV:
	var dur := 4.0
	var frames := int(float(SAMPLE_RATE) * dur)
	var data := PackedByteArray()
	data.resize(frames)
	for i in frames:
		var t := float(i) / float(SAMPLE_RATE)
		var s := sin(TAU * 55.0 * t) + 0.6 * sin(TAU * 110.0 * t) + 0.35 * sin(TAU * 165.0 * t)
		var trem := 0.85 + 0.15 * sin(TAU * 0.25 * t)
		data[i] = int(clampf(128.0 + s * 0.14 * trem * 126.0, 0.0, 255.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_8_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = frames
	return stream
