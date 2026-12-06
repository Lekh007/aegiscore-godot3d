extends Node

## Main controller for AegisCore 3D (Godot 4.7.2).
## Phone-first (480x854) zero-jargon 3D orbital console:
## - 1-Tap Zero-Text Title Overlay over live animated 3D Orbital Arena
## - Single-row transparent floating Top HUD (50px tall, DisplayServer safe-area aware)
## - Ultra-compact 1-Thumb Icon Upgrade Dock (158px tall -> >= 74.7% live 3D arena)
## - Crisp 2D Canvas Overlay: parabolic golden cash orbs with comet tails,
##   fanned dark-ink outlined comic combat pops, high-contrast enemy HP bars,
##   and pure-icon animated white+gold gloved pointing hand idle upgrade cue.

const DefenseEngineScript := preload("res://scripts/defense_engine.gd")
const AegisRenderer3DScript := preload("res://scripts/aegis_renderer_3d.gd")
const AudioSynthScript := preload("res://scripts/audio_synth.gd")
const AccountManagerScript := preload("res://scripts/account_manager.gd")
const AccountModalScript := preload("res://scripts/account_modal.gd")
const AppUpdateCheckerScript := preload("res://scripts/app_update_checker.gd")

const QUALITY_NAMES: Array[String] = ["Low", "Med", "High"]
const CATEGORY_IDS: Array[String] = ["offense", "defense", "utility", "workshop"]
const TOP_HUD_HEIGHT := 50.0
const BOT_HUD_HEIGHT := 156.0
const HUD_MARGIN_Y := 4.0
const HUD_MARGIN_X := 6.0
const AUTOSAVE_INTERVAL_SEC := 30.0

const STATE_TITLE := 0
const STATE_PLAYING := 1
const STATE_GAMEOVER := 2

var engine: DefenseEngineScript
var renderer_3d: AegisRenderer3DScript
var audio_synth: AudioSynthScript
var account_manager: AccountManagerScript
var update_checker: AppUpdateCheckerScript

# Game & HUD State
var _state: int = STATE_TITLE
var current_tab: String = "offense"
var _hud_refresh_accum: float = 0.0
var _autosave_accum: float = 0.0
var _ema_frame_ms: float = 16.67
var _last_sim_ms: float = 0.0
var _show_perf_pill: bool = false
var _pending_offline_report: Dictionary = {}
var _ui_anim_time: float = 0.0
var _local_play_time: float = 0.0
var _local_run_upgrades: int = 0
var _last_coin_arc_seq: int = 0
var _cash_pill_pop: float = 0.0

# Safe-area insets (viewport units)
var _safe_top: float = 0.0
var _safe_bottom: float = 0.0
var _safe_left: float = 0.0
var _safe_right: float = 0.0

# Core UI Nodes
var _ui_layer: CanvasLayer
var _ui_root: Control
var _overlay_2d: CombatOverlay2D

# Title Overlay
var _title_root: Control
var _btn_play: Button
var _btn_title_account: AccountModalScript.AccountAvatarPill
var _btn_title_sound: Button
var _title_sound_icon: VectorIcon
var _btn_title_settings: Button
var _title_update_banner: AppUpdateCheckerScript.UpdateBanner

# Playing Top HUD (Single-Row Transparent Floating Bar <= 50px)
var _top_panel: PanelContainer
var _wave_pill: PanelContainer
var _wave_crown_icon: VectorIcon
var _lbl_wave: Label
var _hp_wrap: PanelContainer
var _hp_bar: ProgressBar
var _lbl_hp: Label
var _cash_pill: PanelContainer
var _lbl_cash: Label
var _btn_speed: Button
var _btn_workshop: Button
var _workshop_dot: ColorRect
var _btn_settings: Button

# Optional Perf Telemetry Pill (STRICTLY OFF by default)
var _perf_pill: PanelContainer
var _lbl_bench: Label

# Playing Bottom 1-Thumb Icon Upgrade Dock (<= 158px)
var _bot_panel: PanelContainer
var _tab_buttons: Dictionary = {}
var _tab_accent_bars: Dictionary = {}
var _card_scroll: ScrollContainer
var _card_hbox: HBoxContainer
var _upgrade_cards: Array[Dictionary] = []

# Modals (Settings/Pause, Workshop Meta, GameOver, Offline Earnings, Account)
var _modal_backdrop: ColorRect
var _settings_modal: PanelContainer
var _btn_set_account: Button
var _btn_set_sfx: Button
var _btn_set_quality: Button
var _btn_set_oled: Button
var _btn_set_perf: Button
var _btn_set_offline: Button
var _btn_set_updates: Button

var _account_modal: AccountModalScript

var _workshop_modal: PanelContainer
var _lbl_ws_coins: Label
var _lbl_ws_best: Label
var _ws_list_vbox: VBoxContainer
var _ws_modal_rows: Array[Dictionary] = []

var _gameover_panel: PanelContainer
var _lbl_gameover_stats: Label

var _offline_panel: PanelContainer
var _lbl_offline_title: Label
var _lbl_offline_body: Label


# =============================================================================
# CRISP PURE-VECTOR ICON CONTROL (Zero font/emoji tofu risk on any OS)
# =============================================================================
class VectorIcon extends Control:
	var icon_id: String = "damage"
	var icon_color: Color = Color(0.24, 0.94, 1.0)
	var accent_color: Color = Color(1.0, 0.86, 0.28)
	var pulse_phase: float = 0.0

	func setup(id: String, col: Color, acc: Color = Color(1.0, 0.86, 0.28), min_sz: Vector2 = Vector2(22, 22)) -> void:
		icon_id = id
		icon_color = col
		accent_color = acc
		custom_minimum_size = min_sz
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		queue_redraw()

	func _draw() -> void:
		var s := size
		var c := s * 0.5
		var r := minf(s.x, s.y) * 0.44
		var col := icon_color
		var acc := accent_color
		var dark := Color(0.03, 0.06, 0.12, 0.92)

		match icon_id:
			"title_crest":
				var outer := _hex_pts(c, r * 1.05, -PI * 0.5)
				var inner := _hex_pts(c, r * 0.72, -PI * 0.5)
				draw_colored_polygon(outer, Color(0.04, 0.12, 0.24, 0.82))
				_draw_closed_poly(outer, col, 3.0)
				_draw_closed_poly(inner, Color(col.r, col.g, col.b, 0.55), 1.8)
				var dia := PackedVector2Array([
					c + Vector2(0, -r * 0.42),
					c + Vector2(r * 0.34, 0),
					c + Vector2(0, r * 0.42),
					c + Vector2(-r * 0.34, 0),
				])
				draw_colored_polygon(dia, acc)
				_draw_closed_poly(dia, Color(1, 1, 1, 0.85), 1.5)
				draw_circle(c, r * 0.13, Color(1.0, 0.98, 0.88))
				draw_arc(c, r * 1.18, -0.55, 0.55, 16, Color(acc.r, acc.g, acc.b, 0.7), 2.2, true)
				draw_arc(c, r * 1.18, PI - 0.55, PI + 0.55, 16, Color(acc.r, acc.g, acc.b, 0.7), 2.2, true)
			"play":
				var tri := PackedVector2Array([
					c + Vector2(-r * 0.42, -r * 0.62),
					c + Vector2(r * 0.72, 0.0),
					c + Vector2(-r * 0.42, r * 0.62),
				])
				draw_colored_polygon(tri, col)
				_draw_closed_poly(tri, Color(1, 1, 1, 0.55), 1.2)
			"sound_on":
				var body := PackedVector2Array([
					c + Vector2(-r * 0.72, -r * 0.28),
					c + Vector2(-r * 0.28, -r * 0.28),
					c + Vector2(r * 0.16, -r * 0.66),
					c + Vector2(r * 0.16, r * 0.66),
					c + Vector2(-r * 0.28, r * 0.28),
					c + Vector2(-r * 0.72, r * 0.28),
				])
				draw_colored_polygon(body, col)
				draw_arc(c + Vector2(r * 0.18, 0.0), r * 0.36, -0.78, 0.78, 10, col, 2.0, true)
				draw_arc(c + Vector2(r * 0.18, 0.0), r * 0.66, -0.82, 0.82, 12, Color(col.r, col.g, col.b, 0.78), 2.0, true)
			"sound_off":
				var dim := Color(col.r, col.g, col.b, 0.55)
				var body2 := PackedVector2Array([
					c + Vector2(-r * 0.72, -r * 0.28),
					c + Vector2(-r * 0.28, -r * 0.28),
					c + Vector2(r * 0.16, -r * 0.66),
					c + Vector2(r * 0.16, r * 0.66),
					c + Vector2(-r * 0.28, r * 0.28),
					c + Vector2(-r * 0.72, r * 0.28),
				])
				draw_colored_polygon(body2, dim)
				draw_line(c + Vector2(-r * 0.65, -r * 0.65), c + Vector2(r * 0.75, r * 0.65), Color(1.0, 0.34, 0.40), 2.6, true)
			"settings":
				draw_arc(c, r * 0.52, 0.0, TAU, 20, col, 3.0, true)
				for k in 8:
					var ang := float(k) * TAU / 8.0
					var p0 := c + Vector2(cos(ang), sin(ang)) * (r * 0.58)
					var p1 := c + Vector2(cos(ang), sin(ang)) * (r * 0.94)
					draw_line(p0, p1, col, 3.0, true)
				draw_circle(c, r * 0.22, dark)
				draw_arc(c, r * 0.22, 0.0, TAU, 14, col, 1.4, true)
			"workshop", "coin_bonus":
				var star := _star_pts(c, r * 0.96, r * 0.44, 5)
				draw_colored_polygon(star, col)
				_draw_closed_poly(star, Color(1.0, 0.97, 0.76, 0.9), 1.4)
			"crown":
				var cr := PackedVector2Array([
					c + Vector2(-r * 0.85, r * 0.52),
					c + Vector2(-r * 0.92, -r * 0.45),
					c + Vector2(-r * 0.35, r * 0.02),
					c + Vector2(0.0, -r * 0.72),
					c + Vector2(r * 0.35, r * 0.02),
					c + Vector2(r * 0.92, -r * 0.45),
					c + Vector2(r * 0.85, r * 0.52),
				])
				draw_colored_polygon(cr, col)
				_draw_closed_poly(cr, Color(1.0, 0.96, 0.75), 1.2)
			"close":
				draw_line(c + Vector2(-r * 0.58, -r * 0.58), c + Vector2(r * 0.58, r * 0.58), col, 2.8, true)
				draw_line(c + Vector2(r * 0.58, -r * 0.58), c + Vector2(-r * 0.58, r * 0.58), col, 2.8, true)
			"tab_attack", "damage":
				# Crossed plasma blades
				draw_line(c + Vector2(-r * 0.72, r * 0.72), c + Vector2(r * 0.68, -r * 0.68), col, 3.0, true)
				draw_line(c + Vector2(r * 0.72, r * 0.72), c + Vector2(-r * 0.68, -r * 0.68), col, 3.0, true)
				draw_line(c + Vector2(-r * 0.56, r * 0.20), c + Vector2(-r * 0.20, r * 0.56), acc, 2.6, true)
				draw_line(c + Vector2(r * 0.56, r * 0.20), c + Vector2(r * 0.20, r * 0.56), acc, 2.6, true)
				draw_circle(c + Vector2(0, -r * 0.10), r * 0.16, Color(1, 1, 1, 0.9))
			"attack_speed":
				# Lightning bolt
				var bolt := PackedVector2Array([
					c + Vector2(r * 0.14, -r * 0.92),
					c + Vector2(-r * 0.52, r * 0.06),
					c + Vector2(r * 0.02, r * 0.06),
					c + Vector2(-r * 0.16, r * 0.92),
					c + Vector2(r * 0.54, -r * 0.08),
					c + Vector2(0.0, -r * 0.08),
				])
				draw_colored_polygon(bolt, col)
				_draw_closed_poly(bolt, Color(1, 1, 1, 0.65), 1.1)
			"crit_chance":
				# Target reticle
				draw_arc(c, r * 0.68, 0.0, TAU, 20, col, 2.2, true)
				draw_line(c + Vector2(-r * 0.96, 0), c + Vector2(-r * 0.36, 0), col, 2.0, true)
				draw_line(c + Vector2(r * 0.36, 0), c + Vector2(r * 0.96, 0), col, 2.0, true)
				draw_line(c + Vector2(0, -r * 0.96), c + Vector2(0, -r * 0.36), col, 2.0, true)
				draw_line(c + Vector2(0, r * 0.36), c + Vector2(0, r * 0.96), col, 2.0, true)
				draw_circle(c, r * 0.22, acc)
			"crit_factor":
				var burst := _star_pts(c, r * 0.95, r * 0.38, 8)
				draw_colored_polygon(burst, col)
				draw_circle(c, r * 0.26, Color(1, 1, 1, 0.95))
			"range":
				draw_arc(c, r * 0.88, 0.0, TAU, 24, Color(col.r, col.g, col.b, 0.55), 1.8, true)
				draw_arc(c, r * 0.52, 0.0, TAU, 20, col, 2.2, true)
				draw_circle(c, r * 0.20, acc)
			"multishot":
				# 3 fanned laser bolts
				for a_deg in [-24.0, 0.0, 24.0]:
					var rad := deg_to_rad(a_deg - 90.0)
					var dir := Vector2(cos(rad), sin(rad))
					var p0 := c - dir * (r * 0.65) + Vector2(0, r * 0.25)
					var p1 := c + dir * (r * 0.85) + Vector2(0, r * 0.10)
					draw_line(p0, p1, col, 2.8, true)
					draw_circle(p1, 2.2, acc)
			"tab_defense", "armor":
				var sh := PackedVector2Array([
					c + Vector2(0.0, -r * 0.90),
					c + Vector2(r * 0.78, -r * 0.48),
					c + Vector2(r * 0.68, r * 0.28),
					c + Vector2(0.0, r * 0.94),
					c + Vector2(-r * 0.68, r * 0.28),
					c + Vector2(-r * 0.78, -r * 0.48),
				])
				draw_colored_polygon(sh, Color(col.r, col.g, col.b, 0.28))
				_draw_closed_poly(sh, col, 2.4)
				draw_line(c + Vector2(0, -r * 0.52), c + Vector2(0, r * 0.52), acc, 2.0, true)
			"max_hp":
				# Crisp heart
				var ht := PackedVector2Array([
					c + Vector2(0.0, r * 0.86),
					c + Vector2(-r * 0.84, -r * 0.05),
					c + Vector2(-r * 0.74, -r * 0.64),
					c + Vector2(-r * 0.28, -r * 0.82),
					c + Vector2(0.0, -r * 0.44),
					c + Vector2(r * 0.28, -r * 0.82),
					c + Vector2(r * 0.74, -r * 0.64),
					c + Vector2(r * 0.84, -r * 0.05),
				])
				draw_colored_polygon(ht, col)
				_draw_closed_poly(ht, Color(1, 1, 1, 0.55), 1.1)
			"regen":
				var w := r * 0.30
				var l := r * 0.82
				draw_rect(Rect2(c.x - w, c.y - l, w * 2.0, l * 2.0), col)
				draw_rect(Rect2(c.x - l, c.y - w, l * 2.0, w * 2.0), col)
				draw_circle(c, w * 0.55, Color(1, 1, 1, 0.85))
			"knockback":
				draw_arc(c + Vector2(-r * 0.25, 0), r * 0.52, -1.05, 1.05, 14, col, 2.4, true)
				draw_arc(c + Vector2(-r * 0.25, 0), r * 0.90, -0.95, 0.95, 16, acc, 2.4, true)
				draw_line(c + Vector2(-r * 0.75, 0), c + Vector2(r * 0.15, 0), col, 2.4, true)
			"lifesteal":
				var drop := PackedVector2Array([
					c + Vector2(0, -r * 0.90),
					c + Vector2(r * 0.62, r * 0.12),
					c + Vector2(r * 0.46, r * 0.72),
					c + Vector2(0, r * 0.92),
					c + Vector2(-r * 0.46, r * 0.72),
					c + Vector2(-r * 0.62, r * 0.12),
				])
				draw_colored_polygon(drop, col)
				_draw_closed_poly(drop, acc, 1.5)
			"tab_eco", "cash_bonus":
				var dia2 := PackedVector2Array([
					c + Vector2(0, -r * 0.92),
					c + Vector2(r * 0.78, 0),
					c + Vector2(0, r * 0.92),
					c + Vector2(-r * 0.78, 0),
				])
				draw_colored_polygon(dia2, Color(col.r, col.g, col.b, 0.32))
				_draw_closed_poly(dia2, col, 2.4)
				var inner_d := PackedVector2Array([
					c + Vector2(0, -r * 0.46),
					c + Vector2(r * 0.38, 0),
					c + Vector2(0, r * 0.46),
					c + Vector2(-r * 0.38, 0),
				])
				draw_colored_polygon(inner_d, acc)
			"free_upgrade":
				# Double upward chevron + spark
				for dy in [0.22, -0.24]:
					var pts := PackedVector2Array([
						c + Vector2(-r * 0.66, r * (dy + 0.34)),
						c + Vector2(0.0, r * (dy - 0.32)),
						c + Vector2(r * 0.66, r * (dy + 0.34)),
					])
					draw_polyline(pts, col if dy > 0.0 else acc, 2.8, true)
			_:
				draw_circle(c, r * 0.65, col)

	func _hex_pts(c: Vector2, rad: float, start_ang: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		for i in 6:
			var a := start_ang + float(i) * TAU / 6.0
			pts.append(c + Vector2(cos(a), sin(a)) * rad)
		return pts

	func _star_pts(c: Vector2, r_out: float, r_in: float, spikes: int) -> PackedVector2Array:
		var pts := PackedVector2Array()
		for i in spikes * 2:
			var rad := r_out if (i % 2 == 0) else r_in
			var a := -PI * 0.5 + float(i) * PI / float(spikes)
			pts.append(c + Vector2(cos(a), sin(a)) * rad)
		return pts

	func _draw_closed_poly(pts: PackedVector2Array, col: Color, width: float) -> void:
		if pts.size() < 2:
			return
		var closed := PackedVector2Array(pts)
		closed.append(pts[0])
		draw_polyline(closed, col, width, true)


# =============================================================================
# CRISP 2D CANVAS OVERLAY (Orbs, Comic Pops, Enemy HP Bars, Ghost Hand)
# =============================================================================
class CombatOverlay2D extends Control:
	const ORB_POOL_SIZE := 44
	const SPARK_POOL_SIZE := 36
	const POP_POOL_SIZE := 28

	var host: Node
	var active_playing: bool = false
	var idle_cue_active: bool = false
	var idle_cue_alpha: float = 0.0
	var idle_cue_time: float = 0.0
	var idle_cue_target: Vector2 = Vector2(82.0, 818.0)
	var cash_target_pos: Vector2 = Vector2(228.0, 29.0)
	var arena_top_y: float = 56.0
	var arena_bot_y: float = 690.0

	# Pre-allocated Parabolic Gold Orbs
	var _orb_active := PackedByteArray()
	var _orb_t := PackedFloat32Array()
	var _orb_dur := PackedFloat32Array()
	var _orb_p0: Array[Vector2] = []
	var _orb_p1: Array[Vector2] = []
	var _orb_size := PackedFloat32Array()
	var _orb_cursor: int = 0
	var active_orb_count: int = 0

	# Pre-allocated Arrival Sparkles at Cash Pill
	var _sp_active := PackedByteArray()
	var _sp_age := PackedFloat32Array()
	var _sp_life := PackedFloat32Array()
	var _sp_pos: Array[Vector2] = []
	var _sp_vel: Array[Vector2] = []
	var _sp_cursor: int = 0

	# Pre-allocated Fanned Bold Comic Numbers
	var _pop_active := PackedByteArray()
	var _pop_text: Array[String] = []
	var _pop_pos: Array[Vector2] = []
	var _pop_vel: Array[Vector2] = []
	var _pop_age := PackedFloat32Array()
	var _pop_life := PackedFloat32Array()
	var _pop_color: Array[Color] = []
	var _pop_size := PackedInt32Array()
	var _pop_cursor: int = 0
	var _fan_side: int = 1
	var _rng := RandomNumberGenerator.new()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rng.seed = 0xC014A5C
		_orb_active.resize(ORB_POOL_SIZE)
		_orb_t.resize(ORB_POOL_SIZE)
		_orb_dur.resize(ORB_POOL_SIZE)
		_orb_size.resize(ORB_POOL_SIZE)
		for i in ORB_POOL_SIZE:
			_orb_active[i] = 0
			_orb_t[i] = 0.0
			_orb_dur[i] = 0.5
			_orb_p0.append(Vector2.ZERO)
			_orb_p1.append(Vector2.ZERO)
			_orb_size[i] = 5.5

		_sp_active.resize(SPARK_POOL_SIZE)
		_sp_age.resize(SPARK_POOL_SIZE)
		_sp_life.resize(SPARK_POOL_SIZE)
		for i in SPARK_POOL_SIZE:
			_sp_active[i] = 0
			_sp_age[i] = 0.0
			_sp_life[i] = 0.35
			_sp_pos.append(Vector2.ZERO)
			_sp_vel.append(Vector2.ZERO)

		_pop_active.resize(POP_POOL_SIZE)
		_pop_age.resize(POP_POOL_SIZE)
		_pop_life.resize(POP_POOL_SIZE)
		_pop_size.resize(POP_POOL_SIZE)
		for i in POP_POOL_SIZE:
			_pop_active[i] = 0
			_pop_text.append("")
			_pop_pos.append(Vector2.ZERO)
			_pop_vel.append(Vector2.ZERO)
			_pop_age[i] = 0.0
			_pop_life[i] = 0.65
			_pop_color.append(Color.WHITE)
			_pop_size[i] = 15

	func clear_all() -> void:
		for i in ORB_POOL_SIZE:
			_orb_active[i] = 0
		for i in SPARK_POOL_SIZE:
			_sp_active[i] = 0
		for i in POP_POOL_SIZE:
			_pop_active[i] = 0
		active_orb_count = 0
		idle_cue_alpha = 0.0
		queue_redraw()

	func spawn_gold_orbs(screen_pos: Vector2, count: int) -> void:
		var clamped_p0 := Vector2(
			clampf(screen_pos.x, 16.0, maxf(24.0, size.x - 16.0)),
			clampf(screen_pos.y, arena_top_y + 12.0, arena_bot_y - 12.0)
		)
		for k in count:
			var slot := _orb_cursor
			_orb_cursor = (_orb_cursor + 1) % ORB_POOL_SIZE
			_orb_active[slot] = 1
			_orb_t[slot] = 0.0
			_orb_dur[slot] = _rng.randf_range(0.44, 0.64) + float(k) * 0.045
			var jitter := Vector2(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-10.0, 10.0))
			var p0 := clamped_p0 + jitter
			_orb_p0[slot] = p0
			var mid := (p0 + cash_target_pos) * 0.5
			var side := -1.0 if ((k + slot) % 2 == 0) else 1.0
			var bend := side * _rng.randf_range(44.0, 96.0)
			_orb_p1[slot] = Vector2(clampf(mid.x + bend, 18.0, maxf(30.0, size.x - 18.0)), mid.y - _rng.randf_range(22.0, 62.0))
			_orb_size[slot] = _rng.randf_range(5.0, 6.4)

	func spawn_arrival_sparkles(pos: Vector2, count: int = 5) -> void:
		for _k in count:
			var slot := _sp_cursor
			_sp_cursor = (_sp_cursor + 1) % SPARK_POOL_SIZE
			_sp_active[slot] = 1
			_sp_age[slot] = 0.0
			_sp_life[slot] = _rng.randf_range(0.22, 0.38)
			_sp_pos[slot] = pos + Vector2(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-6.0, 6.0))
			var ang := _rng.randf_range(0.0, TAU)
			var spd := _rng.randf_range(38.0, 88.0)
			_sp_vel[slot] = Vector2(cos(ang), sin(ang)) * spd

	func spawn_comic_pop(screen_pos: Vector2, text: String, col: Color, font_sz: int, life: float) -> void:
		var min_x := 36.0
		var max_x := maxf(44.0, size.x - 36.0)
		var min_y := arena_top_y + 22.0
		var max_y := arena_bot_y - 14.0
		var pos := Vector2(
			clampf(screen_pos.x, min_x, max_x),
			clampf(screen_pos.y, min_y, max_y)
		)
		# Multi-pass rectangular anti-clump fanning against all active pops
		for _attempt in 5:
			var collided := false
			for i in POP_POOL_SIZE:
				if _pop_active[i] == 1 and _pop_age[i] < 0.48:
					if absf(pos.x - _pop_pos[i].x) < 58.0 and absf(pos.y - _pop_pos[i].y) < 26.0:
						collided = true
						_fan_side = -_fan_side
						var next_x := pos.x + float(_fan_side) * 32.0
						if next_x < min_x or next_x > max_x:
							pos.y = maxf(min_y, pos.y - 25.0)
						else:
							pos.x = next_x
							pos.y = maxf(min_y, pos.y - 12.0)
						break
			if not collided:
				break

		var slot := _pop_cursor
		_pop_cursor = (_pop_cursor + 1) % POP_POOL_SIZE
		_pop_active[slot] = 1
		_pop_text[slot] = text
		_pop_pos[slot] = pos
		_fan_side = -_fan_side
		_pop_vel[slot] = Vector2(float(_fan_side) * _rng.randf_range(14.0, 26.0), -_rng.randf_range(40.0, 56.0))
		_pop_age[slot] = 0.0
		_pop_life[slot] = life
		_pop_color[slot] = col
		_pop_size[slot] = font_sz

	func step_overlay(delta: float) -> int:
		var arrived := 0
		active_orb_count = 0
		for i in ORB_POOL_SIZE:
			if _orb_active[i] == 0:
				continue
			_orb_t[i] += delta / maxf(0.15, _orb_dur[i])
			if _orb_t[i] >= 1.0:
				_orb_active[i] = 0
				arrived += 1
				spawn_arrival_sparkles(cash_target_pos, 5)
			else:
				active_orb_count += 1

		for i in SPARK_POOL_SIZE:
			if _sp_active[i] == 0:
				continue
			_sp_age[i] += delta
			if _sp_age[i] >= _sp_life[i]:
				_sp_active[i] = 0
			else:
				_sp_pos[i] += _sp_vel[i] * delta
				_sp_vel[i] *= maxf(0.0, 1.0 - delta * 4.5)

		for i in POP_POOL_SIZE:
			if _pop_active[i] == 0:
				continue
			_pop_age[i] += delta
			if _pop_age[i] >= _pop_life[i]:
				_pop_active[i] = 0
			else:
				_pop_pos[i] += _pop_vel[i] * delta
				_pop_pos[i].y = clampf(_pop_pos[i].y, arena_top_y + 20.0, arena_bot_y - 10.0)
				_pop_vel[i].y *= maxf(0.0, 1.0 - delta * 1.4)

		idle_cue_time += delta
		if idle_cue_active:
			idle_cue_alpha = minf(1.0, idle_cue_alpha + delta * 3.8)
		else:
			idle_cue_alpha = 0.0

		queue_redraw()
		return arrived

	func _bezier2(p0: Vector2, p1: Vector2, p2: Vector2, t: float) -> Vector2:
		var u := 1.0 - t
		return p0 * (u * u) + p1 * (2.0 * u * t) + p2 * (t * t)

	func _draw() -> void:
		if not active_playing or host == null:
			return
		var eng: DefenseEngineScript = host.engine
		var rend: AegisRenderer3DScript = host.renderer_3d
		if eng == null or rend == null or rend.oled_dimmer:
			return
		var cam := rend.camera
		if cam != null and DisplayServer.get_name() != "headless":
			_draw_enemy_hp_bars(eng, cam)
		_draw_gold_orbs()
		_draw_arrival_sparkles()
		_draw_comic_pops()
		if idle_cue_alpha > 0.01:
			_draw_ghost_hand(idle_cue_target, idle_cue_time, idle_cue_alpha)

	func _draw_enemy_hp_bars(eng: DefenseEngineScript, cam: Camera3D) -> void:
		var alpha := clampf(eng.interp_alpha, 0.0, 1.0)
		var prio_id := eng.priority_target_id
		for i in DefenseEngineScript.MAX_ENEMIES:
			if eng.e_active[i] == 0:
				continue
			var hp := eng.e_hp[i]
			var max_hp := maxf(1.0, eng.e_max_hp[i])
			var arch := eng.e_arch[i]
			var is_boss := (arch == DefenseEngineScript.ARCH_WARDEN)
			var is_prio := (prio_id > 0 and eng.e_id[i] == prio_id)
			if not is_boss and not is_prio and hp >= max_hp * 0.995:
				continue

			var wx := lerpf(eng.e_prev_x[i], eng.e_x[i], alpha)
			var wy := lerpf(eng.e_prev_y[i], eng.e_y[i], alpha)
			var h_off := 2.25 if is_boss else 1.25
			var wp := Vector3(wx, h_off, wy)
			if cam.is_position_behind(wp):
				continue
			var sp := cam.unproject_position(wp)
			if sp.x < 10.0 or sp.x > size.x - 10.0 or sp.y < arena_top_y + 6.0 or sp.y > arena_bot_y - 10.0:
				continue

			var ratio := clampf(hp / max_hp, 0.0, 1.0)
			var bar_w := 54.0 if is_boss else 28.0
			var bar_h := 7.0 if is_boss else 4.5
			var bx := sp.x - bar_w * 0.5
			var by := sp.y - (14.0 if is_boss else 8.0)

			# High-contrast dark ink backing
			draw_rect(Rect2(bx - 1.5, by - 1.5, bar_w + 3.0, bar_h + 3.0), Color(0.02, 0.04, 0.09, 0.92))
			var fill_col := Color(0.22, 0.95, 0.62)
			if is_boss:
				fill_col = Color(1.0, 0.28, 0.36) if ratio < 0.45 else Color(1.0, 0.72, 0.16)
			elif ratio < 0.35:
				fill_col = Color(1.0, 0.32, 0.38)
			elif ratio < 0.68:
				fill_col = Color(1.0, 0.80, 0.22)
			draw_rect(Rect2(bx, by, maxf(2.0, bar_w * ratio), bar_h), fill_col)

			if is_boss:
				draw_rect(Rect2(bx - 1.5, by - 1.5, bar_w + 3.0, bar_h + 3.0), Color(1.0, 0.86, 0.30, 0.9), false, 1.4)
			elif is_prio:
				var pulse := 1.0 + 0.14 * sin(idle_cue_time * 9.0)
				var rr := 13.0 * pulse
				var tc := sp + Vector2(0.0, 10.0)
				var dia := PackedVector2Array([
					tc + Vector2(0, -rr),
					tc + Vector2(rr, 0),
					tc + Vector2(0, rr),
					tc + Vector2(-rr, 0),
					tc + Vector2(0, -rr),
				])
				draw_polyline(dia, Color(0.20, 0.95, 1.0, 0.9), 2.0, true)

	func _draw_gold_orbs() -> void:
		for i in ORB_POOL_SIZE:
			if _orb_active[i] == 0:
				continue
			var t := clampf(_orb_t[i], 0.0, 1.0)
			var p0 := _orb_p0[i]
			var p1 := _orb_p1[i]
			var p2 := cash_target_pos
			var head := _bezier2(p0, p1, p2, t)

			# Bright tapered comet tail
			var prev_pt := head
			for s_idx in range(1, 5):
				var tt := maxf(0.0, t - float(s_idx) * 0.048)
				var pt := _bezier2(p0, p1, p2, tt)
				var fade := 1.0 - float(s_idx) / 5.0
				draw_line(prev_pt, pt, Color(1.0, 0.84, 0.20, fade * 0.82), _orb_size[i] * (0.92 * fade + 0.2), true)
				prev_pt = pt

			var rad := _orb_size[i] * (0.85 + 0.25 * sin(t * PI))
			draw_circle(head, rad * 1.9, Color(1.0, 0.82, 0.14, 0.30))
			draw_circle(head, rad, Color(1.0, 0.88, 0.24, 1.0))
			draw_arc(head, rad, 0.0, TAU, 12, Color(0.74, 0.42, 0.02, 0.95), 1.3, true)
			draw_circle(head + Vector2(-rad * 0.28, -rad * 0.28), rad * 0.34, Color(1.0, 1.0, 0.92, 0.95))

	func _draw_arrival_sparkles() -> void:
		for i in SPARK_POOL_SIZE:
			if _sp_active[i] == 0:
				continue
			var t := _sp_age[i] / maxf(0.05, _sp_life[i])
			var a := clampf(1.0 - t, 0.0, 1.0)
			var r := lerpf(3.4, 0.8, t)
			var p := _sp_pos[i]
			draw_circle(p, r * 1.6, Color(1.0, 0.86, 0.22, a * 0.45))
			draw_circle(p, r, Color(1.0, 0.98, 0.82, a))

	func _draw_comic_pops() -> void:
		var font := ThemeDB.fallback_font
		if font == null:
			return
		for i in POP_POOL_SIZE:
			if _pop_active[i] == 0:
				continue
			var t := clampf(_pop_age[i] / maxf(0.05, _pop_life[i]), 0.0, 1.0)
			var alpha := clampf(1.0 - pow(maxf(0.0, (t - 0.48) / 0.52), 1.6), 0.0, 1.0)
			var pop_scale := 1.0
			if t < 0.16:
				pop_scale = lerpf(0.65, 1.24, t / 0.16)
			elif t < 0.30:
				pop_scale = lerpf(1.24, 1.0, (t - 0.16) / 0.14)
			var fsz := maxi(10, int(round(float(_pop_size[i]) * pop_scale)))
			var txt := _pop_text[i]
			var txt_sz := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
			var draw_pos := Vector2(_pop_pos[i].x - txt_sz.x * 0.5, _pop_pos[i].y)
			var outline_col := Color(0.02, 0.04, 0.09, alpha * 0.96)
			var fg_col := Color(_pop_color[i].r, _pop_color[i].g, _pop_color[i].b, alpha)
			draw_string_outline(font, draw_pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, 5, outline_col)
			draw_string(font, draw_pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, fg_col)

	func _draw_ghost_hand(anchor: Vector2, t: float, alpha: float) -> void:
		# Two staggered expanding cyan+gold pulse rings at exact tap point
		for ring_i in 2:
			var phase := fmod(t * 0.95 + float(ring_i) * 0.5, 1.0)
			var rad := lerpf(12.0, 48.0, phase)
			var ra := (1.0 - phase) * 0.86 * alpha
			var rcol := Color(0.18, 0.98, 1.0, ra) if ring_i == 0 else Color(1.0, 0.88, 0.28, ra * 0.90)
			draw_arc(anchor, rad, 0.0, TAU, 30, rcol, 3.2, true)

		# Rhythmic downward tapping bob
		var cycle := fmod(t * 1.15, 1.0)
		var tap_down := pow(sin(cycle * PI), 2.0)
		var bob_y := -16.0 * (1.0 - tap_down) - 2.0
		if tap_down > 0.78:
			draw_circle(anchor, 13.0 * tap_down, Color(0.24, 0.98, 1.0, 0.48 * alpha))

		# Pure-icon white+gold cartoon gloved hand pointing down at anchor (1.12x bold silhouette)
		var tip := anchor + Vector2(2.0, bob_y)
		var white := Color(1.0, 1.0, 1.0, alpha)
		var shade := Color(0.84, 0.90, 0.98, alpha)
		var gold := Color(1.0, 0.84, 0.22, alpha)
		var ink := Color(0.04, 0.06, 0.14, alpha)
		var hs := 1.12

		# Hand silhouette oriented slightly angled, index finger touching tip
		var hand_pts := PackedVector2Array([
			tip + Vector2(0.0, 0.0) * hs,       # index fingertip
			tip + Vector2(6.0, -5.0) * hs,      # index right side
			tip + Vector2(6.5, -20.0) * hs,     # index base
			tip + Vector2(13.0, -21.0) * hs,    # middle knuckle
			tip + Vector2(14.5, -13.0) * hs,
			tip + Vector2(19.5, -14.0) * hs,    # ring knuckle
			tip + Vector2(20.5, -25.0) * hs,
			tip + Vector2(24.5, -26.0) * hs,    # pinky
			tip + Vector2(23.5, -39.0) * hs,    # right palm edge
			tip + Vector2(16.0, -47.0) * hs,    # wrist right
			tip + Vector2(-4.0, -47.0) * hs,    # wrist left
			tip + Vector2(-10.0, -35.0) * hs,   # thumb base
			tip + Vector2(-16.0, -26.0) * hs,   # thumb tip
			tip + Vector2(-11.5, -21.5) * hs,   # thumb inner
			tip + Vector2(-5.5, -25.0) * hs,    # index left base
			tip + Vector2(-5.5, -5.0) * hs,     # index left side
		])
		# Soft drop shadow
		var shadow_pts := PackedVector2Array()
		for pt in hand_pts:
			shadow_pts.append(pt + Vector2(3.0, 4.0))
		draw_colored_polygon(shadow_pts, Color(0.0, 0.02, 0.06, 0.45 * alpha))

		draw_colored_polygon(hand_pts, white)
		# Subtle inner palm shadow highlight
		var palm_sh := PackedVector2Array([
			tip + Vector2(6.0, -22.0) * hs,
			tip + Vector2(20.0, -25.0) * hs,
			tip + Vector2(17.5, -42.0) * hs,
			tip + Vector2(4.0, -42.0) * hs,
		])
		draw_colored_polygon(palm_sh, shade)

		var outline := PackedVector2Array(hand_pts)
		outline.append(hand_pts[0])
		draw_polyline(outline, ink, 2.8, true)

		# Crisp golden cuff band at wrist
		var cuff := PackedVector2Array([
			tip + Vector2(-6.5, -45.5) * hs,
			tip + Vector2(18.5, -45.5) * hs,
			tip + Vector2(17.5, -53.5) * hs,
			tip + Vector2(-5.5, -53.5) * hs,
		])
		draw_colored_polygon(cuff, gold)
		var cuff_out := PackedVector2Array(cuff)
		cuff_out.append(cuff[0])
		draw_polyline(cuff_out, ink, 2.5, true)
		draw_circle(tip + Vector2(12.0, -49.5) * hs, 2.4, Color(1.0, 0.98, 0.85, alpha))


# =============================================================================
# LIFECYCLE
# =============================================================================
func _ready() -> void:
	engine = DefenseEngineScript.new()
	engine.load_persistent()
	engine.start_new_run()
	_sync_coin_arc_seq()

	renderer_3d = get_node_or_null("AegisRenderer3D") as AegisRenderer3DScript
	if renderer_3d == null:
		renderer_3d = AegisRenderer3DScript.new()
		renderer_3d.name = "AegisRenderer3D"
		add_child(renderer_3d)

	audio_synth = get_node_or_null("AudioSynth") as AudioSynthScript
	if audio_synth == null:
		audio_synth = AudioSynthScript.new()
		audio_synth.name = "AudioSynth"
		add_child(audio_synth)

	renderer_3d.set_quality(engine.pref_quality)
	renderer_3d.set_oled_dimmer(engine.pref_oled_dimmer)
	audio_synth.set_muted(engine.pref_muted)

	account_manager = AccountManagerScript.new()
	account_manager.setup(
		"aegiscore-godot3d",
		Callable(self, "_account_read_local"),
		Callable(self, "_account_write_local"),
		Callable(self, "_account_summarize"),
		Callable(self, "_account_merge"),
		Callable(self, "_account_sanitize")
	)
	account_manager.attach_http_host(self)

	update_checker = AppUpdateCheckerScript.new()
	update_checker.name = "AppUpdateChecker"
	update_checker.setup(AppUpdateCheckerScript.APP_VERSION, AppUpdateCheckerScript.PACKAGE_ID)
	add_child(update_checker)
	update_checker.status_changed.connect(_on_update_status_changed)

	_build_hud()
	_apply_safe_area_insets()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_apply_safe_area_insets)

	_prepare_pending_offline_report()
	_rebuild_upgrade_cards()
	_enter_title_state()
	_refresh_hud()
	update_checker.check_for_updates(false)


func _exit_tree() -> void:
	if engine != null:
		engine.save_persistent()
	if account_manager != null:
		if account_manager.is_signed_in():
			account_manager.sync_now()
		account_manager.dispose()
		account_manager = null
	if update_checker != null:
		if update_checker.status_changed.is_connected(_on_update_status_changed):
			update_checker.status_changed.disconnect(_on_update_status_changed)
		update_checker.dispose()
		update_checker = null
	_upgrade_cards.clear()
	_ws_modal_rows.clear()
	_tab_buttons.clear()
	_tab_accent_bars.clear()
	_pending_offline_report.clear()
	if _overlay_2d != null:
		_overlay_2d.host = null
	engine = null


func _notification(what: int) -> void:
	if engine == null:
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_CLOSE_REQUEST:
		engine.save_persistent()
		if account_manager != null and account_manager.is_signed_in():
			account_manager.sync_now()


func _process(delta: float) -> void:
	_ui_anim_time += delta

	var t0 := Time.get_ticks_usec()
	engine.step_frame(delta)
	var t1 := Time.get_ticks_usec()
	_last_sim_ms = float(t1 - t0) / 1000.0

	# Title attract-mode keeps live 3D orbital combat vibrant and never game-overs
	if _state == STATE_TITLE:
		engine.core_hp = engine.stat_max_hp
		engine.game_over = false
		# Drain audio & popups quietly while on Title
		while engine.pop_audio_event() != DefenseEngineScript.SFX_NONE:
			pass
		while engine.pop_popup_event():
			pass
		_sync_coin_arc_seq()
		if _btn_play != null:
			var pulse := 1.0 + 0.032 * sin(_ui_anim_time * 3.6)
			_btn_play.pivot_offset = _btn_play.size * 0.5
			_btn_play.scale = Vector2(pulse, pulse)
	else:
		if not engine.paused and not engine.game_over:
			_local_play_time += delta * engine.sim_speed

		# Drain audio queue
		var ev := engine.pop_audio_event()
		while ev != DefenseEngineScript.SFX_NONE:
			audio_synth.play_event(ev)
			ev = engine.pop_audio_event()

		# Drain combat popups & launch parabolic gold orbs into Cash pill
		_drain_popups_and_orbs()

	# Sync 3D MultiMeshes & articulated turret
	renderer_3d.sync_from_engine(engine, delta)

	# Update 2D Canvas overlay (orbs, comic pops, HP bars, idle ghost hand)
	if _overlay_2d != null:
		_overlay_2d.active_playing = (_state == STATE_PLAYING)
		_overlay_2d.cash_target_pos = _get_cash_pill_center()
		_overlay_2d.idle_cue_active = _is_idle_cue_active()
		if _overlay_2d.idle_cue_active:
			_overlay_2d.idle_cue_target = _get_idle_cue_target_pos()
		var arrived := _overlay_2d.step_overlay(delta)
		if arrived > 0:
			_cash_pill_pop = 1.0

	# Cash pill arrival bounce animation
	if _cash_pill != null:
		if _cash_pill_pop > 0.001:
			_cash_pill_pop = maxf(0.0, _cash_pill_pop - delta * 6.5)
			var sc := 1.0 + 0.16 * sin(_cash_pill_pop * PI)
			_cash_pill.pivot_offset = _cash_pill.size * 0.5
			_cash_pill.scale = Vector2(sc, sc)
		else:
			_cash_pill.scale = Vector2.ONE

	# Periodic autosave during active runs
	if _state == STATE_PLAYING and not engine.game_over:
		_autosave_accum += delta
		if _autosave_accum >= AUTOSAVE_INTERVAL_SEC:
			_autosave_accum = 0.0
			engine.save_persistent()
			if account_manager != null and account_manager.is_signed_in():
				account_manager.sync_now()

	# Smooth frame time EMA & update HUD at ~10 Hz
	_ema_frame_ms = lerpf(_ema_frame_ms, delta * 1000.0, 0.14)
	_hud_refresh_accum += delta
	if _hud_refresh_accum >= 0.10:
		_hud_refresh_accum = 0.0
		_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
	if _state != STATE_PLAYING or engine.game_over or _is_any_modal_open():
		return
	var tap_pos := Vector2.ZERO
	var is_tap := false
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			tap_pos = st.position
			is_tap = true
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and mb.device != InputEvent.DEVICE_ID_EMULATION:
			tap_pos = mb.position
			is_tap = true

	if is_tap:
		# Ignore taps inside Top HUD or Bottom Dock bounds
		if _top_panel != null and _top_panel.get_global_rect().has_point(tap_pos):
			return
		if _bot_panel != null and _bot_panel.get_global_rect().has_point(tap_pos):
			return
		var deck_pos := renderer_3d.screen_to_deck(tap_pos)
		if deck_pos.length() <= DefenseEngineScript.WORLD_RADIUS + 2.0:
			engine.select_priority_target_near(deck_pos.x, deck_pos.y, 3.4)


# =============================================================================
# PUBLIC HELPER API (Live Touch + Automated Movie Maker QA Runner)
# =============================================================================
func start_game_from_title() -> void:
	_state = STATE_PLAYING
	_local_play_time = 0.0
	_local_run_upgrades = 0
	_close_all_modals()
	engine.start_new_run()
	engine.paused = false
	_sync_coin_arc_seq()
	if _overlay_2d != null:
		_overlay_2d.clear_all()
	_title_root.visible = false
	_top_panel.visible = true
	_bot_panel.visible = true
	_perf_pill.visible = _show_perf_pill
	current_tab = "offense"
	_rebuild_upgrade_cards()
	_refresh_hud()


func select_category(idx: int) -> void:
	var clamped := clampi(idx, 0, CATEGORY_IDS.size() - 1)
	var tab_id := CATEGORY_IDS[clamped]
	_on_tab_selected(tab_id)


func buy_upgrade_by_index(idx: int) -> bool:
	if idx < 0 or idx >= _upgrade_cards.size():
		return false
	var card: Dictionary = _upgrade_cards[idx]
	var uid: String = card["uid"]
	var is_ws: bool = bool(card["is_workshop"])
	return _try_buy_upgrade(uid, is_ws)


func toggle_speed() -> float:
	var spd := engine.cycle_sim_speed()
	_refresh_hud()
	return spd


func set_speed(val: float) -> void:
	engine.set_sim_speed(val)
	_refresh_hud()


func open_workshop_modal() -> void:
	if _state == STATE_TITLE:
		return
	_settings_modal.visible = false
	_offline_panel.visible = false
	if _account_modal != null:
		_account_modal.visible = false
	_rebuild_workshop_modal_rows()
	_workshop_modal.visible = true
	_modal_backdrop.visible = true
	engine.paused = true
	_refresh_hud()


func close_workshop_modal() -> void:
	_workshop_modal.visible = false
	_update_modal_backdrop_and_pause()
	_refresh_hud()


func open_settings_modal() -> void:
	_workshop_modal.visible = false
	_offline_panel.visible = false
	if _account_modal != null:
		_account_modal.visible = false
	_settings_modal.visible = true
	_modal_backdrop.visible = true
	if _state == STATE_PLAYING:
		engine.paused = true
	_refresh_hud()


func close_settings_modal() -> void:
	_settings_modal.visible = false
	_update_modal_backdrop_and_pause()
	_refresh_hud()


func open_account_modal() -> void:
	if _account_modal == null:
		return
	_settings_modal.visible = false
	_workshop_modal.visible = false
	_offline_panel.visible = false
	_account_modal.open_modal()
	_modal_backdrop.visible = true
	if _state == STATE_PLAYING:
		engine.paused = true
	_refresh_hud()


func close_account_modal() -> void:
	if _account_modal != null:
		_account_modal.visible = false
	_update_modal_backdrop_and_pause()
	_refresh_hud()


func get_button_screen_center(kind: String, index: int = 0) -> Vector2:
	match kind:
		"play":
			return _rect_center(_btn_play)
		"speed":
			return _rect_center(_btn_speed)
		"workshop":
			return _rect_center(_btn_workshop)
		"settings":
			return _rect_center(_btn_settings if _state != STATE_TITLE else _btn_title_settings)
		"account":
			return _rect_center(_btn_title_account if _state == STATE_TITLE else _btn_set_account)
		"sound":
			return _rect_center(_btn_title_sound)
		"tab":
			var cid := CATEGORY_IDS[clampi(index, 0, CATEGORY_IDS.size() - 1)]
			return _rect_center(_tab_buttons.get(cid, null))
		"card_buy":
			if index >= 0 and index < _upgrade_cards.size():
				var btn: Button = _upgrade_cards[index]["btn_buy"]
				return _rect_center(btn)
	return Vector2(240.0, 427.0)


func get_ui_metrics() -> Dictionary:
	var vp := get_viewport()
	var vp_sz := vp.get_visible_rect().size if vp != null else Vector2(480.0, 854.0)
	var top_h := (_top_panel.position.y + _top_panel.size.y) if (_top_panel != null and _top_panel.visible) else 0.0
	var bot_h := (vp_sz.y - _bot_panel.position.y) if (_bot_panel != null and _bot_panel.visible) else 0.0
	var live_h := maxf(0.0, vp_sz.y - top_h - bot_h)
	var live_pct := (live_h / maxf(1.0, vp_sz.y)) * 100.0

	var small_targets: Array[String] = []
	var max_overflow := 0.0
	var active_words := 0
	if _ui_root != null:
		var stats := {"small": small_targets, "overflow": 0.0, "words": 0}
		_audit_control_tree(_ui_root, vp_sz.x, stats)
		max_overflow = float(stats["overflow"])
		active_words = int(stats["words"])

	var state_str := "title" if _state == STATE_TITLE else ("gameover" if _state == STATE_GAMEOVER else "playing")
	return {
		"state": state_str,
		"viewport_size": vp_sz,
		"top_hud_height": _top_panel.size.y if _top_panel != null else TOP_HUD_HEIGHT,
		"bot_hud_height": _bot_panel.size.y if _bot_panel != null else BOT_HUD_HEIGHT,
		"live_arena_height": live_h,
		"live_arena_pct": snappedf(live_pct, 0.01),
		"active_word_count": active_words,
		"small_touch_targets_count": small_targets.size(),
		"small_touch_targets": small_targets,
		"horizontal_overflow_px": snappedf(max_overflow, 0.1),
		"perf_hud_visible": _perf_pill != null and _perf_pill.visible,
		"idle_cue_active": _is_idle_cue_active(),
		"cash_pill_center": _get_cash_pill_center(),
		"draw_calls": renderer_3d.get_active_3d_draw_calls() if renderer_3d != null else 0,
		"max_fps_setting": Engine.max_fps,
		"active_coin_orbs": _overlay_2d.active_orb_count if _overlay_2d != null else 0,
	}


func _audit_control_tree(node: Node, vp_w: float, stats: Dictionary, in_scroll: bool = false) -> void:
	var child_in_scroll := in_scroll
	if node is Control:
		var ctrl := node as Control
		if not ctrl.visible:
			return
		var rect := ctrl.get_global_rect()
		if not in_scroll and rect.size.x > 0.0:
			var ov_r := maxf(0.0, (rect.position.x + rect.size.x) - vp_w - 0.5)
			var ov_l := maxf(0.0, -rect.position.x - 0.5)
			stats["overflow"] = maxf(float(stats["overflow"]), maxf(ov_r, ov_l))
		if ctrl is ScrollContainer:
			child_in_scroll = true
		if ctrl is BaseButton:
			if rect.size.x < 43.5 or rect.size.y < 43.5:
				var arr: Array = stats["small"]
				arr.append("%s (%.0fx%.0f)" % [ctrl.name, rect.size.x, rect.size.y])
		if ctrl is Label:
			var txt := (ctrl as Label).text.strip_edges()
			if not txt.is_empty():
				for tok in txt.split(" ", false):
					if _is_prose_word(tok):
						stats["words"] = int(stats["words"]) + 1
	for ch in node.get_children():
		_audit_control_tree(ch, vp_w, stats, child_in_scroll)


func _is_prose_word(tok: String) -> bool:
	var letters := 0
	for i in tok.length():
		var c := tok.unicode_at(i)
		if (c >= 65 and c <= 90) or (c >= 97 and c <= 122):
			letters += 1
	# Ignore numeric/stat shorthands like W1, Lv, $15, 1.6/s, x2
	if letters < 3:
		return false
	return true


func _rect_center(ctrl: Control) -> Vector2:
	if ctrl == null:
		return Vector2(240.0, 427.0)
	var r := ctrl.get_global_rect()
	return r.position + r.size * 0.5


func _enter_title_state() -> void:
	_state = STATE_TITLE
	_close_all_modals()
	_title_root.visible = true
	_top_panel.visible = false
	_bot_panel.visible = false
	_perf_pill.visible = false
	engine.paused = false


func _is_any_modal_open() -> bool:
	return (
		(_settings_modal != null and _settings_modal.visible)
		or (_workshop_modal != null and _workshop_modal.visible)
		or (_offline_panel != null and _offline_panel.visible)
		or (_gameover_panel != null and _gameover_panel.visible)
		or (_account_modal != null and _account_modal.visible)
	)


func _close_all_modals() -> void:
	if _settings_modal != null:
		_settings_modal.visible = false
	if _workshop_modal != null:
		_workshop_modal.visible = false
	if _offline_panel != null:
		_offline_panel.visible = false
	if _gameover_panel != null:
		_gameover_panel.visible = false
	if _account_modal != null:
		_account_modal.visible = false
	if _modal_backdrop != null:
		_modal_backdrop.visible = false


func _update_modal_backdrop_and_pause() -> void:
	var any_open := _is_any_modal_open()
	if _modal_backdrop != null:
		_modal_backdrop.visible = any_open
	if engine != null:
		engine.paused = any_open and (_state == STATE_PLAYING)


# =============================================================================
# ENGINE HOOK HELPERS (Safe forward-compat with ag-engine properties)
# =============================================================================
func _sync_coin_arc_seq() -> void:
	var v: Variant = engine.get("coin_arc_seq")
	if v != null:
		_last_coin_arc_seq = int(v)


func _is_idle_cue_active() -> bool:
	if _state != STATE_PLAYING or engine == null or engine.game_over or _is_any_modal_open():
		return false
	if current_tab != "offense":
		return false
	if engine.has_method("is_idle_upgrade_cue_active"):
		return bool(engine.call("is_idle_upgrade_cue_active"))
	return _local_run_upgrades == 0 and engine.cash >= 12.0 and _local_play_time >= 2.2


func _get_cash_pill_center() -> Vector2:
	if _cash_pill != null and _cash_pill.visible and _cash_pill.size.x > 10.0:
		var r := _cash_pill.get_global_rect()
		return r.position + r.size * 0.5
	return Vector2(228.0, 29.0 + _safe_top)


func _get_idle_cue_target_pos() -> Vector2:
	for card in _upgrade_cards:
		var btn: Button = card["btn_buy"]
		if btn != null and not btn.disabled:
			var r := btn.get_global_rect()
			return r.position + r.size * 0.5
	if not _upgrade_cards.is_empty():
		var btn0: Button = _upgrade_cards[0]["btn_buy"]
		var r0 := btn0.get_global_rect()
		return r0.position + r0.size * 0.5
	return Vector2(82.0, 818.0)


func _drain_popups_and_orbs() -> void:
	var cam := renderer_3d.camera
	var can_project := cam != null and DisplayServer.get_name() != "headless" and not renderer_3d.oled_dimmer
	var spawned_orb_from_popup := false

	while engine.pop_popup_event():
		if not can_project or _overlay_2d == null:
			continue
		var wp := Vector3(engine.last_pop_x, 1.35, engine.last_pop_y)
		if cam.is_position_behind(wp):
			continue
		var sp := cam.unproject_position(wp)
		var ptype := engine.last_pop_type
		var val := engine.last_pop_val

		match ptype:
			DefenseEngineScript.POPUP_CRIT:
				_overlay_2d.spawn_comic_pop(sp, "%d!" % int(round(val)), Color(1.0, 0.88, 0.24), 17, 0.56)
			DefenseEngineScript.POPUP_KILL:
				var reward_i := maxi(1, int(round(val)))
				_overlay_2d.spawn_comic_pop(sp, "+$%d" % reward_i, Color(0.34, 0.98, 0.68), 14, 0.68)
				var orb_cnt := 3 if reward_i >= 12 else 2
				_overlay_2d.spawn_gold_orbs(sp, orb_cnt)
				spawned_orb_from_popup = true
			DefenseEngineScript.POPUP_BOSS:
				var boss_val := maxi(10, int(round(val)))
				_overlay_2d.spawn_comic_pop(sp, "+$%d!" % boss_val, Color(1.0, 0.88, 0.22), 20, 0.95)
				_overlay_2d.spawn_gold_orbs(sp, 5)
				spawned_orb_from_popup = true
			DefenseEngineScript.POPUP_CORE_HIT:
				_overlay_2d.spawn_comic_pop(sp, "-%d" % maxi(1, int(round(val))), Color(1.0, 0.34, 0.40), 16, 0.65)

	# Also listen to DefenseEngine.coin_arc_seq in case a kill occurred without a popup
	var seq_v: Variant = engine.get("coin_arc_seq")
	if seq_v != null:
		var seq_now := int(seq_v)
		if seq_now != _last_coin_arc_seq:
			_last_coin_arc_seq = seq_now
			if not spawned_orb_from_popup and can_project and _overlay_2d != null:
				var kx := float(engine.get("last_kill_x"))
				var ky := float(engine.get("last_kill_y"))
				var wp2 := Vector3(kx, 1.15, ky)
				if not cam.is_position_behind(wp2):
					_overlay_2d.spawn_gold_orbs(cam.unproject_position(wp2), 2)


# =============================================================================
# DISPLAY SAFE-AREA INSETS (Android cutout / gesture bar)
# =============================================================================
func _apply_safe_area_insets() -> void:
	_safe_top = 0.0
	_safe_bottom = 0.0
	_safe_left = 0.0
	_safe_right = 0.0

	if DisplayServer.get_name() != "headless":
		var win_size := DisplayServer.window_get_size()
		var safe_rect := DisplayServer.get_display_safe_area()
		var vp := get_viewport()
		if vp != null and win_size.x > 0 and win_size.y > 0 and safe_rect.size.x > 0 and safe_rect.size.y > 0:
			var vp_size := vp.get_visible_rect().size
			var sx := vp_size.x / float(win_size.x)
			var sy := vp_size.y / float(win_size.y)
			if safe_rect.size.x <= win_size.x and safe_rect.size.y <= win_size.y:
				_safe_left = maxf(0.0, float(safe_rect.position.x) * sx)
				_safe_top = maxf(0.0, float(safe_rect.position.y) * sy)
				_safe_right = maxf(0.0, float(win_size.x - (safe_rect.position.x + safe_rect.size.x)) * sx)
				_safe_bottom = maxf(0.0, float(win_size.y - (safe_rect.position.y + safe_rect.size.y)) * sy)

	if _top_panel != null:
		_top_panel.offset_left = HUD_MARGIN_X + _safe_left
		_top_panel.offset_right = -HUD_MARGIN_X - _safe_right
		_top_panel.offset_top = HUD_MARGIN_Y + _safe_top
		_top_panel.offset_bottom = HUD_MARGIN_Y + _safe_top + TOP_HUD_HEIGHT

	if _perf_pill != null:
		_perf_pill.offset_left = 10.0 + _safe_left
		_perf_pill.offset_right = -10.0 - _safe_right
		_perf_pill.offset_top = HUD_MARGIN_Y + _safe_top + TOP_HUD_HEIGHT + 4.0
		_perf_pill.offset_bottom = HUD_MARGIN_Y + _safe_top + TOP_HUD_HEIGHT + 26.0

	if _bot_panel != null:
		_bot_panel.offset_left = HUD_MARGIN_X + _safe_left
		_bot_panel.offset_right = -HUD_MARGIN_X - _safe_right
		_bot_panel.offset_bottom = -HUD_MARGIN_Y - _safe_bottom
		_bot_panel.offset_top = -HUD_MARGIN_Y - _safe_bottom - BOT_HUD_HEIGHT

	if _overlay_2d != null:
		var vp2 := get_viewport()
		var vh := vp2.get_visible_rect().size.y if vp2 != null else 854.0
		_overlay_2d.arena_top_y = HUD_MARGIN_Y + _safe_top + TOP_HUD_HEIGHT + 2.0
		_overlay_2d.arena_bot_y = vh - HUD_MARGIN_Y - _safe_bottom - BOT_HUD_HEIGHT - 2.0


# =============================================================================
# HUD CONSTRUCTION (480x854 Phone-First Zero-Jargon Console)
# =============================================================================
func _build_hud() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "HUDLayer"
	add_child(_ui_layer)

	_ui_root = Control.new()
	_ui_root.name = "UIRoot"
	_ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(_ui_root)

	# 1. 1-Tap Zero-Text Title Overlay
	_build_title_overlay(_ui_root)

	# 2. Single-Row Transparent Floating Top HUD (<= 50px)
	_build_top_hud(_ui_root)

	# 3. Optional Perf Telemetry Pill (STRICTLY OFF by default)
	_perf_pill = PanelContainer.new()
	_perf_pill.name = "PerfPill"
	_perf_pill.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_perf_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_perf_pill.add_theme_stylebox_override("panel", _make_panel_style(Color(0.015, 0.03, 0.06, 0.78), Color(0.16, 0.56, 0.72, 0.35), 6, 6, 2))
	_perf_pill.visible = false
	_ui_root.add_child(_perf_pill)

	_lbl_bench = _make_label("FPS 120 | 8.3ms | 3D:14 DC", 10, Color(0.72, 0.88, 0.98))
	_lbl_bench.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_perf_pill.add_child(_lbl_bench)

	# 4. Ultra-Compact 1-Thumb Icon Upgrade Dock (<= 156px)
	_build_bottom_dock(_ui_root)

	# 5. Crisp 2D Combat Overlay ON TOP of HUD (behind Modals; mouse-transparent!)
	# Renders gold orbs + Cash-pill arrival sparkles + gloved ghost hand cleanly above HUD,
	# while Enemy HP bars & Comic pops stay strictly clamped inside the open arena bounds.
	_overlay_2d = CombatOverlay2D.new()
	_overlay_2d.name = "CombatOverlay2D"
	_overlay_2d.host = self
	_overlay_2d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_2d.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.add_child(_overlay_2d)

	# 6. Modal Dim Backdrop & Modals (Settings, Workshop, Game Over, Offline)
	_modal_backdrop = ColorRect.new()
	_modal_backdrop.name = "ModalBackdrop"
	_modal_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_backdrop.color = Color(0.01, 0.02, 0.05, 0.66)
	_modal_backdrop.visible = false
	_ui_root.add_child(_modal_backdrop)

	_build_settings_modal(_ui_root)
	_build_workshop_modal(_ui_root)
	_build_gameover_modal(_ui_root)
	_build_offline_modal(_ui_root)
	_build_account_modal(_ui_root)


func _build_title_overlay(parent: Control) -> void:
	_title_root = Control.new()
	_title_root.name = "TitleOverlay"
	_title_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(_title_root)

	# Top-right >= 44x44 corner icon pills (Account, Sound & Settings)
	var corner_row := HBoxContainer.new()
	corner_row.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	corner_row.offset_left = -160
	corner_row.offset_right = -10
	corner_row.offset_top = 12
	corner_row.offset_bottom = 56
	corner_row.add_theme_constant_override("separation", 8)
	_title_root.add_child(corner_row)

	_btn_title_account = AccountModalScript.AccountAvatarPill.new()
	_btn_title_account.setup_pill("TitleAccountBtn", Vector2(44, 44))
	_btn_title_account.pressed.connect(open_account_modal)
	_btn_title_account.refresh_from_manager(account_manager)
	corner_row.add_child(_btn_title_account)

	_btn_title_sound = _make_icon_pill_button("TitleSoundBtn", Color(0.04, 0.11, 0.22, 0.80), Color(0.22, 0.86, 0.98, 0.65), Vector2(44, 44), 22)
	_title_sound_icon = VectorIcon.new()
	_title_sound_icon.setup("sound_off" if audio_synth.muted else "sound_on", Color(0.86, 0.96, 1.0), Color(1.0, 0.86, 0.28), Vector2(22, 22))
	_center_icon_in_button(_btn_title_sound, _title_sound_icon)
	_btn_title_sound.pressed.connect(_on_mute_pressed)
	corner_row.add_child(_btn_title_sound)

	_btn_title_settings = _make_icon_pill_button("TitleSettingsBtn", Color(0.04, 0.11, 0.22, 0.80), Color(0.22, 0.86, 0.98, 0.65), Vector2(44, 44), 22)
	var gear_icon := VectorIcon.new()
	gear_icon.setup("settings", Color(0.86, 0.96, 1.0), Color(1.0, 0.86, 0.28), Vector2(22, 22))
	_center_icon_in_button(_btn_title_settings, gear_icon)
	_btn_title_settings.pressed.connect(open_settings_modal)
	corner_row.add_child(_btn_title_settings)

	# Upper-sky glowing AEGIS CORE crest & emblem (leaves center 3D orbital arena unobstructed!)
	var header_box := VBoxContainer.new()
	header_box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	header_box.offset_top = 68
	header_box.offset_bottom = 204
	header_box.alignment = BoxContainer.ALIGNMENT_CENTER
	header_box.add_theme_constant_override("separation", 6)
	header_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_root.add_child(header_box)

	var crest_wrap := CenterContainer.new()
	crest_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_box.add_child(crest_wrap)

	var crest := VectorIcon.new()
	crest.setup("title_crest", Color(0.22, 0.92, 1.0), Color(1.0, 0.84, 0.24), Vector2(62, 62))
	crest_wrap.add_child(crest)

	var title_lbl := _make_label("AEGIS CORE", 34, Color(0.95, 0.99, 1.0))
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_color_override("font_outline_color", Color(0.03, 0.16, 0.30, 0.95))
	title_lbl.add_theme_constant_override("outline_size", 7)
	header_box.add_child(title_lbl)

	# Phone-first Update Banner on Title Overlay (hidden unless update available)
	_title_update_banner = AppUpdateCheckerScript.UpdateBanner.new()
	_title_update_banner.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_title_update_banner.offset_left = 12
	_title_update_banner.offset_right = -12
	_title_update_banner.offset_top = -224
	_title_update_banner.offset_bottom = -160
	_title_update_banner.update_now_pressed.connect(_on_update_now_pressed)
	_title_update_banner.later_pressed.connect(_on_update_later_pressed)
	_title_root.add_child(_title_update_banner)
	if update_checker != null:
		_title_update_banner.sync_from_checker(update_checker)

	# Lower-third single big glowing PLAY button (>= 230x60px)
	var play_holder := CenterContainer.new()
	play_holder.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	play_holder.offset_top = -152
	play_holder.offset_bottom = -74
	play_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_root.add_child(play_holder)

	_btn_play = Button.new()
	_btn_play.name = "PlayBtn"
	_btn_play.text = ""
	_btn_play.custom_minimum_size = Vector2(244, 64)
	_btn_play.add_theme_stylebox_override("normal", _make_panel_style(Color(0.06, 0.56, 0.68, 0.96), Color(0.42, 0.98, 1.0, 0.95), 32, 16, 10, 2))
	_btn_play.add_theme_stylebox_override("hover", _make_panel_style(Color(0.10, 0.68, 0.78, 0.98), Color(0.75, 1.0, 1.0, 1.0), 32, 16, 10, 2))
	_btn_play.add_theme_stylebox_override("pressed", _make_panel_style(Color(0.04, 0.44, 0.56, 0.98), Color(1.0, 0.90, 0.38, 1.0), 32, 16, 10, 2))
	_btn_play.pressed.connect(start_game_from_title)
	play_holder.add_child(_btn_play)

	var play_inner := HBoxContainer.new()
	play_inner.set_anchors_preset(Control.PRESET_FULL_RECT)
	play_inner.alignment = BoxContainer.ALIGNMENT_CENTER
	play_inner.add_theme_constant_override("separation", 10)
	play_inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_btn_play.add_child(play_inner)

	var play_icon := VectorIcon.new()
	play_icon.setup("play", Color(1.0, 0.96, 0.72), Color(1, 1, 1), Vector2(24, 24))
	play_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	play_inner.add_child(play_icon)

	var play_lbl := _make_label("PLAY", 24, Color(0.98, 1.0, 1.0))
	play_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.14, 0.22, 0.92))
	play_lbl.add_theme_constant_override("outline_size", 4)
	play_inner.add_child(play_lbl)


func _build_top_hud(parent: Control) -> void:
	_top_panel = PanelContainer.new()
	_top_panel.name = "TopHUD"
	_top_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top_panel.offset_left = HUD_MARGIN_X
	_top_panel.offset_right = -HUD_MARGIN_X
	_top_panel.offset_top = HUD_MARGIN_Y
	_top_panel.offset_bottom = HUD_MARGIN_Y + TOP_HUD_HEIGHT
	_top_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.02, 0.05, 0.11, 0.58), Color(0.18, 0.76, 0.94, 0.36), 14, 6, 3))
	parent.add_child(_top_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	_top_panel.add_child(row)

	# 1. Compact glowing Wave pill (W1 + tiny gold Crown icon on Boss waves)
	_wave_pill = PanelContainer.new()
	_wave_pill.name = "WavePill"
	_wave_pill.custom_minimum_size = Vector2(54, 36)
	_wave_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_wave_pill.add_theme_stylebox_override("panel", _make_panel_style(Color(0.04, 0.14, 0.24, 0.88), Color(0.20, 0.86, 0.98, 0.65), 11, 6, 2))
	row.add_child(_wave_pill)

	var wave_inner := HBoxContainer.new()
	wave_inner.alignment = BoxContainer.ALIGNMENT_CENTER
	wave_inner.add_theme_constant_override("separation", 3)
	_wave_pill.add_child(wave_inner)

	_wave_crown_icon = VectorIcon.new()
	_wave_crown_icon.setup("crown", Color(1.0, 0.84, 0.22), Color(1, 1, 1), Vector2(14, 14))
	_wave_crown_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_wave_crown_icon.visible = false
	wave_inner.add_child(_wave_crown_icon)

	_lbl_wave = _make_label("W1", 14, Color(0.86, 0.98, 1.0))
	_lbl_wave.add_theme_color_override("font_outline_color", Color(0.02, 0.08, 0.15, 0.9))
	_lbl_wave.add_theme_constant_override("outline_size", 2)
	wave_inner.add_child(_lbl_wave)

	# 2. Inline Emerald+Cyan HP+Shield bar with centered numeric HP ONLY
	_hp_wrap = PanelContainer.new()
	_hp_wrap.name = "HPBarPill"
	_hp_wrap.custom_minimum_size = Vector2(114, 28)
	_hp_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hp_wrap.add_theme_stylebox_override("panel", _make_panel_style(Color(0.04, 0.08, 0.15, 0.92), Color(0.20, 0.82, 0.78, 0.65), 10, 2, 2))
	row.add_child(_hp_wrap)

	var hp_stack := Control.new()
	hp_stack.custom_minimum_size = Vector2(108, 22)
	hp_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hp_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hp_wrap.add_child(hp_stack)

	_hp_bar = ProgressBar.new()
	_hp_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hp_bar.show_percentage = false
	_hp_bar.add_theme_stylebox_override("background", _make_panel_style(Color(0.05, 0.09, 0.15, 0.95), Color(0, 0, 0, 0), 8, 0, 0, 0))
	_hp_bar.add_theme_stylebox_override("fill", _make_panel_style(Color(0.14, 0.86, 0.66, 0.96), Color(0.32, 0.96, 1.0, 0.90), 8, 0, 0, 1))
	hp_stack.add_child(_hp_bar)

	_lbl_hp = _make_label("160", 13, Color(0.98, 1.0, 1.0))
	_lbl_hp.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lbl_hp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_hp.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl_hp.add_theme_color_override("font_outline_color", Color(0.02, 0.06, 0.10, 0.95))
	_lbl_hp.add_theme_constant_override("outline_size", 3)
	hp_stack.add_child(_lbl_hp)

	# 3. Bright Golden Cash Pill (aligned near x ~ 47%, y ~ 29px for arcing gold orbs!)
	_cash_pill = PanelContainer.new()
	_cash_pill.name = "CashPill"
	_cash_pill.custom_minimum_size = Vector2(76, 36)
	_cash_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_cash_pill.add_theme_stylebox_override("panel", _make_panel_style(Color(0.18, 0.13, 0.03, 0.92), Color(1.0, 0.84, 0.24, 0.85), 11, 7, 2))
	row.add_child(_cash_pill)

	_lbl_cash = _make_label("$40", 15, Color(1.0, 0.90, 0.34))
	_lbl_cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_cash.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl_cash.add_theme_color_override("font_outline_color", Color(0.14, 0.08, 0.01, 0.95))
	_lbl_cash.add_theme_constant_override("outline_size", 3)
	_cash_pill.add_child(_lbl_cash)

	# Flexible spacer pushes 3 tactile buttons cleanly to the right
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)

	# 4. ONLY 3 >= 44x44px tactile right pills: Speed, Workshop, Settings
	_btn_speed = _make_touch_button("1×", Color(0.08, 0.32, 0.48, 0.92), Vector2(46, 44), 13, 12)
	_btn_speed.name = "SpeedBtn"
	_btn_speed.pressed.connect(_on_speed_pressed)
	row.add_child(_btn_speed)

	_btn_workshop = _make_icon_pill_button("WorkshopBtn", Color(0.28, 0.20, 0.05, 0.92), Color(1.0, 0.82, 0.24, 0.78), Vector2(44, 44), 12)
	var ws_icon := VectorIcon.new()
	ws_icon.setup("workshop", Color(1.0, 0.86, 0.26), Color(1, 1, 1), Vector2(22, 22))
	_center_icon_in_button(_btn_workshop, ws_icon)
	_workshop_dot = ColorRect.new()
	_workshop_dot.color = Color(0.24, 0.98, 0.62, 1.0)
	_workshop_dot.size = Vector2(8, 8)
	_workshop_dot.position = Vector2(32, 4)
	_workshop_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_workshop_dot.visible = false
	_btn_workshop.add_child(_workshop_dot)
	_btn_workshop.pressed.connect(open_workshop_modal)
	row.add_child(_btn_workshop)

	_btn_settings = _make_icon_pill_button("SettingsBtn", Color(0.08, 0.14, 0.26, 0.90), Color(0.32, 0.72, 0.92, 0.62), Vector2(44, 44), 12)
	var set_icon := VectorIcon.new()
	set_icon.setup("settings", Color(0.84, 0.94, 1.0), Color(1.0, 0.86, 0.28), Vector2(22, 22))
	_center_icon_in_button(_btn_settings, set_icon)
	_btn_settings.pressed.connect(open_settings_modal)
	row.add_child(_btn_settings)


func _build_bottom_dock(parent: Control) -> void:
	_bot_panel = PanelContainer.new()
	_bot_panel.name = "BottomDock"
	_bot_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_bot_panel.offset_left = HUD_MARGIN_X
	_bot_panel.offset_right = -HUD_MARGIN_X
	_bot_panel.offset_top = -HUD_MARGIN_Y - BOT_HUD_HEIGHT
	_bot_panel.offset_bottom = -HUD_MARGIN_Y
	_bot_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.02, 0.04, 0.09, 0.82), Color(0.16, 0.64, 0.86, 0.48), 14, 6, 4))
	parent.add_child(_bot_panel)

	var bot_vbox := VBoxContainer.new()
	bot_vbox.add_theme_constant_override("separation", 4)
	_bot_panel.add_child(bot_vbox)

	# 44px Pure-Icon Category Tabs (Attack, Defense, Eco, Workshop — ZERO text headers!)
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	bot_vbox.add_child(tab_row)

	var tab_specs := [
		["offense", "tab_attack", Color(0.08, 0.34, 0.48, 0.92), Color(0.24, 0.94, 1.0)],
		["defense", "tab_defense", Color(0.06, 0.34, 0.28, 0.92), Color(0.24, 0.96, 0.70)],
		["utility", "tab_eco", Color(0.24, 0.14, 0.44, 0.92), Color(0.84, 0.62, 1.0)],
		["workshop", "workshop", Color(0.36, 0.24, 0.05, 0.92), Color(1.0, 0.86, 0.26)],
	]
	for spec in tab_specs:
		var tid: String = spec[0]
		var icon_name: String = spec[1]
		var bg_col: Color = spec[2]
		var fg_col: Color = spec[3]

		var btn := _make_icon_pill_button("Tab_%s" % tid, bg_col, fg_col * Color(1, 1, 1, 0.55), Vector2(44, 44), 10)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var ic := VectorIcon.new()
		ic.setup(icon_name, fg_col, Color(1.0, 0.90, 0.38), Vector2(24, 24))
		_center_icon_in_button(btn, ic)

		var accent_bar := ColorRect.new()
		accent_bar.color = fg_col
		accent_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		accent_bar.offset_left = 10
		accent_bar.offset_right = -10
		accent_bar.offset_top = -3
		accent_bar.offset_bottom = 0
		accent_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(accent_bar)

		btn.pressed.connect(_on_tab_selected.bind(tid))
		tab_row.add_child(btn)
		_tab_buttons[tid] = btn
		_tab_accent_bars[tid] = accent_bar

	# Single Horizontal 3-Up Visual Upgrade Card Row (all 6 per category reachable via swipe!)
	_card_scroll = ScrollContainer.new()
	_card_scroll.name = "CardScroll"
	_card_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_card_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bot_vbox.add_child(_card_scroll)

	_card_hbox = HBoxContainer.new()
	_card_hbox.add_theme_constant_override("separation", 6)
	_card_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_scroll.add_child(_card_hbox)


func _build_settings_modal(parent: Control) -> void:
	_settings_modal = PanelContainer.new()
	_settings_modal.name = "SettingsModal"
	_settings_modal.set_anchors_preset(Control.PRESET_CENTER)
	_settings_modal.offset_left = -175
	_settings_modal.offset_right = 175
	_settings_modal.offset_top = -286
	_settings_modal.offset_bottom = 286
	_settings_modal.add_theme_stylebox_override("panel", _make_panel_style(Color(0.03, 0.06, 0.13, 0.97), Color(0.24, 0.84, 0.98, 0.80), 14, 14, 12, 2))
	_settings_modal.visible = false
	parent.add_child(_settings_modal)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_settings_modal.add_child(vbox)

	var hdr := HBoxContainer.new()
	vbox.add_child(hdr)

	var title := _make_label("SETTINGS", 18, Color(0.86, 0.96, 1.0))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hdr.add_child(title)

	var btn_close := _make_icon_pill_button("CloseSettingsBtn", Color(0.18, 0.22, 0.34, 0.95), Color(0.50, 0.72, 0.92, 0.7), Vector2(44, 44), 10)
	var x_ic := VectorIcon.new()
	x_ic.setup("close", Color(0.95, 0.98, 1.0), Color.WHITE, Vector2(18, 18))
	_center_icon_in_button(btn_close, x_ic)
	btn_close.pressed.connect(close_settings_modal)
	hdr.add_child(btn_close)

	var btn_resume := _make_touch_button("RESUME", Color(0.08, 0.50, 0.64), Vector2(0, 46), 14, 10)
	btn_resume.name = "ResumeBtn"
	btn_resume.pressed.connect(close_settings_modal)
	vbox.add_child(btn_resume)

	_btn_set_account = _make_touch_button("ACCOUNT: Guest · Local Save", Color(0.10, 0.28, 0.52), Vector2(44, 48), 13, 10)
	_btn_set_account.name = "AccountSettingsBtn"
	_btn_set_account.pressed.connect(open_account_modal)
	vbox.add_child(_btn_set_account)

	_btn_set_sfx = _make_touch_button("SOUND: ON", Color(0.10, 0.32, 0.30), Vector2(0, 44), 13, 10)
	_btn_set_sfx.pressed.connect(_on_mute_pressed)
	vbox.add_child(_btn_set_sfx)

	_btn_set_quality = _make_touch_button("QUALITY: Med", Color(0.14, 0.24, 0.44), Vector2(0, 44), 13, 10)
	_btn_set_quality.pressed.connect(_on_quality_pressed)
	vbox.add_child(_btn_set_quality)

	_btn_set_oled = _make_touch_button("OLED 15 FPS: OFF", Color(0.14, 0.18, 0.30), Vector2(0, 44), 13, 10)
	_btn_set_oled.pressed.connect(_on_oled_pressed)
	vbox.add_child(_btn_set_oled)

	_btn_set_perf = _make_touch_button("PERF HUD: OFF", Color(0.16, 0.20, 0.34), Vector2(0, 44), 13, 10)
	_btn_set_perf.pressed.connect(_on_perf_toggle_pressed)
	vbox.add_child(_btn_set_perf)

	_btn_set_offline = _make_touch_button("OFFLINE CLAIM", Color(0.28, 0.20, 0.52), Vector2(0, 44), 13, 10)
	_btn_set_offline.pressed.connect(_on_open_offline_from_settings)
	vbox.add_child(_btn_set_offline)

	_btn_set_updates = _make_touch_button("CHECK FOR UPDATES · v%s" % AppUpdateCheckerScript.APP_VERSION, Color(0.10, 0.26, 0.42), Vector2(44, 44), 12, 10)
	_btn_set_updates.name = "CheckUpdatesBtn"
	_btn_set_updates.pressed.connect(_on_check_updates_pressed)
	vbox.add_child(_btn_set_updates)

	var btn_restart := _make_touch_button("RESTART RUN", Color(0.50, 0.16, 0.22), Vector2(0, 46), 14, 10)
	btn_restart.name = "RestartRunBtn"
	btn_restart.pressed.connect(_on_restart_pressed)
	vbox.add_child(btn_restart)


func _build_workshop_modal(parent: Control) -> void:
	_workshop_modal = PanelContainer.new()
	_workshop_modal.name = "WorkshopModal"
	_workshop_modal.set_anchors_preset(Control.PRESET_CENTER)
	_workshop_modal.offset_left = -196
	_workshop_modal.offset_right = 196
	_workshop_modal.offset_top = -270
	_workshop_modal.offset_bottom = 270
	_workshop_modal.add_theme_stylebox_override("panel", _make_panel_style(Color(0.03, 0.05, 0.11, 0.97), Color(1.0, 0.82, 0.24, 0.85), 14, 12, 10, 2))
	_workshop_modal.visible = false
	parent.add_child(_workshop_modal)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_workshop_modal.add_child(vbox)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	vbox.add_child(hdr)

	var star_ic := VectorIcon.new()
	star_ic.setup("workshop", Color(1.0, 0.86, 0.26), Color(1, 1, 1), Vector2(24, 24))
	star_ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr.add_child(star_ic)

	_lbl_ws_coins = _make_label("0", 18, Color(1.0, 0.88, 0.30))
	_lbl_ws_coins.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hdr.add_child(_lbl_ws_coins)

	_lbl_ws_best = _make_label("BEST W1", 13, Color(0.58, 0.88, 1.0))
	_lbl_ws_best.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_ws_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lbl_ws_best.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hdr.add_child(_lbl_ws_best)

	var btn_close := _make_icon_pill_button("CloseWorkshopBtn", Color(0.18, 0.22, 0.34, 0.95), Color(1.0, 0.82, 0.24, 0.7), Vector2(44, 44), 10)
	var x_ic := VectorIcon.new()
	x_ic.setup("close", Color(0.95, 0.98, 1.0), Color.WHITE, Vector2(18, 18))
	_center_icon_in_button(btn_close, x_ic)
	btn_close.pressed.connect(close_workshop_modal)
	hdr.add_child(btn_close)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_ws_list_vbox = VBoxContainer.new()
	_ws_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ws_list_vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(_ws_list_vbox)


func _build_gameover_modal(parent: Control) -> void:
	_gameover_panel = PanelContainer.new()
	_gameover_panel.name = "GameOverModal"
	_gameover_panel.set_anchors_preset(Control.PRESET_CENTER)
	_gameover_panel.offset_left = -175
	_gameover_panel.offset_right = 175
	_gameover_panel.offset_top = -135
	_gameover_panel.offset_bottom = 135
	_gameover_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.03, 0.04, 0.09, 0.97), Color(0.96, 0.28, 0.36, 0.90), 14, 14, 12, 2))
	_gameover_panel.visible = false
	parent.add_child(_gameover_panel)

	var go_vbox := VBoxContainer.new()
	go_vbox.add_theme_constant_override("separation", 12)
	_gameover_panel.add_child(go_vbox)

	var go_title := _make_label("CORE BREACHED", 20, Color(1.0, 0.38, 0.44))
	go_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go_vbox.add_child(go_title)

	_lbl_gameover_stats = _make_label("", 14, Color(0.90, 0.95, 1.0))
	_lbl_gameover_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go_vbox.add_child(_lbl_gameover_stats)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	go_vbox.add_child(btn_row)

	var btn_restart := _make_touch_button("PLAY AGAIN", Color(0.08, 0.56, 0.68), Vector2(0, 48), 14, 10)
	btn_restart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_restart.pressed.connect(_on_restart_pressed)
	btn_row.add_child(btn_restart)

	var btn_ws := _make_touch_button("WORKSHOP", Color(0.46, 0.34, 0.06), Vector2(0, 48), 14, 10)
	btn_ws.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_ws.pressed.connect(open_workshop_modal)
	btn_row.add_child(btn_ws)


func _build_offline_modal(parent: Control) -> void:
	_offline_panel = PanelContainer.new()
	_offline_panel.name = "OfflineModal"
	_offline_panel.set_anchors_preset(Control.PRESET_CENTER)
	_offline_panel.offset_left = -188
	_offline_panel.offset_right = 188
	_offline_panel.offset_top = -148
	_offline_panel.offset_bottom = 148
	_offline_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.03, 0.05, 0.12, 0.97), Color(0.58, 0.40, 0.98, 0.88), 14, 14, 12, 2))
	_offline_panel.visible = false
	parent.add_child(_offline_panel)

	var off_vbox := VBoxContainer.new()
	off_vbox.add_theme_constant_override("separation", 10)
	_offline_panel.add_child(off_vbox)

	_lbl_offline_title = _make_label("OFFLINE REWARDS", 17, Color(0.80, 0.66, 1.0))
	_lbl_offline_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	off_vbox.add_child(_lbl_offline_title)

	_lbl_offline_body = _make_label("", 13, Color(0.90, 0.95, 1.0))
	_lbl_offline_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_offline_body.autowrap_mode = TextServer.AUTOWRAP_WORD
	off_vbox.add_child(_lbl_offline_body)

	var off_btns := HBoxContainer.new()
	off_btns.add_theme_constant_override("separation", 8)
	off_vbox.add_child(off_btns)

	var btn_apply := _make_touch_button("CLAIM", Color(0.12, 0.56, 0.40), Vector2(0, 46), 14, 10)
	btn_apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_apply.pressed.connect(_on_offline_apply_pressed)
	off_btns.add_child(btn_apply)

	var btn_cancel := _make_touch_button("CLOSE", Color(0.22, 0.25, 0.34), Vector2(0, 46), 14, 10)
	btn_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_cancel.pressed.connect(_on_offline_dismiss_pressed)
	off_btns.add_child(btn_cancel)


func _build_account_modal(parent: Control) -> void:
	_account_modal = AccountModalScript.new()
	parent.add_child(_account_modal)
	_account_modal.setup_modal(account_manager)
	_account_modal.closed.connect(close_account_modal)
	_account_modal.account_changed.connect(_on_account_changed)


# =============================================================================
# 3-UP CHUNKY VISUAL UPGRADE CARDS (Zero Jargon!)
# =============================================================================
func _icon_color_for_upgrade(uid: String, tab: String) -> Color:
	match uid:
		"damage": return Color(0.24, 0.94, 1.0)
		"attack_speed": return Color(1.0, 0.86, 0.24)
		"crit_chance": return Color(1.0, 0.52, 0.34)
		"crit_factor": return Color(1.0, 0.72, 0.22)
		"range": return Color(0.32, 0.86, 1.0)
		"multishot": return Color(0.68, 0.58, 1.0)
		"max_hp": return Color(0.24, 0.96, 0.64)
		"regen": return Color(0.36, 0.98, 0.78)
		"armor": return Color(0.28, 0.88, 1.0)
		"knockback": return Color(0.46, 0.84, 1.0)
		"lifesteal": return Color(1.0, 0.40, 0.54)
		"cash_bonus": return Color(0.34, 0.96, 0.66)
		"coin_bonus": return Color(1.0, 0.86, 0.26)
		"free_upgrade": return Color(0.84, 0.58, 1.0)
	return Color(1.0, 0.86, 0.26) if tab == "workshop" else Color(0.24, 0.94, 1.0)


func _format_clean_stat(uid: String) -> String:
	match uid:
		"damage": return "%d" % int(round(engine.stat_damage))
		"attack_speed": return "%.1f/s" % engine.stat_attack_speed
		"crit_chance": return "%d%%" % int(round(engine.stat_crit_chance * 100.0))
		"crit_factor": return "%.1f×" % engine.stat_crit_factor
		"range": return "%.1f" % engine.stat_range
		"multishot": return "×%d" % engine.stat_multishot
		"max_hp": return "%d" % int(round(engine.stat_max_hp))
		"regen": return "+%.1f/s" % engine.stat_regen
		"armor": return "%d%%" % int(round(engine.stat_armor * 100.0))
		"knockback": return "%.1f" % engine.stat_knockback
		"lifesteal": return "%.1f%%" % (engine.stat_lifesteal * 100.0)
		"cash_bonus": return "%.1f×" % engine.stat_cash_bonus
		"coin_bonus": return "%.1f×" % engine.stat_coin_bonus
		"free_upgrade": return "%d%%" % int(round(engine.stat_free_upgrade * 100.0))
	return "-"


func _rebuild_upgrade_cards() -> void:
	for child in _card_hbox.get_children():
		child.queue_free()
	_upgrade_cards.clear()

	var is_workshop := (current_tab == "workshop")
	var card_idx := 0
	for def in DefenseEngineScript.UPGRADE_DEFS:
		if not is_workshop and def["tab"] != current_tab:
			continue
		var uid: String = def["id"]
		var ic_col := _icon_color_for_upgrade(uid, def["tab"])

		var card := PanelContainer.new()
		card.name = "Card_%s" % uid
		card.custom_minimum_size = Vector2(142, 96)
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var border := Color(0.86, 0.68, 0.18, 0.58) if is_workshop else Color(0.18, 0.54, 0.72, 0.52)
		card.add_theme_stylebox_override("panel", _make_panel_style(Color(0.04, 0.08, 0.16, 0.94), border, 10, 6, 4))
		_card_hbox.add_child(card)

		var cvbox := VBoxContainer.new()
		cvbox.add_theme_constant_override("separation", 1)
		card.add_child(cvbox)

		# Row 1: Crisp vector icon + tiny Lv N badge
		var top_r := HBoxContainer.new()
		top_r.add_theme_constant_override("separation", 4)
		cvbox.add_child(top_r)

		var v_icon := VectorIcon.new()
		v_icon.setup(uid, ic_col, Color(1.0, 0.90, 0.36), Vector2(18, 18))
		top_r.add_child(v_icon)

		var sp := Control.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_r.add_child(sp)

		var lbl_lv := _make_label("Lv 0", 11, Color(0.66, 0.84, 0.96))
		lbl_lv.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		top_r.add_child(lbl_lv)

		# Row 2: Clean numeric stat ONLY (zero jargon!)
		var lbl_val := _make_label("14", 16, Color(0.95, 0.99, 1.0))
		lbl_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl_val.size_flags_vertical = Control.SIZE_EXPAND_FILL
		lbl_val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cvbox.add_child(lbl_val)

		# Row 3: Chunky >= 44px glowing emerald-gold buy button
		var btn_col := Color(0.46, 0.34, 0.06) if is_workshop else Color(0.08, 0.48, 0.44)
		var btn_buy := _make_touch_button("$12", btn_col, Vector2(126, 44), 14, 9)
		btn_buy.name = "BuyBtn_%d" % card_idx
		btn_buy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn_buy.pressed.connect(_on_upgrade_pressed.bind(uid, is_workshop))
		cvbox.add_child(btn_buy)

		_upgrade_cards.append({
			"uid": uid,
			"is_workshop": is_workshop,
			"card": card,
			"lbl_lv": lbl_lv,
			"lbl_val": lbl_val,
			"btn_buy": btn_buy,
		})
		card_idx += 1

	_card_scroll.scroll_horizontal = 0
	_refresh_upgrade_cards()


func _rebuild_workshop_modal_rows() -> void:
	for ch in _ws_list_vbox.get_children():
		ch.queue_free()
	_ws_modal_rows.clear()

	for def in DefenseEngineScript.UPGRADE_DEFS:
		var uid: String = def["id"]
		var ic_col := _icon_color_for_upgrade(uid, def["tab"])

		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.09, 0.17, 0.95), Color(0.76, 0.60, 0.16, 0.45), 10, 8, 6))
		_ws_list_vbox.add_child(row_panel)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 10)
		row_panel.add_child(hbox)

		var v_icon := VectorIcon.new()
		v_icon.setup(uid, ic_col, Color(1.0, 0.88, 0.30), Vector2(24, 24))
		v_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(v_icon)

		var lbl_stat := _make_label("14", 15, Color(0.95, 0.99, 1.0))
		lbl_stat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl_stat.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hbox.add_child(lbl_stat)

		var lbl_lv := _make_label("Lv 0", 12, Color(0.70, 0.86, 0.98))
		lbl_lv.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hbox.add_child(lbl_lv)

		var btn := _make_touch_button("20", Color(0.46, 0.34, 0.06), Vector2(88, 44), 13, 9)
		btn.pressed.connect(_on_upgrade_pressed.bind(uid, true))
		hbox.add_child(btn)

		_ws_modal_rows.append({
			"uid": uid,
			"lbl_stat": lbl_stat,
			"lbl_lv": lbl_lv,
			"btn": btn,
		})


# =============================================================================
# HUD REFRESH (10 Hz)
# =============================================================================
func _refresh_hud() -> void:
	if engine == null:
		return

	# Wave pill (W1 + tiny golden Boss Crown on boss waves)
	var is_boss_wave := (engine.wave % 10 == 0)
	_lbl_wave.text = "W%d" % engine.wave
	_wave_crown_icon.visible = is_boss_wave
	if is_boss_wave:
		_wave_pill.add_theme_stylebox_override("panel", _make_panel_style(Color(0.26, 0.06, 0.12, 0.92), Color(1.0, 0.82, 0.24, 0.92), 11, 6, 2))
	else:
		_wave_pill.add_theme_stylebox_override("panel", _make_panel_style(Color(0.04, 0.14, 0.24, 0.88), Color(0.20, 0.86, 0.98, 0.65), 11, 6, 2))

	# Inline Emerald+Cyan HP+Shield bar (numeric HP only)
	_hp_bar.max_value = maxf(1.0, engine.stat_max_hp)
	_hp_bar.value = engine.core_hp
	var max_hp_i := int(round(engine.stat_max_hp))
	var cur_hp_i := mini(max_hp_i, maxi(0, int(ceil(engine.core_hp))))
	_lbl_hp.text = "%d" % cur_hp_i

	var shield_tier := 0
	if engine.has_method("get_tower_shield_tier"):
		shield_tier = int(engine.call("get_tower_shield_tier"))
	var hp_border := Color(0.24, 0.96, 1.0, 0.92) if (shield_tier > 0 or engine.shield_flash > 0.05) else Color(0.20, 0.82, 0.78, 0.65)
	_hp_wrap.add_theme_stylebox_override("panel", _make_panel_style(Color(0.04, 0.08, 0.15, 0.92), hp_border, 10, 2, 2))

	# Golden Cash pill
	_lbl_cash.text = "$%d" % int(floor(engine.cash))

	# Speed toggle button
	_btn_speed.text = "%.1f×" % engine.sim_speed if is_equal_approx(engine.sim_speed, 3.5) else "%d×" % int(round(engine.sim_speed))
	if engine.sim_speed > 1.05:
		_btn_speed.add_theme_stylebox_override("normal", _make_panel_style(Color(0.10, 0.46, 0.66, 0.96), Color(0.38, 0.96, 1.0, 0.92), 12, 4, 2))
	else:
		_btn_speed.add_theme_stylebox_override("normal", _make_panel_style(Color(0.08, 0.28, 0.44, 0.90), Color(0.22, 0.74, 0.92, 0.60), 12, 4, 2))

	# Workshop dot indicator if any permanent workshop upgrade is affordable
	var any_ws_affordable := false
	for def in DefenseEngineScript.UPGRADE_DEFS:
		var uid: String = def["id"]
		if not engine.is_upgrade_maxed(uid) and engine.workshop_coins >= engine.get_workshop_upgrade_cost(uid):
			any_ws_affordable = true
			break
	_workshop_dot.visible = any_ws_affordable

	# Title Sound icon sync
	if _title_sound_icon != null:
		var want_id := "sound_off" if audio_synth.muted else "sound_on"
		if _title_sound_icon.icon_id != want_id:
			_title_sound_icon.icon_id = want_id
			_title_sound_icon.queue_redraw()

	# Settings modal labels
	if _btn_set_account != null and account_manager != null:
		_btn_set_account.text = "ACCOUNT: %s" % account_manager.get_compact_status_text()
	if _btn_title_account != null and account_manager != null:
		_btn_title_account.refresh_from_manager(account_manager)
	_btn_set_sfx.text = "SOUND: OFF" if audio_synth.muted else "SOUND: ON"
	_btn_set_quality.text = "QUALITY: %s" % QUALITY_NAMES[renderer_3d.quality_preset]
	_btn_set_oled.text = "OLED 15 FPS: %s" % ("ON" if renderer_3d.oled_dimmer else "OFF")
	_btn_set_perf.text = "PERF HUD: %s" % ("ON" if _show_perf_pill else "OFF")
	_btn_set_offline.text = "OFFLINE CLAIM (READY)" if not _pending_offline_report.is_empty() else "OFFLINE CLAIM"
	if _btn_set_updates != null and update_checker != null:
		_btn_set_updates.text = update_checker.get_settings_button_text()
	if _title_update_banner != null and update_checker != null:
		_title_update_banner.sync_from_checker(update_checker)

	# Optional Perf pill (only updated & visible if user explicitly opted in!)
	if _show_perf_pill and _state == STATE_PLAYING:
		_perf_pill.visible = true
		var fps := Engine.get_frames_per_second()
		var total_draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var draws_3d := renderer_3d.get_active_3d_draw_calls()
		_lbl_bench.text = "FPS:%d | %.1fms | 3D:%d DC (Tot:%d) | E:%d | Sim:%.2fms" % [
			fps, _ema_frame_ms, draws_3d, total_draws, engine.active_enemy_count, _last_sim_ms
		]
	else:
		_perf_pill.visible = false

	# Workshop modal refresh if open
	if _workshop_modal.visible:
		_lbl_ws_coins.text = "%d" % int(floor(engine.workshop_coins))
		_lbl_ws_best.text = "BEST W%d" % engine.best_wave
		for r in _ws_modal_rows:
			var uid: String = r["uid"]
			(r["lbl_stat"] as Label).text = _format_clean_stat(uid)
			(r["lbl_lv"] as Label).text = "Lv %d" % int(engine.workshop_levels[uid])
			var b: Button = r["btn"]
			if engine.is_upgrade_maxed(uid):
				b.text = "MAX"
				b.disabled = true
			else:
				var c := engine.get_workshop_upgrade_cost(uid)
				b.text = "%d" % int(c)
				b.disabled = engine.workshop_coins < c

	# Game Over trigger
	if _state == STATE_PLAYING and engine.game_over:
		_state = STATE_GAMEOVER
		engine.save_persistent()
		if account_manager != null and account_manager.is_signed_in():
			account_manager.sync_now()
		_lbl_gameover_stats.text = "W%d  (BEST W%d)\n%d KILLS   +%d" % [
			engine.wave,
			engine.best_wave,
			engine.run_kills,
			int(round(engine.run_coins_earned)),
		]
		_gameover_panel.visible = true
		_modal_backdrop.visible = true

	# Tab highlight & active underline bar
	for tid_v in _tab_buttons.keys():
		var tid := str(tid_v)
		var btn: Button = _tab_buttons[tid]
		var bar: ColorRect = _tab_accent_bars[tid]
		var active: bool = (tid == current_tab)
		btn.modulate = Color(1.14, 1.14, 1.18, 1.0) if active else Color(0.68, 0.74, 0.84, 0.88)
		bar.visible = active

	_refresh_upgrade_cards()


func _refresh_upgrade_cards() -> void:
	for card in _upgrade_cards:
		var uid: String = card["uid"]
		var is_workshop: bool = bool(card["is_workshop"])
		var lbl_lv: Label = card["lbl_lv"]
		var lbl_val: Label = card["lbl_val"]
		var btn_buy: Button = card["btn_buy"]
		var panel: PanelContainer = card["card"]

		var total_lv := engine.get_total_level(uid)
		lbl_lv.text = "Lv %d" % total_lv
		lbl_val.text = _format_clean_stat(uid)

		if engine.is_upgrade_maxed(uid):
			btn_buy.text = "MAX"
			btn_buy.disabled = true
			panel.modulate = Color(0.84, 0.88, 0.94, 0.9)
		elif is_workshop:
			var cost := engine.get_workshop_upgrade_cost(uid)
			var can_buy := engine.workshop_coins >= cost
			btn_buy.text = "%d" % int(cost)
			btn_buy.disabled = not can_buy
			_style_buy_button(btn_buy, can_buy, true)
			panel.modulate = Color(1.06, 1.04, 0.98, 1.0) if can_buy else Color(0.82, 0.84, 0.90, 0.95)
		else:
			var cost := engine.get_cash_upgrade_cost(uid)
			var can_buy := (not engine.game_over) and (engine.cash >= cost)
			btn_buy.text = "$%d" % int(cost)
			btn_buy.disabled = not can_buy
			_style_buy_button(btn_buy, can_buy, false)
			panel.modulate = Color(1.04, 1.06, 1.04, 1.0) if can_buy else Color(0.82, 0.84, 0.90, 0.95)


func _style_buy_button(btn: Button, affordable: bool, is_workshop: bool) -> void:
	if affordable:
		if is_workshop:
			btn.add_theme_stylebox_override("normal", _make_panel_style(Color(0.58, 0.42, 0.06, 0.98), Color(1.0, 0.90, 0.36, 0.95), 9, 6, 4))
			btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.86))
		else:
			btn.add_theme_stylebox_override("normal", _make_panel_style(Color(0.08, 0.54, 0.42, 0.98), Color(0.56, 0.98, 0.68, 0.95), 9, 6, 4))
			btn.add_theme_color_override("font_color", Color(0.98, 1.0, 0.94))
	else:
		btn.add_theme_stylebox_override("normal", _make_panel_style(Color(0.08, 0.12, 0.20, 0.82), Color(0.20, 0.28, 0.38, 0.45), 9, 6, 4))
		btn.add_theme_color_override("font_color", Color(0.52, 0.60, 0.72))


# =============================================================================
# OFFLINE PROGRESS HELPER (Accessible cleanly via Settings Modal)
# =============================================================================
func _prepare_pending_offline_report() -> void:
	if engine.pending_offline_elapsed_sec < DefenseEngineScript.MIN_OFFLINE_CLAIM_SEC:
		return
	var report := engine.build_pending_offline_report()
	engine.pending_offline_elapsed_sec = 0.0
	if not report.is_empty():
		_pending_offline_report = report


func _on_open_offline_from_settings() -> void:
	_settings_modal.visible = false
	if _pending_offline_report.is_empty():
		_lbl_offline_title.text = "OFFLINE REWARDS"
		_lbl_offline_body.text = "No offline time banked yet.\nProgress accumulates automatically while away."
	else:
		var report := _pending_offline_report
		var away_str := _format_duration(float(report["elapsed_requested_sec"]))
		_lbl_offline_title.text = "WELCOME BACK (%s)" % away_str
		_lbl_offline_body.text = "W%d -> W%d  (+%d)\n+$%d   +%d" % [
			int(report["start_wave"]),
			int(report["end_wave"]),
			int(report["waves_cleared"]),
			int(report["cash_earned"]),
			int(report["coins_earned"]),
		]
	_offline_panel.visible = true
	_modal_backdrop.visible = true


func _format_duration(sec: float) -> String:
	var total_min := int(floor(sec / 60.0))
	var hrs := total_min / 60
	var mins := total_min % 60
	if hrs > 0:
		return "%dh %dm" % [hrs, mins]
	return "%dm" % maxi(1, mins)


# =============================================================================
# SIGNAL HANDLERS
# =============================================================================
func _on_speed_pressed() -> void:
	toggle_speed()


func _on_quality_pressed() -> void:
	var next_q := (renderer_3d.quality_preset + 1) % 3
	renderer_3d.set_quality(next_q)
	engine.pref_quality = next_q
	engine.save_persistent()
	_refresh_hud()


func _on_oled_pressed() -> void:
	var next_oled := not renderer_3d.oled_dimmer
	renderer_3d.set_oled_dimmer(next_oled)
	engine.pref_oled_dimmer = next_oled
	engine.save_persistent()
	_refresh_hud()


func _on_mute_pressed() -> void:
	var next_m := not audio_synth.muted
	audio_synth.set_muted(next_m)
	engine.pref_muted = next_m
	engine.save_persistent()
	_refresh_hud()


func _on_perf_toggle_pressed() -> void:
	_show_perf_pill = not _show_perf_pill
	_perf_pill.visible = _show_perf_pill and (_state == STATE_PLAYING)
	_apply_safe_area_insets()
	_refresh_hud()


func _on_tab_selected(tab_id: String) -> void:
	current_tab = tab_id
	_rebuild_upgrade_cards()
	_refresh_hud()


func _try_buy_upgrade(uid: String, is_workshop: bool) -> bool:
	var ok := false
	if is_workshop:
		ok = engine.buy_workshop_upgrade(uid)
		if ok:
			engine.save_persistent()
			if account_manager != null and account_manager.is_signed_in():
				account_manager.sync_now()
	else:
		ok = engine.buy_run_upgrade(uid)
		if ok:
			_local_run_upgrades += 1
	if ok:
		_refresh_hud()
	return ok


func _on_upgrade_pressed(uid: String, is_workshop: bool) -> void:
	_try_buy_upgrade(uid, is_workshop)


func _on_restart_pressed() -> void:
	_close_all_modals()
	_state = STATE_PLAYING
	_local_play_time = 0.0
	_local_run_upgrades = 0
	engine.start_new_run()
	engine.paused = false
	_sync_coin_arc_seq()
	if _overlay_2d != null:
		_overlay_2d.clear_all()
	_title_root.visible = false
	_top_panel.visible = true
	_bot_panel.visible = true
	_rebuild_upgrade_cards()
	_refresh_hud()


func _on_offline_apply_pressed() -> void:
	if not _pending_offline_report.is_empty():
		engine.apply_offline_report(_pending_offline_report, true)
		_pending_offline_report.clear()
		if account_manager != null and account_manager.is_signed_in():
			account_manager.sync_now()
	_offline_panel.visible = false
	_update_modal_backdrop_and_pause()
	_refresh_hud()


func _on_account_changed() -> void:
	if _btn_title_account != null and account_manager != null:
		_btn_title_account.refresh_from_manager(account_manager)
	_rebuild_upgrade_cards()
	if _workshop_modal != null and _workshop_modal.visible:
		_rebuild_workshop_modal_rows()
	_refresh_hud()


# =============================================================================
# GAME ACCOUNT SAVE ADAPTER (Preserves user://aegiscore_save.json + Live Reload)
# =============================================================================
func _account_read_local() -> Dictionary:
	if engine == null:
		return {}
	return {
		"version": 1,
		"workshop_coins": engine.workshop_coins,
		"workshop_levels": engine.workshop_levels.duplicate(true),
		"best_wave": engine.best_wave,
		"total_kills": engine.total_kills,
		"total_runs": engine.total_runs,
		"pref_quality": engine.pref_quality,
		"pref_oled_dimmer": engine.pref_oled_dimmer,
		"pref_muted": engine.pref_muted,
		"last_saved_unix": engine.last_saved_unix,
	}


func _account_write_local(data: Dictionary) -> void:
	if engine == null:
		return
	var clean := _account_sanitize(data)
	engine.workshop_coins = float(clean["workshop_coins"])
	engine.best_wave = int(clean["best_wave"])
	engine.total_kills = int(clean["total_kills"])
	engine.total_runs = int(clean["total_runs"])
	engine.pref_quality = int(clean["pref_quality"])
	engine.pref_oled_dimmer = bool(clean["pref_oled_dimmer"])
	engine.pref_muted = bool(clean["pref_muted"])
	engine.last_saved_unix = int(clean["last_saved_unix"])
	var wl: Dictionary = clean["workshop_levels"]
	for def in DefenseEngineScript.UPGRADE_DEFS:
		var uid: String = def["id"]
		engine.workshop_levels[uid] = int(wl.get(uid, 0))
	engine.recompute_stats()
	engine.core_hp = minf(engine.stat_max_hp, maxf(engine.core_hp, engine.stat_max_hp))
	if renderer_3d != null:
		renderer_3d.set_quality(engine.pref_quality)
		renderer_3d.set_oled_dimmer(engine.pref_oled_dimmer)
	if audio_synth != null:
		audio_synth.set_muted(engine.pref_muted)
	engine.save_persistent()
	_refresh_hud()


func _account_sanitize(raw: Dictionary) -> Dictionary:
	var wl_out: Dictionary = {}
	var raw_wl: Variant = raw.get("workshop_levels", {})
	for def in DefenseEngineScript.UPGRADE_DEFS:
		var uid: String = def["id"]
		var max_lv: int = int(def["max_lv"])
		var lv := 0
		if raw_wl is Dictionary:
			lv = clampi(int((raw_wl as Dictionary).get(uid, 0)), 0, max_lv)
		wl_out[uid] = lv
	return {
		"version": 1,
		"workshop_coins": maxf(0.0, float(raw.get("workshop_coins", 0.0))),
		"workshop_levels": wl_out,
		"best_wave": maxi(1, int(raw.get("best_wave", 1))),
		"total_kills": maxi(0, int(raw.get("total_kills", 0))),
		"total_runs": maxi(0, int(raw.get("total_runs", 0))),
		"pref_quality": clampi(int(raw.get("pref_quality", 1)), 0, 2),
		"pref_oled_dimmer": bool(raw.get("pref_oled_dimmer", false)),
		"pref_muted": bool(raw.get("pref_muted", false)),
		"last_saved_unix": maxi(0, int(raw.get("last_saved_unix", 0))),
	}


func _account_summarize(data: Dictionary) -> Dictionary:
	var best_w := maxi(1, int(data.get("best_wave", 1)))
	var coins := maxf(0.0, float(data.get("workshop_coins", 0.0)))
	var kills := maxi(0, int(data.get("total_kills", 0)))
	var total_ws := 0
	var wl: Variant = data.get("workshop_levels", {})
	if wl is Dictionary:
		for v in (wl as Dictionary).values():
			total_ws += maxi(0, int(v))
	var score := float(best_w) * 1000.0 + float(total_ws) * 120.0 + coins + float(kills) * 0.5
	return {
		"level_label": "W%d" % best_w,
		"currency_label": "%d Coins" % int(floor(coins)),
		"secondary_label": "%d Kills" % kills,
		"progress_score": score,
	}


func _account_merge(local_save: Dictionary, remote_save: Dictionary) -> Dictionary:
	var l := _account_sanitize(local_save)
	var r := _account_sanitize(remote_save)
	var merged_wl: Dictionary = {}
	for def in DefenseEngineScript.UPGRADE_DEFS:
		var uid: String = def["id"]
		merged_wl[uid] = maxi(int(l["workshop_levels"].get(uid, 0)), int(r["workshop_levels"].get(uid, 0)))
	return {
		"version": 1,
		"workshop_coins": maxf(float(l["workshop_coins"]), float(r["workshop_coins"])),
		"workshop_levels": merged_wl,
		"best_wave": maxi(int(l["best_wave"]), int(r["best_wave"])),
		"total_kills": maxi(int(l["total_kills"]), int(r["total_kills"])),
		"total_runs": maxi(int(l["total_runs"]), int(r["total_runs"])),
		"pref_quality": int(l["pref_quality"]),
		"pref_oled_dimmer": bool(l["pref_oled_dimmer"]),
		"pref_muted": bool(l["pref_muted"]),
		"last_saved_unix": maxi(int(l["last_saved_unix"]), int(r["last_saved_unix"])),
	}


func _on_offline_dismiss_pressed() -> void:
	_offline_panel.visible = false
	_update_modal_backdrop_and_pause()
	_refresh_hud()


# =============================================================================
# STYLE & BUTTON HELPERS
# =============================================================================
func _center_icon_in_button(btn: Button, icon: VectorIcon) -> void:
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(icon)
	btn.add_child(cc)


func _make_icon_pill_button(btn_name: String, bg_col: Color, border_col: Color, min_sz: Vector2 = Vector2(44, 44), radius: int = 12) -> Button:
	var btn := Button.new()
	btn.name = btn_name
	btn.text = ""
	btn.custom_minimum_size = min_sz
	btn.add_theme_stylebox_override("normal", _make_panel_style(bg_col, border_col, radius, 4, 4))
	btn.add_theme_stylebox_override("hover", _make_panel_style(bg_col.lightened(0.14), border_col.lightened(0.25), radius, 4, 4))
	btn.add_theme_stylebox_override("pressed", _make_panel_style(bg_col.darkened(0.16), border_col.lightened(0.35), radius, 4, 4))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn


func _make_label(text: String, font_size: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_touch_button(text: String, bg_col: Color, min_sz: Vector2 = Vector2(44, 44), font_sz: int = 13, radius: int = 8) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = min_sz
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.add_theme_color_override("font_color", Color(0.96, 0.99, 1.0))
	btn.add_theme_stylebox_override("normal", _make_panel_style(bg_col, bg_col.lightened(0.35), radius, 6, 4))
	btn.add_theme_stylebox_override("hover", _make_panel_style(bg_col.lightened(0.14), bg_col.lightened(0.45), radius, 6, 4))
	btn.add_theme_stylebox_override("pressed", _make_panel_style(bg_col.darkened(0.18), bg_col.lightened(0.50), radius, 6, 4))
	btn.add_theme_stylebox_override("disabled", _make_panel_style(Color(0.08, 0.11, 0.18, 0.76), Color(0.18, 0.24, 0.34, 0.42), radius, 6, 4))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn


func _make_panel_style(bg: Color, border: Color, radius: int = 8, pad_x: int = 7, pad_y: int = 5, border_w: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _on_update_status_changed(_snapshot: Dictionary) -> void:
	if _btn_set_updates != null and update_checker != null:
		_btn_set_updates.text = update_checker.get_settings_button_text()
	if _title_update_banner != null and update_checker != null:
		_title_update_banner.sync_from_checker(update_checker)


func _on_check_updates_pressed() -> void:
	if update_checker == null:
		return
	if update_checker.has_pending_update():
		update_checker.open_store_url()
	else:
		update_checker.check_for_updates(true)


func _on_update_now_pressed() -> void:
	if update_checker != null:
		update_checker.open_store_url()


func _on_update_later_pressed() -> void:
	if update_checker != null:
		update_checker.snooze_version()
