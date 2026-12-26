class_name AudioSynth
extends Node

## Zero-asset procedural sound effects & looping engine synthesizer using tiny
## in-memory 16-bit PCM AudioStreamWAV buffers. Keeps APK size minimal and RAM tiny.

const MIX_RATE: int = 22050

var _engine_player: AudioStreamPlayer
var _sfx_player: AudioStreamPlayer
var _beep_low: AudioStreamWAV
var _beep_go: AudioStreamWAV
var _boost_sfx: AudioStreamWAV
var _lap_sfx: AudioStreamWAV
var _finish_sfx: AudioStreamWAV
var muted: bool = false


func _ready() -> void:
	_engine_player = AudioStreamPlayer.new()
	_engine_player.stream = _make_engine_loop()
	_engine_player.volume_db = -14.0
	add_child(_engine_player)

	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.volume_db = -6.0
	add_child(_sfx_player)

	_beep_low = _make_tone(440.0, 0.14, 0.45, 0.0)
	_beep_go = _make_chord([523.25, 659.25, 783.99], 0.34, 0.36)
	_boost_sfx = _make_sweep(220.0, 880.0, 0.30, 0.32, true)
	_lap_sfx = _make_arpeggio([587.33, 880.0], 0.11, 0.35)
	_finish_sfx = _make_arpeggio([523.25, 659.25, 783.99, 1046.5], 0.12, 0.38)


func set_muted(value: bool) -> void:
	muted = value
	if muted:
		_engine_player.stop()


func update_engine(active: bool, speed_ratio: float, boosting: bool) -> void:
	if muted or not active:
		if _engine_player.playing:
			_engine_player.stop()
		return
	if not _engine_player.playing:
		_engine_player.play()
	var target_pitch: float = 0.72 + clampf(speed_ratio, 0.0, 1.35) * 1.15
	if boosting:
		target_pitch += 0.25
	_engine_player.pitch_scale = lerpf(_engine_player.pitch_scale, target_pitch, 0.18)
	_engine_player.volume_db = lerpf(-18.0, -10.0, clampf(speed_ratio, 0.0, 1.0))


func play_countdown_beep(is_go: bool) -> void:
	if muted:
		return
	_sfx_player.stream = _beep_go if is_go else _beep_low
	_sfx_player.play()


func play_boost() -> void:
	if muted:
		return
	_sfx_player.stream = _boost_sfx
	_sfx_player.play()


func play_lap() -> void:
	if muted:
		return
	_sfx_player.stream = _lap_sfx
	_sfx_player.play()


func play_finish() -> void:
	if muted:
		return
	_sfx_player.stream = _finish_sfx
	_sfx_player.play()


func _make_engine_loop() -> AudioStreamWAV:
	# Clean single-cycle-multiple warm saw+triangle synth loop.
	var samples: int = 1102 # ~0.05s at 22050Hz (exact ~110Hz harmonic fundamental)
	var data: PackedByteArray = PackedByteArray()
	data.resize(samples * 2)
	for i in samples:
		var t: float = float(i) / float(samples)
		var ph1: float = fmod(t * 5.0, 1.0)
		var ph2: float = fmod(t * 10.0, 1.0)
		var saw: float = (ph1 * 2.0 - 1.0) * 0.55 + (ph2 * 2.0 - 1.0) * 0.20
		var sub: float = sin(t * TAU * 5.0) * 0.40
		var v: float = clampf((saw + sub) * 0.45, -1.0, 1.0)
		_write_s16(data, i, v)

	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples
	wav.data = data
	return wav


func _make_tone(freq: float, dur: float, amp: float, noise_mix: float) -> AudioStreamWAV:
	var n: int = int(dur * MIX_RATE)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t: float = float(i) / float(MIX_RATE)
		var env: float = minf(1.0, t / 0.01) * maxf(0.0, 1.0 - t / dur)
		var s: float = sin(TAU * freq * t) * (1.0 - noise_mix) + randf_range(-1.0, 1.0) * noise_mix
		_write_s16(data, i, s * env * amp)
	return _wrap_wav(data)


func _make_chord(freqs: Array[float], dur: float, amp: float) -> AudioStreamWAV:
	var n: int = int(dur * MIX_RATE)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	var inv: float = 1.0 / float(freqs.size())
	for i in n:
		var t: float = float(i) / float(MIX_RATE)
		var env: float = minf(1.0, t / 0.015) * pow(maxf(0.0, 1.0 - t / dur), 1.4)
		var s: float = 0.0
		for f in freqs:
			s += sin(TAU * f * t) * inv
		_write_s16(data, i, s * env * amp)
	return _wrap_wav(data)


func _make_sweep(f0: float, f1: float, dur: float, amp: float, with_noise: bool) -> AudioStreamWAV:
	var n: int = int(dur * MIX_RATE)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	var phase: float = 0.0
	for i in n:
		var u: float = float(i) / float(n)
		var freq: float = lerpf(f0, f1, u)
		phase += TAU * freq / float(MIX_RATE)
		var env: float = sin(u * PI)
		var s: float = sin(phase) * 0.65
		if with_noise:
			s += randf_range(-0.35, 0.35)
		_write_s16(data, i, s * env * amp)
	return _wrap_wav(data)


func _make_arpeggio(freqs: Array[float], note_dur: float, amp: float) -> AudioStreamWAV:
	var per: int = int(note_dur * MIX_RATE)
	var total: int = per * freqs.size()
	var data: PackedByteArray = PackedByteArray()
	data.resize(total * 2)
	for k in freqs.size():
		var f: float = freqs[k]
		for j in per:
			var t: float = float(j) / float(MIX_RATE)
			var env: float = minf(1.0, t / 0.008) * maxf(0.0, 1.0 - t / note_dur)
			var s: float = sin(TAU * f * t)
			_write_s16(data, k * per + j, s * env * amp)
	return _wrap_wav(data)


func _write_s16(buf: PackedByteArray, idx: int, sample: float) -> void:
	var v: int = int(clampf(sample, -1.0, 1.0) * 32767.0)
	buf.encode_s16(idx * 2, v)


func _wrap_wav(data: PackedByteArray) -> AudioStreamWAV:
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	return wav
