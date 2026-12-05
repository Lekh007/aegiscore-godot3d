class_name AudioSynth
extends Node

## Lightweight procedural AudioStreamGenerator pulse SFX synthesizer with mute toggle.
## Designed for ultra-low CPU usage on budget Android devices (22.05 kHz mono-mixed stereo).

const DefenseEngineScript := preload("res://scripts/defense_engine.gd")

const MIX_RATE := 22050.0
const MAX_VOICES := 8

var muted: bool = false
var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _headless: bool = false

# Voice pool (SoA - zero runtime allocations)
var _v_active := PackedByteArray()
var _v_phase := PackedFloat32Array()
var _v_f0 := PackedFloat32Array()
var _v_f1 := PackedFloat32Array()
var _v_age := PackedFloat32Array()
var _v_dur := PackedFloat32Array()
var _v_vol := PackedFloat32Array()
var _v_wave := PackedInt32Array() # 0=sine, 1=square, 2=triangle, 3=noise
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


func set_muted(is_muted: bool) -> void:
	muted = is_muted
	if muted:
		for i in MAX_VOICES:
			_v_active[i] = 0


func play_event(event_id: int) -> void:
	if muted or _headless:
		return
	match event_id:
		DefenseEngineScript.SFX_PULSE_SHOT:
			_trigger_voice(820.0, 260.0, 0.055, 0.16, 1)
		DefenseEngineScript.SFX_CRIT_HIT:
			_trigger_voice(1280.0, 1840.0, 0.070, 0.18, 0)
		DefenseEngineScript.SFX_ENEMY_KILL:
			_trigger_voice(340.0, 88.0, 0.095, 0.22, 2)
		DefenseEngineScript.SFX_CORE_HIT:
			_trigger_voice(145.0, 52.0, 0.130, 0.28, 1)
		DefenseEngineScript.SFX_WAVE_CLEAR:
			_trigger_voice(523.0, 784.0, 0.160, 0.22, 0)
		DefenseEngineScript.SFX_BOSS_SPAWN:
			_trigger_voice(118.0, 68.0, 0.280, 0.30, 1)
		DefenseEngineScript.SFX_FREE_UPGRADE:
			_trigger_voice(880.0, 1320.0, 0.120, 0.20, 0)
		DefenseEngineScript.SFX_UPGRADE_BUY:
			_trigger_voice(640.0, 960.0, 0.048, 0.18, 0)
		DefenseEngineScript.SFX_GAME_OVER:
			_trigger_voice(260.0, 48.0, 0.360, 0.32, 2)


func _trigger_voice(f0: float, f1: float, dur: float, vol: float, wave: int) -> void:
	var slot := _voice_cursor
	_voice_cursor = (_voice_cursor + 1) % MAX_VOICES
	_v_active[slot] = 1
	_v_phase[slot] = 0.0
	_v_f0[slot] = f0
	_v_f1[slot] = f1
	_v_age[slot] = 0.0
	_v_dur[slot] = maxf(0.01, dur)
	_v_vol[slot] = vol
	_v_wave[slot] = wave


func _process(_delta: float) -> void:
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
			var age := _v_age[v]
			var dur := _v_dur[v]
			if age >= dur:
				_v_active[v] = 0
				continue
			var t := age / dur
			var env := (1.0 - t) * (1.0 - t)
			var freq := lerpf(_v_f0[v], _v_f1[v], t)
			var ph := fmod(_v_phase[v] + freq * inv_sr, 1.0)
			_v_phase[v] = ph
			_v_age[v] = age + inv_sr

			var w := 0.0
			match _v_wave[v]:
				0:
					w = sin(ph * TAU)
				1:
					w = 0.7 if ph < 0.5 else -0.7
				2:
					w = 4.0 * absf(ph - 0.5) - 1.0
				_:
					_noise_state = (_noise_state * 1664525 + 1013904223) & 0x7FFFFFFF
					w = (float(_noise_state) / 1073741824.0) - 1.0
			sample += w * env * _v_vol[v]

		sample = clampf(sample, -0.85, 0.85)
		_playback.push_frame(Vector2(sample, sample))
