extends Node

## Main controller for AegisCore 3D (Godot 4.7.2).
## Connects DefenseEngine (pooled 60Hz sim + sub-frame interpolation),
## AegisRenderer3D (MultiMesh 3D + starfield), AudioSynth (procedural SFX),
## DisplayServer safe-area insets, >=44px Android touch HUD, returning-player
## offline progress claim, and zero-alloc floating combat popups.

const DefenseEngineScript := preload("res://scripts/defense_engine.gd")
const AegisRenderer3DScript := preload("res://scripts/aegis_renderer_3d.gd")
const AudioSynthScript := preload("res://scripts/audio_synth.gd")

const QUALITY_NAMES: Array[String] = ["Low", "Med", "High"]
const POPUP_POOL_SIZE := 18
const TOP_HUD_HEIGHT := 106.0
const BOT_HUD_HEIGHT := 228.0
const AUTOSAVE_INTERVAL_SEC := 30.0

var engine: DefenseEngineScript
var renderer_3d: AegisRenderer3DScript
var audio_synth: AudioSynthScript

# HUD State
var current_tab: String = "offense" # offense, defense, utility, workshop
var _hud_refresh_accum: float = 0.0
var _autosave_accum: float = 0.0
var _ema_frame_ms: float = 16.67
var _last_sim_ms: float = 0.0
var _show_perf_pill: bool = false
var _pending_offline_report: Dictionary = {}

# Safe-area insets (viewport units)
var _safe_top: float = 0.0
var _safe_bottom: float = 0.0
var _safe_left: float = 0.0
var _safe_right: float = 0.0

# UI References
var _ui_layer: CanvasLayer
var _popup_root: Control
var _top_panel: PanelContainer
var _bot_panel: PanelContainer
var _perf_pill: PanelContainer
var _lbl_wave: Label
var _lbl_cash: Label
var _lbl_coins: Label
var _lbl_hp: Label
var _hp_bar: ProgressBar
var _lbl_bench: Label
var _lbl_banner: Label

var _btn_speed: Button
var _btn_quality: Button
var _btn_oled: Button
var _btn_mute: Button
var _btn_perf: Button

var _tab_buttons: Dictionary = {}
var _upgrade_grid: GridContainer
var _upgrade_cards: Array[Dictionary] = []

var _gameover_panel: PanelContainer
var _lbl_gameover_stats: Label
var _offline_panel: PanelContainer
var _lbl_offline_title: Label
var _lbl_offline_body: Label

# Zero-alloc floating combat popup pool
var _popup_labels: Array[Label] = []
var _popup_world_pos: Array[Vector3] = []
var _popup_age: PackedFloat32Array = PackedFloat32Array()
var _popup_life: PackedFloat32Array = PackedFloat32Array()
var _popup_active: PackedByteArray = PackedByteArray()
var _popup_cursor: int = 0


func _ready() -> void:
	engine = DefenseEngineScript.new()
	engine.load_persistent()
	engine.start_new_run()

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

	_build_hud()
	_apply_safe_area_insets()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_apply_safe_area_insets)

	_rebuild_upgrade_cards()
	_refresh_hud()
	_check_returning_offline_earnings()


func _notification(what: int) -> void:
	if engine == null:
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_CLOSE_REQUEST:
		engine.save_persistent()


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	engine.step_frame(delta)
	var t1 := Time.get_ticks_usec()
	_last_sim_ms = float(t1 - t0) / 1000.0

	# Drain audio queue
	var ev := engine.pop_audio_event()
	while ev != DefenseEngineScript.SFX_NONE:
		audio_synth.play_event(ev)
		ev = engine.pop_audio_event()

	# Sync 3D MultiMeshes & articulated turret with sub-frame alpha interpolation
	renderer_3d.sync_from_engine(engine, delta)

	# Drain & animate floating damage/coin popups
	_drain_and_update_popups(delta)

	# Periodic autosave for Android crash/kill resilience
	if not engine.game_over:
		_autosave_accum += delta
		if _autosave_accum >= AUTOSAVE_INTERVAL_SEC:
			_autosave_accum = 0.0
			engine.save_persistent()

	# Smooth frame time EMA & update HUD at ~10 Hz to keep 2D UI draw overhead tiny
	_ema_frame_ms = lerpf(_ema_frame_ms, delta * 1000.0, 0.14)
	_hud_refresh_accum += delta
	if _hud_refresh_accum >= 0.10:
		_hud_refresh_accum = 0.0
		_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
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

	if is_tap and not engine.game_over and not _offline_panel.visible:
		var deck_pos := renderer_3d.screen_to_deck(tap_pos)
		if deck_pos.length() <= DefenseEngineScript.WORLD_RADIUS + 2.0:
			engine.select_priority_target_near(deck_pos.x, deck_pos.y, 3.4)


func _check_returning_offline_earnings() -> void:
	if engine.pending_offline_elapsed_sec < DefenseEngineScript.MIN_OFFLINE_CLAIM_SEC:
		return
	var report := engine.build_pending_offline_report()
	engine.pending_offline_elapsed_sec = 0.0
	if report.is_empty():
		return
	_pending_offline_report = report
	var elapsed_sec := float(report["elapsed_requested_sec"])
	var budget_sec := float(report["budget_sec"])
	var away_str := _format_duration(elapsed_sec)
	var cap_note := " (capped at 12h)" if bool(report["was_capped"]) else ""
	var status_str := "SURVIVED (HP %d)" % int(report["end_hp"]) if bool(report["survived"]) else "CORE BREACHED"
	_lbl_offline_title.text = "WELCOME BACK — OFFLINE EARNINGS"
	_lbl_offline_body.text = (
		"Away %s%s  (Sim %.0fs):\n"
		+ "Wave: %d -> %d (+%d cleared)\n"
		+ "Status: %s\n"
		+ "Enemies Destroyed: %d\n"
		+ "Cash Earned: +$%d\n"
		+ "Workshop Coins: +%d\n"
		+ "Free Upgrades Procced: +%d"
	) % [
		away_str,
		cap_note,
		budget_sec,
		int(report["start_wave"]),
		int(report["end_wave"]),
		int(report["waves_cleared"]),
		status_str,
		int(report["enemies_destroyed"]),
		int(report["cash_earned"]),
		int(report["coins_earned"]),
		int(report["free_upgrades_triggered"]),
	]
	_offline_panel.visible = true


func _format_duration(sec: float) -> String:
	var total_min := int(floor(sec / 60.0))
	var hrs := total_min / 60
	var mins := total_min % 60
	if hrs > 0:
		return "%dh %dm" % [hrs, mins]
	return "%dm" % maxi(1, mins)


# =============================================================================
# DISPLAY SAFE-AREA INSETS (Android edge-to-edge / cutout / gesture bar)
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
			# Only apply cutouts if safe_rect actually lies within window bounds
			if safe_rect.size.x <= win_size.x and safe_rect.size.y <= win_size.y:
				_safe_left = maxf(0.0, float(safe_rect.position.x) * sx)
				_safe_top = maxf(0.0, float(safe_rect.position.y) * sy)
				_safe_right = maxf(0.0, float(win_size.x - (safe_rect.position.x + safe_rect.size.x)) * sx)
				_safe_bottom = maxf(0.0, float(win_size.y - (safe_rect.position.y + safe_rect.size.y)) * sy)

	if _top_panel != null:
		_top_panel.offset_left = 6.0 + _safe_left
		_top_panel.offset_right = -6.0 - _safe_right
		_top_panel.offset_top = 6.0 + _safe_top
		_top_panel.offset_bottom = 6.0 + _safe_top + TOP_HUD_HEIGHT

	if _perf_pill != null:
		_perf_pill.offset_left = 10.0 + _safe_left
		_perf_pill.offset_right = -10.0 - _safe_right
		_perf_pill.offset_top = 10.0 + _safe_top + TOP_HUD_HEIGHT
		_perf_pill.offset_bottom = 32.0 + _safe_top + TOP_HUD_HEIGHT

	if _lbl_banner != null:
		var banner_y := 12.0 + _safe_top + TOP_HUD_HEIGHT + (24.0 if _show_perf_pill else 0.0)
		_lbl_banner.offset_top = banner_y
		_lbl_banner.offset_bottom = banner_y + 24.0

	if _bot_panel != null:
		_bot_panel.offset_left = 6.0 + _safe_left
		_bot_panel.offset_right = -6.0 - _safe_right
		_bot_panel.offset_bottom = -6.0 - _safe_bottom
		_bot_panel.offset_top = -6.0 - _safe_bottom - BOT_HUD_HEIGHT


# =============================================================================
# DARK-OLED PORTRAIT HUD CONSTRUCTION (480x854, >=44px touch targets)
# =============================================================================
func _build_hud() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "HUDLayer"
	add_child(_ui_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(root)

	# --- FLOATING COMBAT POPUP LAYER (behind modals, mouse-transparent) ---
	_popup_root = Control.new()
	_popup_root.name = "FloatingPopups"
	_popup_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_popup_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_popup_root)
	_init_popup_pool()

	# --- COMPACT TOP HUD BAR ---
	_top_panel = PanelContainer.new()
	_top_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top_panel.offset_left = 6
	_top_panel.offset_right = -6
	_top_panel.offset_top = 6
	_top_panel.offset_bottom = 6 + TOP_HUD_HEIGHT
	_top_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.02, 0.04, 0.08, 0.86), Color(0.13, 0.72, 0.88, 0.48)))
	root.add_child(_top_panel)

	var top_vbox := VBoxContainer.new()
	top_vbox.add_theme_constant_override("separation", 4)
	_top_panel.add_child(top_vbox)

	# Row 1: Wave | Cash $ | Workshop Coins
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	top_vbox.add_child(row1)

	_lbl_wave = _make_label("W1 (Best 1)", 14, Color(0.22, 0.90, 1.0))
	_lbl_wave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(_lbl_wave)

	_lbl_cash = _make_label("$40", 14, Color(0.24, 0.92, 0.62))
	_lbl_cash.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row1.add_child(_lbl_cash)

	_lbl_coins = _make_label("COINS 0", 14, Color(0.98, 0.82, 0.22))
	_lbl_coins.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_coins.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row1.add_child(_lbl_coins)

	# Row 2: HP Bar
	var hp_row := HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 8)
	top_vbox.add_child(hp_row)

	_hp_bar = ProgressBar.new()
	_hp_bar.custom_minimum_size = Vector2(0, 14)
	_hp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hp_bar.show_percentage = false
	_hp_bar.add_theme_stylebox_override("background", _make_panel_style(Color(0.06, 0.09, 0.15, 0.95), Color(0.18, 0.28, 0.40, 0.5), 4))
	_hp_bar.add_theme_stylebox_override("fill", _make_panel_style(Color(0.14, 0.82, 0.68, 0.95), Color(0.22, 0.95, 0.82, 0.8), 4))
	hp_row.add_child(_hp_bar)

	_lbl_hp = _make_label("160/160 HP", 11, Color(0.85, 0.95, 1.0))
	hp_row.add_child(_lbl_hp)

	# Row 3: Android Touch-Friendly Controls (all >= 44px tall)
	var ctrl_row := HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 5)
	top_vbox.add_child(ctrl_row)

	_btn_speed = _make_touch_button("1x", Color(0.10, 0.34, 0.48))
	_btn_speed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_speed.pressed.connect(_on_speed_pressed)
	ctrl_row.add_child(_btn_speed)

	_btn_quality = _make_touch_button("Med", Color(0.16, 0.24, 0.44))
	_btn_quality.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_quality.pressed.connect(_on_quality_pressed)
	ctrl_row.add_child(_btn_quality)

	_btn_oled = _make_touch_button("OLED", Color(0.14, 0.16, 0.24))
	_btn_oled.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_oled.pressed.connect(_on_oled_pressed)
	ctrl_row.add_child(_btn_oled)

	_btn_mute = _make_touch_button("SFX", Color(0.14, 0.28, 0.26))
	_btn_mute.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mute.pressed.connect(_on_mute_pressed)
	ctrl_row.add_child(_btn_mute)

	_btn_perf = _make_touch_button("PERF", Color(0.18, 0.20, 0.32))
	_btn_perf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_perf.pressed.connect(_on_perf_toggle_pressed)
	ctrl_row.add_child(_btn_perf)

	# --- OPTIONAL FLOATING TELEMETRY PILL (off by default for clean viewport) ---
	_perf_pill = PanelContainer.new()
	_perf_pill.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_perf_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_perf_pill.add_theme_stylebox_override("panel", _make_panel_style(Color(0.015, 0.03, 0.06, 0.78), Color(0.16, 0.56, 0.72, 0.35), 6))
	_perf_pill.visible = _show_perf_pill
	root.add_child(_perf_pill)

	_lbl_bench = _make_label("FPS 120 | 8.3ms | 3D:14 DC | Enemies:0", 11, Color(0.72, 0.88, 0.98))
	_lbl_bench.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_perf_pill.add_child(_lbl_bench)

	# --- FLOATING EVENT BANNER ---
	_lbl_banner = _make_label("", 13, Color(0.98, 0.88, 0.32))
	_lbl_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_lbl_banner.offset_top = 118
	_lbl_banner.offset_bottom = 142
	_lbl_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lbl_banner.visible = false
	root.add_child(_lbl_banner)

	# --- COMPACT BOTTOM UPGRADE DRAWER (228px, >=44px tabs & buy targets) ---
	_bot_panel = PanelContainer.new()
	_bot_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_bot_panel.offset_left = 6
	_bot_panel.offset_right = -6
	_bot_panel.offset_top = -6 - BOT_HUD_HEIGHT
	_bot_panel.offset_bottom = -6
	_bot_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.02, 0.035, 0.075, 0.90), Color(0.14, 0.58, 0.78, 0.45)))
	root.add_child(_bot_panel)

	var bot_vbox := VBoxContainer.new()
	bot_vbox.add_theme_constant_override("separation", 6)
	_bot_panel.add_child(bot_vbox)

	# Tab Bar (44px tall)
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 5)
	bot_vbox.add_child(tab_row)

	var tabs := [
		["offense", "OFFENSE", Color(0.10, 0.45, 0.58)],
		["defense", "DEFENSE", Color(0.08, 0.44, 0.36)],
		["utility", "UTILITY", Color(0.32, 0.20, 0.54)],
		["workshop", "WORKSHOP", Color(0.52, 0.38, 0.08)],
	]
	for t in tabs:
		var tid: String = t[0]
		var btn := _make_touch_button(t[1], t[2])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 44)
		btn.pressed.connect(_on_tab_selected.bind(tid))
		tab_row.add_child(btn)
		_tab_buttons[tid] = btn

	# Scrollable 2-Column Upgrade Grid
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bot_vbox.add_child(scroll)

	_upgrade_grid = GridContainer.new()
	_upgrade_grid.columns = 2
	_upgrade_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_upgrade_grid.add_theme_constant_override("h_separation", 6)
	_upgrade_grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(_upgrade_grid)

	# --- GAME OVER MODAL ---
	_gameover_panel = PanelContainer.new()
	_gameover_panel.set_anchors_preset(Control.PRESET_CENTER)
	_gameover_panel.offset_left = -185
	_gameover_panel.offset_right = 185
	_gameover_panel.offset_top = -130
	_gameover_panel.offset_bottom = 105
	_gameover_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.03, 0.04, 0.09, 0.96), Color(0.95, 0.28, 0.34, 0.85), 10))
	_gameover_panel.visible = false
	root.add_child(_gameover_panel)

	var go_vbox := VBoxContainer.new()
	go_vbox.add_theme_constant_override("separation", 10)
	_gameover_panel.add_child(go_vbox)

	var go_title := _make_label("AEGIS CORE BREACHED", 18, Color(0.98, 0.34, 0.40))
	go_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go_vbox.add_child(go_title)

	_lbl_gameover_stats = _make_label("", 13, Color(0.86, 0.92, 0.98))
	_lbl_gameover_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go_vbox.add_child(_lbl_gameover_stats)

	var btn_restart := _make_touch_button("DEPLOY NEW RUN", Color(0.12, 0.56, 0.70))
	btn_restart.custom_minimum_size = Vector2(0, 48)
	btn_restart.pressed.connect(_on_restart_pressed)
	go_vbox.add_child(btn_restart)

	# --- RETURNING-PLAYER OFFLINE EARNINGS MODAL ---
	_offline_panel = PanelContainer.new()
	_offline_panel.set_anchors_preset(Control.PRESET_CENTER)
	_offline_panel.offset_left = -200
	_offline_panel.offset_right = 200
	_offline_panel.offset_top = -160
	_offline_panel.offset_bottom = 135
	_offline_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.03, 0.05, 0.11, 0.97), Color(0.55, 0.38, 0.96, 0.85), 10))
	_offline_panel.visible = false
	root.add_child(_offline_panel)

	var off_vbox := VBoxContainer.new()
	off_vbox.add_theme_constant_override("separation", 10)
	_offline_panel.add_child(off_vbox)

	_lbl_offline_title = _make_label("WELCOME BACK — OFFLINE EARNINGS", 15, Color(0.75, 0.58, 1.0))
	_lbl_offline_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	off_vbox.add_child(_lbl_offline_title)

	_lbl_offline_body = _make_label("", 12, Color(0.88, 0.94, 1.0))
	_lbl_offline_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_offline_body.autowrap_mode = TextServer.AUTOWRAP_WORD
	off_vbox.add_child(_lbl_offline_body)

	var off_btns := HBoxContainer.new()
	off_btns.add_theme_constant_override("separation", 8)
	off_vbox.add_child(off_btns)

	var btn_apply := _make_touch_button("CLAIM REWARDS", Color(0.14, 0.58, 0.42))
	btn_apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_apply.custom_minimum_size = Vector2(0, 46)
	btn_apply.pressed.connect(_on_offline_apply_pressed)
	off_btns.add_child(btn_apply)

	var btn_cancel := _make_touch_button("DISMISS", Color(0.24, 0.26, 0.34))
	btn_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_cancel.custom_minimum_size = Vector2(0, 46)
	btn_cancel.pressed.connect(_on_offline_dismiss_pressed)
	off_btns.add_child(btn_cancel)


func _init_popup_pool() -> void:
	_popup_labels.clear()
	_popup_world_pos.clear()
	_popup_age.resize(POPUP_POOL_SIZE)
	_popup_life.resize(POPUP_POOL_SIZE)
	_popup_active.resize(POPUP_POOL_SIZE)
	for i in POPUP_POOL_SIZE:
		var lbl := _make_label("", 13, Color.WHITE)
		lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
		lbl.add_theme_constant_override("outline_size", 3)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.visible = false
		_popup_root.add_child(lbl)
		_popup_labels.append(lbl)
		_popup_world_pos.append(Vector3.ZERO)
		_popup_active[i] = 0
		_popup_age[i] = 0.0
		_popup_life[i] = 0.65


func _drain_and_update_popups(delta: float) -> void:
	var cam := renderer_3d.camera
	var can_project := cam != null and DisplayServer.get_name() != "headless" and not renderer_3d.oled_dimmer

	while engine.pop_popup_event():
		if not can_project:
			continue
		var slot := _popup_cursor
		_popup_cursor = (_popup_cursor + 1) % POPUP_POOL_SIZE
		var lbl := _popup_labels[slot]
		var ptype := engine.last_pop_type
		var val := engine.last_pop_val
		var coin := engine.last_pop_coin
		match ptype:
			DefenseEngineScript.POPUP_CRIT:
				lbl.text = "%d!" % int(round(val))
				lbl.add_theme_font_size_override("font_size", 14)
				lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.22))
				_popup_life[slot] = 0.55
			DefenseEngineScript.POPUP_KILL:
				if coin >= 0.5:
					lbl.text = "+$%d +%dC" % [int(round(val)), int(round(coin))]
					lbl.add_theme_color_override("font_color", Color(0.98, 0.84, 0.28))
				else:
					lbl.text = "+$%d" % int(round(val))
					lbl.add_theme_color_override("font_color", Color(0.28, 0.96, 0.66))
				lbl.add_theme_font_size_override("font_size", 12)
				_popup_life[slot] = 0.70
			DefenseEngineScript.POPUP_BOSS:
				lbl.text = "BOSS +%dC!" % int(round(coin))
				lbl.add_theme_font_size_override("font_size", 16)
				lbl.add_theme_color_override("font_color", Color(1.0, 0.36, 0.42))
				_popup_life[slot] = 1.15
			DefenseEngineScript.POPUP_CORE_HIT:
				lbl.text = "-%d" % int(round(val))
				lbl.add_theme_font_size_override("font_size", 14)
				lbl.add_theme_color_override("font_color", Color(1.0, 0.32, 0.36))
				_popup_life[slot] = 0.65
		_popup_world_pos[slot] = Vector3(engine.last_pop_x, 1.35, engine.last_pop_y)
		_popup_age[slot] = 0.0
		_popup_active[slot] = 1
		lbl.visible = true

	if not can_project:
		for i in POPUP_POOL_SIZE:
			if _popup_active[i] == 1:
				_popup_active[i] = 0
				_popup_labels[i].visible = false
		return

	for i in POPUP_POOL_SIZE:
		if _popup_active[i] == 0:
			continue
		var age := _popup_age[i] + delta
		var life := _popup_life[i]
		if age >= life:
			_popup_active[i] = 0
			_popup_labels[i].visible = false
			continue
		_popup_age[i] = age
		var t := age / maxf(0.01, life)
		var wp := _popup_world_pos[i] + Vector3(0.0, t * 2.2, 0.0)
		if cam.is_position_behind(wp):
			_popup_labels[i].visible = false
			continue
		var sp := cam.unproject_position(wp)
		var lbl := _popup_labels[i]
		lbl.visible = true
		lbl.position = Vector2(sp.x - 24.0, sp.y - 10.0 - t * 22.0)
		lbl.modulate = Color(1.0, 1.0, 1.0, clampf(1.0 - t * t, 0.0, 1.0))


func _rebuild_upgrade_cards() -> void:
	for child in _upgrade_grid.get_children():
		child.queue_free()
	_upgrade_cards.clear()

	var is_workshop := (current_tab == "workshop")
	for def in DefenseEngineScript.UPGRADE_DEFS:
		if not is_workshop and def["tab"] != current_tab:
			continue
		var uid: String = def["id"]
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var border := Color(0.68, 0.52, 0.14, 0.55) if is_workshop else Color(0.16, 0.48, 0.64, 0.50)
		card.add_theme_stylebox_override("panel", _make_panel_style(Color(0.04, 0.07, 0.13, 0.92), border, 6))
		_upgrade_grid.add_child(card)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 6)
		card.add_child(hbox)

		var info_vbox := VBoxContainer.new()
		info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info_vbox.add_theme_constant_override("separation", 1)
		hbox.add_child(info_vbox)

		var lbl_name := _make_label(def["name"], 11, Color(0.92, 0.96, 1.0))
		lbl_name.clip_text = true
		info_vbox.add_child(lbl_name)

		var sub_row := HBoxContainer.new()
		sub_row.add_theme_constant_override("separation", 6)
		info_vbox.add_child(sub_row)

		var lbl_val := _make_label("-", 12, Color(0.24, 0.92, 0.82))
		sub_row.add_child(lbl_val)

		var lbl_lv := _make_label("Lv 0", 10, Color(0.58, 0.78, 0.92))
		sub_row.add_child(lbl_lv)

		var btn_buy := _make_touch_button("$12", Color(0.42, 0.30, 0.06) if is_workshop else Color(0.08, 0.40, 0.50))
		btn_buy.custom_minimum_size = Vector2(78, 44)
		btn_buy.pressed.connect(_on_upgrade_pressed.bind(uid, is_workshop))
		hbox.add_child(btn_buy)

		_upgrade_cards.append({
			"uid": uid,
			"is_workshop": is_workshop,
			"lbl_lv": lbl_lv,
			"lbl_val": lbl_val,
			"btn_buy": btn_buy,
		})

	_refresh_upgrade_cards()


func _refresh_hud() -> void:
	var boss_tag := " [BOSS]" if (engine.wave % 10 == 0) else ""
	var prot_tag := " [SHLD:%d]" % engine.active_protector_count if engine.active_protector_count > 0 else ""
	_lbl_wave.text = "W%d (Best %d)%s%s" % [engine.wave, engine.best_wave, boss_tag, prot_tag]
	_lbl_cash.text = "$%d" % int(floor(engine.cash))
	_lbl_coins.text = "COINS %d" % int(floor(engine.workshop_coins))

	_hp_bar.max_value = maxf(1.0, engine.stat_max_hp)
	_hp_bar.value = engine.core_hp
	var max_hp_i := int(round(engine.stat_max_hp))
	var cur_hp_i := mini(max_hp_i, int(ceil(engine.core_hp)))
	_lbl_hp.text = "%d/%d HP" % [cur_hp_i, max_hp_i]

	# Live Benchmark Readout (when Perf pill toggled on)
	if _show_perf_pill:
		var fps := Engine.get_frames_per_second()
		var total_draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var draws_3d := renderer_3d.get_active_3d_draw_calls()
		_lbl_bench.text = "FPS:%d | %.1fms | Draws:%d (3D:%d) | Enemies:%d | Sim:%.2fms" % [
			fps,
			_ema_frame_ms,
			total_draws,
			draws_3d,
			engine.active_enemy_count,
			_last_sim_ms,
		]

	# Control Button States
	_btn_speed.text = "%.1fx" % engine.sim_speed if engine.sim_speed == 3.5 else "%dx" % int(engine.sim_speed)
	_btn_quality.text = QUALITY_NAMES[renderer_3d.quality_preset]
	_btn_oled.text = "OLED 15" if renderer_3d.oled_dimmer else "OLED"
	_btn_mute.text = "MUTE" if audio_synth.muted else "SFX"
	_btn_perf.modulate = Color(1.15, 1.2, 1.3, 1.0) if _show_perf_pill else Color(0.80, 0.84, 0.90, 0.95)

	# Banner
	if engine.last_event_timer > 0.0 and not engine.last_event_banner.is_empty():
		_lbl_banner.text = engine.last_event_banner
		_lbl_banner.visible = true
	else:
		_lbl_banner.visible = false

	# Game Over modal
	if engine.game_over and not _gameover_panel.visible:
		_lbl_gameover_stats.text = "Wave Reached: %d  (Best: %d)\nEnemies Destroyed: %d\nWorkshop Coins Earned: +%d\nFree Upgrades Triggered: %d" % [
			engine.wave,
			engine.best_wave,
			engine.run_kills,
			int(round(engine.run_coins_earned)),
			engine.free_upgrades_run,
		]
		_gameover_panel.visible = true

	# Tab highlight
	for tid in _tab_buttons.keys():
		var btn: Button = _tab_buttons[tid]
		btn.modulate = Color(1.15, 1.15, 1.2, 1.0) if tid == current_tab else Color(0.68, 0.72, 0.78, 0.9)

	_refresh_upgrade_cards()


func _refresh_upgrade_cards() -> void:
	for card in _upgrade_cards:
		var uid: String = card["uid"]
		var is_workshop: bool = card["is_workshop"]
		var lbl_lv: Label = card["lbl_lv"]
		var lbl_val: Label = card["lbl_val"]
		var btn_buy: Button = card["btn_buy"]

		var w_lv := int(engine.workshop_levels[uid])
		var r_lv := int(engine.run_levels[uid])
		lbl_lv.text = "W%d+%d" % [w_lv, r_lv] if r_lv > 0 else "Lv %d" % w_lv
		lbl_val.text = engine.format_stat_value(uid)

		if engine.is_upgrade_maxed(uid):
			btn_buy.text = "MAX"
			btn_buy.disabled = true
		elif is_workshop:
			var cost := engine.get_workshop_upgrade_cost(uid)
			btn_buy.text = "C %d" % int(cost)
			btn_buy.disabled = engine.workshop_coins < cost
		else:
			var cost := engine.get_cash_upgrade_cost(uid)
			btn_buy.text = "$%d" % int(cost)
			btn_buy.disabled = engine.game_over or engine.cash < cost


# =============================================================================
# SIGNAL HANDLERS
# =============================================================================
func _on_speed_pressed() -> void:
	engine.cycle_sim_speed()
	_refresh_hud()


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
	_perf_pill.visible = _show_perf_pill
	_apply_safe_area_insets()
	_refresh_hud()


func _on_tab_selected(tab_id: String) -> void:
	current_tab = tab_id
	_rebuild_upgrade_cards()
	_refresh_hud()


func _on_upgrade_pressed(uid: String, is_workshop: bool) -> void:
	if is_workshop:
		if engine.buy_workshop_upgrade(uid):
			engine.save_persistent()
	else:
		engine.buy_run_upgrade(uid)
	_refresh_hud()


func _on_restart_pressed() -> void:
	_gameover_panel.visible = false
	engine.start_new_run()
	_refresh_hud()


func _on_offline_apply_pressed() -> void:
	if not _pending_offline_report.is_empty():
		engine.apply_offline_report(_pending_offline_report, true)
		_pending_offline_report.clear()
	_offline_panel.visible = false
	_gameover_panel.visible = engine.game_over
	_refresh_hud()


func _on_offline_dismiss_pressed() -> void:
	_pending_offline_report.clear()
	engine.save_persistent()
	_offline_panel.visible = false


# =============================================================================
# STYLE HELPERS
# =============================================================================
func _make_label(text: String, font_size: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_touch_button(text: String, bg_col: Color) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(0, 44)
	btn.add_theme_font_size_override("font_size", 12)
	btn.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	btn.add_theme_stylebox_override("normal", _make_panel_style(bg_col, bg_col.lightened(0.35), 6))
	btn.add_theme_stylebox_override("hover", _make_panel_style(bg_col.lightened(0.14), bg_col.lightened(0.45), 6))
	btn.add_theme_stylebox_override("pressed", _make_panel_style(bg_col.darkened(0.18), bg_col.lightened(0.5), 6))
	btn.add_theme_stylebox_override("disabled", _make_panel_style(Color(0.08, 0.10, 0.14, 0.7), Color(0.18, 0.22, 0.28, 0.4), 6))
	return btn


func _make_panel_style(bg: Color, border: Color, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb
