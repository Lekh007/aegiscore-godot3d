class_name AudioSynth
extends Node

## Lightweight procedural AudioStreamGenerator sci-fi SFX synthesizer with mute toggle.
## Features layered plasma shots, ascending pentatonic kill/crit combo pops,
## resonant harmonic upgrade chords, and modulated Boss sub-bass pulses.
## Designed for ultra-low CPU usage on budget Android devices (22.05 kHz, zero hot-loop allocs)
## with 100% safe headless execution and zero leaked audio objects.

const DefenseEngineScript := preload("res://scripts/defense_engine.gd")

const MIX_RATE := 22050.0
const MAX_VOICES := 12
const PENTATONIC_RATIOS: Array[float] = [
	1.0,
	1.12246,
	1.25992,
	1.49831,
	1.68179,
	2.0,
	2.24492,
	2.51984,
]
const SHOT_DETUNE: Array[float] = [1.0, 1.045, 0.965, 1.02]

var muted: bool = false
var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _headless: bool = false

# Ascending combo & subtle pitch-variation state
var _kill_combo: int = 0
var _kill_combo_timer: float = 0.0
var _shot_alt: int = 0

# Voice pool (SoA - zero runtime allocations)
var _v_active := PackedByteArray()
var _v_phase := PackedFloat32Array()
var _v_f0 := PackedFloat32Array()
var _v_f1 := PackedFloat32Array()
var _v_age := PackedFloat32Array()
var _v_dur := PackedFloat32Array()
var _v_vol := PackedFloat32Array()
var _v_delay := PackedFloat32Array()
var _v_attack := PackedFloat32Array()
var _v_mod_rate := PackedFloat32Array()
var _v_mod_depth := PackedFloat32Array()
var _v_wave := PackedInt32Array() # 0=sine, 1=soft-square, 2=triangle, 3=noise
var _voice_cursor: int = 0
var _noise_state: int = 0x12345678


func _ready() -> void:
	_v_active.resize(MAX_VOICES)
	_v_phase.resize(MAX_VOICES)
	_v_f0.resize(MAX_VOICES)
	_v_f1.resize(MAX_VOICES)
	_v_age.resize(MAX_VOICES)
	_v_dur.resize(MAX_VOICES)
	_v_vol.resize(MAX_VOICES)
	_v_delay.resize(MAX_VOICES)
	_v_attack.resize(MAX_VOICES)
	_v_mod_rate.resize(MAX_VOICES)
	_v_mod_depth.resize(MAX_VOICES)
	_v_wave.resize(MAX_VOICES)

	_headless = (DisplayServer.get_name() == "headless")
	if _headless:
		return

	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 0.08

	_player = AudioStreamPlayer.new()
	_player.name = "PulseSFXPlayer"
	_player.stream = gen
	_player.volume_db = -6.0
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func _exit_tree() -> void:
	for i in MAX_VOICES:
		_v_active[i] = 0
	_playback = null
	if is_instance_valid(_player):
		_player.stop()
		_player.stream = null
	_player = null


func set_muted(is_muted: bool) -> void:
	muted = is_muted
	if muted:
		for i in MAX_VOICES:
			_v_active[i] = 0
		_kill_combo = 0
		_kill_combo_timer = 0.0


func play_event(event_id: int) -> void:
	if muted or _headless:
		return
	match event_id:
		DefenseEngineScript.SFX_PULSE_SHOT:
			var detune: float = SHOT_DETUNE[_shot_alt % SHOT_DETUNE.size()]
			_shot_alt = (_shot_alt + 1) % SHOT_DETUNE.size()
			# Crisp sci-fi plasma chirp + brief harmonic transient
			_trigger_voice(940.0 * detune, 230.0 * detune, 0.052, 0.13, 2, 0.0, 0.002)
			_trigger_voice(2080.0 * detune, 740.0 * detune, 0.024, 0.06, 0, 0.0, 0.001)

		DefenseEngineScript.SFX_CRIT_HIT:
			var ratio: float = PENTATONIC_RATIOS[_kill_combo]
			_kill_combo = mini(_kill_combo + 1, PENTATONIC_RATIOS.size() - 1)
			_kill_combo_timer = 0.85
			# Ascending pentatonic crystal crit pop + shimmering fifth
			_trigger_voice(659.25 * ratio, 987.77 * ratio, 0.072, 0.14, 0, 0.0, 0.002)
			_trigger_voice(987.77 * ratio, 1479.98 * ratio, 0.058, 0.08, 0, 0.012, 0.002)

		DefenseEngineScript.SFX_ENEMY_KILL:
			var ratio: float = PENTATONIC_RATIOS[_kill_combo]
			_kill_combo = mini(_kill_combo + 1, PENTATONIC_RATIOS.size() - 1)
			_kill_combo_timer = 0.85
			# Punchy sub pop + ascending pentatonic harmonic bell
			_trigger_voice(250.0, 68.0, 0.088, 0.18, 2, 0.0, 0.002)
			_trigger_voice(523.25 * ratio, 659.25 * ratio, 0.095, 0.12, 0, 0.008, 0.003)

		DefenseEngineScript.SFX_CORE_HIT:
			# Shield impact thud + brief energy crackle
			_trigger_voice(155.0, 48.0, 0.140, 0.26, 1, 0.0, 0.002)
			_trigger_voice(420.0, 120.0, 0.050, 0.09, 3, 0.0, 0.001)

		DefenseEngineScript.SFX_WAVE_CLEAR:
			# Warm uplifting 2-step sci-fi fanfare
			_trigger_voice(523.25, 659.25, 0.150, 0.15, 0, 0.0, 0.005)
			_trigger_voice(783.99, 1046.50, 0.190, 0.14, 0, 0.055, 0.006)

		DefenseEngineScript.SFX_BOSS_SPAWN:
			# Deep resonant pulsing Boss horn (14Hz amplitude pulse + dark fifth drone)
			_trigger_voice(94.0, 58.0, 0.440, 0.25, 1, 0.0, 0.015, 14.0, 0.42)
			_trigger_voice(141.0, 87.0, 0.400, 0.14, 2, 0.035, 0.015, 14.0, 0.34)
			_trigger_voice(47.0, 42.0, 0.460, 0.16, 0, 0.0, 0.020, 7.0, 0.25)

		DefenseEngineScript.SFX_FREE_UPGRADE:
			# Sparkling 3-note ascending shimmer
			_trigger_voice(659.25, 659.25, 0.140, 0.12, 0, 0.0, 0.004)
			_trigger_voice(987.77, 987.77, 0.150, 0.11, 0, 0.038, 0.004)
			_trigger_voice(1318.51, 1567.98, 0.170, 0.10, 0, 0.076, 0.004)

		DefenseEngineScript.SFX_UPGRADE_BUY:
			# Resonant 3-voice harmonic sci-fi upgrade chord (C5 + G5 + E6 shimmer)
			_trigger_voice(523.25, 523.25, 0.210, 0.14, 0, 0.0, 0.004, 6.0, 0.10)
			_trigger_voice(783.99, 783.99, 0.195, 0.11, 2, 0.028, 0.004, 6.0, 0.08)
			_trigger_voice(1046.50, 1318.51, 0.180, 0.09, 0, 0.056, 0.005)

		DefenseEngineScript.SFX_GAME_OVER:
			# Smooth power-down descent
			_trigger_voice(280.0, 52.0, 0.380, 0.24, 2, 0.0, 0.006)
			_trigger_voice(185.0, 40.0, 0.420, 0.18, 0, 0.040, 0.008)


func _trigger_voice(
	f0: float,
	f1: float,
	dur: float,
	vol: float,
	wave: int,
	delay: float = 0.0,
	attack: float = 0.003,
	mod_rate: float = 0.0,
	mod_depth: float = 0.0
) -> void:
	var slot := _voice_cursor
	_voice_cursor = (_voice_cursor + 1) % MAX_VOICES
	_v_active[slot] = 1
	_v_phase[slot] = 0.0
	_v_f0[slot] = f0
	_v_f1[slot] = f1
	_v_age[slot] = 0.0
	_v_dur[slot] = maxf(0.01, dur)
	_v_vol[slot] = vol
	_v_delay[slot] = maxf(0.0, delay)
	_v_attack[slot] = maxf(0.001, attack)
	_v_mod_rate[slot] = mod_rate
	_v_mod_depth[slot] = mod_depth
	_v_wave[slot] = wave


func _process(delta: float) -> void:
	if _kill_combo_timer > 0.0:
		_kill_combo_timer = maxf(0.0, _kill_combo_timer - delta)
		if _kill_combo_timer <= 0.0:
			_kill_combo = 0

	if _headless or _playback == null:
		return
	var frames := _playback.get_frames_available()
	if frames <= 0:
		return

	if muted:
		for _f in frames:
			_playback.push_frame(Vector2.ZERO)
		return

	var has_active := false
	for v in MAX_VOICES:
		if _v_active[v] == 1:
			has_active = true
			break

	if not has_active:
		for _f in frames:
			_playback.push_frame(Vector2.ZERO)
		return

	var inv_sr := 1.0 / MIX_RATE
	for _f in frames:
		var sample := 0.0
		for v in MAX_VOICES:
			if _v_active[v] == 0:
				continue
			var dly := _v_delay[v]
			if dly > 0.0:
				_v_delay[v] = dly - inv_sr
				continue
			var age := _v_age[v]
			var dur := _v_dur[v]
			if age >= dur:
				_v_active[v] = 0
				continue
			var t := age / dur
			var atk := minf(1.0, age / _v_attack[v])
			var env := atk * (1.0 - t) * (1.0 - t)
			var mr := _v_mod_rate[v]
			if mr > 0.0:
				env *= 1.0 - _v_mod_depth[v] * (0.5 - 0.5 * sin(age * mr * TAU))
			var freq := lerpf(_v_f0[v], _v_f1[v], t)
			var ph := fmod(_v_phase[v] + freq * inv_sr, 1.0)
			_v_phase[v] = ph
			_v_age[v] = age + inv_sr

			var w := 0.0
			match _v_wave[v]:
				0:
					w = sin(ph * TAU)
				1:
					w = 0.65 if ph < 0.5 else -0.65
				2:
					w = 4.0 * absf(ph - 0.5) - 1.0
				_:
					_noise_state = (_noise_state * 1664525 + 1013904223) & 0x7FFFFFFF
					w = (float(_noise_state) / 1073741824.0) - 1.0
			sample += w * env * _v_vol[v]

		# Soft harmonic saturation limiter for warm, clip-free phone speaker mix
		sample = clampf(sample / (1.0 + absf(sample) * 0.45), -0.88, 0.88)
		_playback.push_frame(Vector2(sample, sample))
