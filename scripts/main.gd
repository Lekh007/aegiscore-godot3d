extends Node

## Main controller for AegisCore 3D (Godot 4.7.2).
## Connects DefenseEngine (pooled 60Hz sim), AegisRenderer3D (MultiMesh 3D),
## AudioSynth (procedural pulse SFX), and the Dark-OLED Portrait Benchmark HUD.

const DefenseEngineScript := preload("res://scripts/defense_engine.gd")
const AegisRenderer3DScript := preload("res://scripts/aegis_renderer_3d.gd")
const AudioSynthScript := preload("res://scripts/audio_synth.gd")

const QUALITY_NAMES: Array[String] = ["Low", "Med", "High"]

var engine: DefenseEngineScript
var renderer_3d: AegisRenderer3DScript
var audio_synth: AudioSynthScript

# HUD State
var current_tab: String = "offense" # offense, defense, utility, workshop
var _hud_refresh_accum: float = 0.0
var _ema_frame_ms: float = 16.67
var _last_sim_ms: float = 0.0
var _pending_offline_report: Dictionary = {}

# UI References
var _ui_layer: CanvasLayer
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
var _btn_offline: Button

var _tab_buttons: Dictionary = {}
var _upgrade_grid: GridContainer
var _upgrade_cards: Array[Dictionary] = []

var _gameover_panel: PanelContainer
var _lbl_gameover_stats: Label
var _offline_panel: PanelContainer
var _lbl_offline_body: Label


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
	_rebuild_upgrade_cards()
	_refresh_hud()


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

	# Sync 3D MultiMeshes & articulated turret
	renderer_3d.sync_from_engine(engine, delta)

	# Smooth frame time EMA & update HUD at ~10 Hz to keep 2D UI draw overhead tiny
	_ema_frame_ms = lerpf(_ema_frame_ms, delta * 1000.0, 0.14)
	_hud_refresh_accum += delta
	if _hud_refresh_accum >= 0.10:
		_hud_refresh_accum = 0.0
		_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if not engine.game_over and not _offline_panel.visible:
				var deck_pos := renderer_3d.screen_to_deck(mb.position)
				if deck_pos.length() <= DefenseEngineScript.WORLD_RADIUS + 2.0:
					engine.select_priority_target_near(deck_pos.x, deck_pos.y, 3.2)


# =============================================================================
# DARK-OLED PORTRAIT HUD CONSTRUCTION (480x854)
# =============================================================================
func _build_hud() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "HUDLayer"
	add_child(_ui_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(root)

	# --- TOP STATS & LIVE BENCHMARK OVERLAY ---
	var top_panel := PanelContainer.new()
	top_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_panel.offset_left = 6
	top_panel.offset_right = -6
	top_panel.offset_top = 6
	top_panel.offset_bottom = 128
	top_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.02, 0.04, 0.08, 0.86), Color(0.13, 0.72, 0.88, 0.45)))
	root.add_child(top_panel)

	var top_vbox := VBoxContainer.new()
	top_vbox.add_theme_constant_override("separation", 4)
	top_panel.add_child(top_vbox)

	# Row 1: Wave | Cash $ | Workshop Coins
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	top_vbox.add_child(row1)

	_lbl_wave = _make_label("WAVE 1", 15, Color(0.22, 0.90, 1.0))
	_lbl_wave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(_lbl_wave)

	_lbl_cash = _make_label("$40", 15, Color(0.24, 0.92, 0.62))
	_lbl_cash.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row1.add_child(_lbl_cash)

	_lbl_coins = _make_label("COINS 0", 15, Color(0.98, 0.82, 0.22))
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

	_lbl_hp = _make_label("HP 160/160", 12, Color(0.85, 0.95, 1.0))
	hp_row.add_child(_lbl_hp)

	# Row 3: Live Benchmark Telemetry Bar (FPS, Frame ms, Draw Calls, 3D Enemies)
	_lbl_bench = _make_label("FPS 60 | 16.6ms | Draws 12 (3D:11) | 3D Enemies: 0", 11, Color(0.68, 0.84, 0.96))
	_lbl_bench.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_vbox.add_child(_lbl_bench)

	# Row 4: Controls (Speed, Quality, OLED Dimmer, Mute, +30m Offline Test)
	var ctrl_row := HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 4)
	top_vbox.add_child(ctrl_row)

	_btn_speed = _make_small_button("1x", Color(0.10, 0.34, 0.48))
	_btn_speed.pressed.connect(_on_speed_pressed)
	ctrl_row.add_child(_btn_speed)

	_btn_quality = _make_small_button("Med", Color(0.16, 0.24, 0.44))
	_btn_quality.pressed.connect(_on_quality_pressed)
	ctrl_row.add_child(_btn_quality)

	_btn_oled = _make_small_button("OLED", Color(0.14, 0.16, 0.24))
	_btn_oled.pressed.connect(_on_oled_pressed)
	ctrl_row.add_child(_btn_oled)

	_btn_mute = _make_small_button("SFX", Color(0.14, 0.28, 0.26))
	_btn_mute.pressed.connect(_on_mute_pressed)
	ctrl_row.add_child(_btn_mute)

	_btn_offline = _make_small_button("+30m Offline Test", Color(0.36, 0.22, 0.52))
	_btn_offline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_offline.pressed.connect(_on_offline_test_pressed)
	ctrl_row.add_child(_btn_offline)

	# --- FLOATING EVENT BANNER ---
	_lbl_banner = _make_label("", 13, Color(0.98, 0.88, 0.32))
	_lbl_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_lbl_banner.offset_top = 136
	_lbl_banner.offset_bottom = 160
	_lbl_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_banner.visible = false
	root.add_child(_lbl_banner)

	# --- BOTTOM UPGRADE DRAWER (Offense / Defense / Utility / Workshop) ---
	var bot_panel := PanelContainer.new()
	bot_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bot_panel.offset_left = 6
	bot_panel.offset_right = -6
	bot_panel.offset_top = -296
	bot_panel.offset_bottom = -6
	bot_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.02, 0.035, 0.075, 0.90), Color(0.14, 0.58, 0.78, 0.45)))
	root.add_child(bot_panel)

	var bot_vbox := VBoxContainer.new()
	bot_vbox.add_theme_constant_override("separation", 6)
	bot_panel.add_child(bot_vbox)

	# Tab Bar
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
		var btn := _make_small_button(t[1], t[2])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 32)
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
	_gameover_panel.offset_left = -180
	_gameover_panel.offset_right = 180
	_gameover_panel.offset_top = -125
	_gameover_panel.offset_bottom = 95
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

	var btn_restart := _make_small_button("DEPLOY NEW RUN", Color(0.12, 0.56, 0.70))
	btn_restart.custom_minimum_size = Vector2(0, 40)
	btn_restart.pressed.connect(_on_restart_pressed)
	go_vbox.add_child(btn_restart)

	# --- OFFLINE SIMULATOR REPORT MODAL ---
	_offline_panel = PanelContainer.new()
	_offline_panel.set_anchors_preset(Control.PRESET_CENTER)
	_offline_panel.offset_left = -195
	_offline_panel.offset_right = 195
	_offline_panel.offset_top = -155
	_offline_panel.offset_bottom = 125
	_offline_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.03, 0.05, 0.11, 0.97), Color(0.55, 0.38, 0.96, 0.85), 10))
	_offline_panel.visible = false
	root.add_child(_offline_panel)

	var off_vbox := VBoxContainer.new()
	off_vbox.add_theme_constant_override("separation", 10)
	_offline_panel.add_child(off_vbox)

	var off_title := _make_label("DETERMINISTIC +30m OFFLINE REPORT", 15, Color(0.75, 0.58, 1.0))
	off_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	off_vbox.add_child(off_title)

	_lbl_offline_body = _make_label("", 12, Color(0.88, 0.94, 1.0))
	_lbl_offline_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_offline_body.autowrap_mode = TextServer.AUTOWRAP_WORD
	off_vbox.add_child(_lbl_offline_body)

	var off_btns := HBoxContainer.new()
	off_btns.add_theme_constant_override("separation", 8)
	off_vbox.add_child(off_btns)

	var btn_apply := _make_small_button("CLAIM & APPLY", Color(0.14, 0.58, 0.42))
	btn_apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_apply.custom_minimum_size = Vector2(0, 38)
	btn_apply.pressed.connect(_on_offline_apply_pressed)
	off_btns.add_child(btn_apply)

	var btn_cancel := _make_small_button("DISMISS", Color(0.24, 0.26, 0.34))
	btn_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_cancel.custom_minimum_size = Vector2(0, 38)
	btn_cancel.pressed.connect(func(): _offline_panel.visible = false)
	off_btns.add_child(btn_cancel)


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

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 3)
		card.add_child(vbox)

		var top_line := HBoxContainer.new()
		vbox.add_child(top_line)

		var lbl_name := _make_label(def["name"], 12, Color(0.92, 0.96, 1.0))
		lbl_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_line.add_child(lbl_name)

		var lbl_lv := _make_label("Lv 0", 11, Color(0.58, 0.78, 0.92))
		top_line.add_child(lbl_lv)

		var bot_line := HBoxContainer.new()
		bot_line.add_theme_constant_override("separation", 6)
		vbox.add_child(bot_line)

		var lbl_val := _make_label("-", 12, Color(0.24, 0.92, 0.82))
		lbl_val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bot_line.add_child(lbl_val)

		var btn_buy := _make_small_button("$12", Color(0.42, 0.30, 0.06) if is_workshop else Color(0.08, 0.40, 0.50))
		btn_buy.custom_minimum_size = Vector2(72, 26)
		btn_buy.pressed.connect(_on_upgrade_pressed.bind(uid, is_workshop))
		bot_line.add_child(btn_buy)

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
	_lbl_hp.text = "%d/%d HP" % [int(ceil(engine.core_hp)), int(round(engine.stat_max_hp))]

	# Live Benchmark Readout using Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME
	var fps := Engine.get_frames_per_second()
	var total_draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var draws_3d := renderer_3d.get_active_3d_draw_calls()
	_lbl_bench.text = "FPS:%d | %.1fms | Draws:%d (3D:%d) | 3D Enemies:%d | Sim:%.2fms" % [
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


func _on_offline_test_pressed() -> void:
	_pending_offline_report = engine.simulate_offline_run(1800.0, 0xAE615C0E)
	var r := _pending_offline_report
	var status_str := "SURVIVED (HP %d)" % int(r["end_hp"]) if bool(r["survived"]) else "CORE BREACHED"
	_lbl_offline_body.text = (
		"Simulated 30m (%.0fs) deterministically:\n"
		+ "Wave: %d -> %d (+%d cleared)\n"
		+ "Status: %s\n"
		+ "Enemies Destroyed: %d\n"
		+ "Cash Earned: +$%d\n"
		+ "Workshop Coins: +%d\n"
		+ "Free Upgrades Procced: +%d"
	) % [
		float(r["simulated_sec"]),
		int(r["start_wave"]),
		int(r["end_wave"]),
		int(r["waves_cleared"]),
		status_str,
		int(r["enemies_destroyed"]),
		int(r["cash_earned"]),
		int(r["coins_earned"]),
		int(r["free_upgrades_triggered"]),
	]
	_offline_panel.visible = true


func _on_offline_apply_pressed() -> void:
	if not _pending_offline_report.is_empty():
		engine.apply_offline_report(_pending_offline_report)
		_pending_offline_report.clear()
	_offline_panel.visible = false
	_gameover_panel.visible = engine.game_over
	_refresh_hud()


# =============================================================================
# STYLE HELPERS
# =============================================================================
func _make_label(text: String, font_size: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_small_button(text: String, bg_col: Color) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	btn.add_theme_stylebox_override("normal", _make_panel_style(bg_col, bg_col.lightened(0.35), 5))
	btn.add_theme_stylebox_override("hover", _make_panel_style(bg_col.lightened(0.14), bg_col.lightened(0.45), 5))
	btn.add_theme_stylebox_override("pressed", _make_panel_style(bg_col.darkened(0.18), bg_col.lightened(0.5), 5))
	btn.add_theme_stylebox_override("disabled", _make_panel_style(Color(0.08, 0.10, 0.14, 0.7), Color(0.18, 0.22, 0.28, 0.4), 5))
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
