class_name DefenseEngine
extends RefCounted

## Pure GDScript pooled simulation engine for AegisCore 3D (The Tower hybrid).
## Uses Structure-of-Arrays (Packed*Array) for zero hot-loop allocations,
## fixed 60 Hz simulation cleanly scaled by 1x / 2x / 3.5x speed, dual economy
## (in-run Cash $ + persistent Workshop Coins), Protector shield-aura invariants,
## and a deterministic wave-by-wave Offline Run Simulator.

const MAX_ENEMIES := 250
const MAX_BOLTS := 300
const MAX_SPARKS := 200
const AUDIO_QUEUE_CAP := 32

const FIXED_DT := 1.0 / 60.0
const WORLD_RADIUS := 23.0
const CORE_RADIUS := 1.85
const PROTECTOR_AURA_RADIUS := 6.2
const PROTECTOR_AURA_RADIUS_SQ := PROTECTOR_AURA_RADIUS * PROTECTOR_AURA_RADIUS
const PROTECTOR_DAMAGE_REDUCTION := 0.40
const BASE_OFFLINE_CAP_SEC := 12.0 * 3600.0
const MIN_OFFLINE_CLAIM_SEC := 60.0
const MAX_FIXED_STEPS_PER_FRAME := 24
const DEFAULT_SAVE_PATH := "user://aegiscore_save.json"
const POPUP_QUEUE_CAP := 24

# Floating Combat Popup Types
const POPUP_CRIT := 0
const POPUP_KILL := 1
const POPUP_BOSS := 2
const POPUP_CORE_HIT := 3

# Enemy Archetypes (5 core + Protector aura enemy)
const ARCH_SCOUT := 0
const ARCH_DART := 1
const ARCH_ARTILLERY := 2
const ARCH_BASTION := 3
const ARCH_WARDEN := 4
const ARCH_PROTECTOR := 5

# Audio Event IDs
const SFX_NONE := 0
const SFX_PULSE_SHOT := 1
const SFX_CRIT_HIT := 2
const SFX_ENEMY_KILL := 3
const SFX_CORE_HIT := 4
const SFX_WAVE_CLEAR := 5
const SFX_BOSS_SPAWN := 6
const SFX_FREE_UPGRADE := 7
const SFX_UPGRADE_BUY := 8
const SFX_GAME_OVER := 9

# Spark / Bolt palette indices
const COL_CYAN := 0
const COL_GOLD := 1
const COL_VIOLET := 2
const COL_CORAL := 3
const COL_CRIMSON := 4
const COL_EMERALD := 5
const COL_WHITE := 6

const SPEED_OPTIONS: Array[float] = [1.0, 2.0, 3.5]

# Ordered upgrade definitions (Offense, Defense, Utility)
const UPGRADE_DEFS: Array[Dictionary] = [
	# Offense
	{"id": "damage", "name": "Attack Damage", "tab": "offense", "cash_base": 12.0, "cash_grow": 1.24, "coin_base": 20.0, "coin_grow": 1.32, "max_lv": 999},
	{"id": "attack_speed", "name": "Attack Speed", "tab": "offense", "cash_base": 15.0, "cash_grow": 1.28, "coin_base": 25.0, "coin_grow": 1.36, "max_lv": 50},
	{"id": "crit_chance", "name": "Crit Chance", "tab": "offense", "cash_base": 18.0, "cash_grow": 1.30, "coin_base": 30.0, "coin_grow": 1.38, "max_lv": 32},
	{"id": "crit_factor", "name": "Crit Factor", "tab": "offense", "cash_base": 20.0, "cash_grow": 1.28, "coin_base": 32.0, "coin_grow": 1.36, "max_lv": 40},
	{"id": "range", "name": "Attack Range", "tab": "offense", "cash_base": 16.0, "cash_grow": 1.26, "coin_base": 24.0, "coin_grow": 1.34, "max_lv": 15},
	{"id": "multishot", "name": "Multishot", "tab": "offense", "cash_base": 45.0, "cash_grow": 1.85, "coin_base": 80.0, "coin_grow": 2.10, "max_lv": 5},
	# Defense
	{"id": "max_hp", "name": "Core Max HP", "tab": "defense", "cash_base": 14.0, "cash_grow": 1.24, "coin_base": 20.0, "coin_grow": 1.32, "max_lv": 999},
	{"id": "regen", "name": "HP Regen", "tab": "defense", "cash_base": 16.0, "cash_grow": 1.26, "coin_base": 24.0, "coin_grow": 1.34, "max_lv": 999},
	{"id": "armor", "name": "Armor %", "tab": "defense", "cash_base": 22.0, "cash_grow": 1.32, "coin_base": 35.0, "coin_grow": 1.40, "max_lv": 30},
	{"id": "knockback", "name": "Knockback", "tab": "defense", "cash_base": 20.0, "cash_grow": 1.30, "coin_base": 30.0, "coin_grow": 1.36, "max_lv": 24},
	{"id": "lifesteal", "name": "Lifesteal %", "tab": "defense", "cash_base": 24.0, "cash_grow": 1.32, "coin_base": 38.0, "coin_grow": 1.40, "max_lv": 30},
	# Utility
	{"id": "cash_bonus", "name": "Cash Bonus", "tab": "utility", "cash_base": 20.0, "cash_grow": 1.30, "coin_base": 30.0, "coin_grow": 1.36, "max_lv": 60},
	{"id": "coin_bonus", "name": "Coin Bonus", "tab": "utility", "cash_base": 26.0, "cash_grow": 1.34, "coin_base": 40.0, "coin_grow": 1.40, "max_lv": 60},
	{"id": "free_upgrade", "name": "Free Upgrade %", "tab": "utility", "cash_base": 30.0, "cash_grow": 1.35, "coin_base": 48.0, "coin_grow": 1.42, "max_lv": 20},
]

var _upgrade_def_map: Dictionary = {}

# Simulation timing
var sim_speed_index: int = 0
var sim_speed: float = 1.0
var accumulator: float = 0.0
var interp_alpha: float = 1.0
var sim_time: float = 0.0
var run_time: float = 0.0
var tick_count: int = 0
var paused: bool = false
var game_over: bool = false

# Visual mutation, upgrade feedback & coin-arc telemetry hooks
var upgrade_flash_timer: float = 0.0
var last_upgraded_category: int = 0 # 0=Attack, 1=Defense, 2=Eco
var total_run_upgrades: int = 0
var coin_arc_seq: int = 0
var last_kill_x: float = 0.0
var last_kill_y: float = 0.0
var last_kill_reward: int = 0

# Economy & persistence
var cash: float = 40.0
var workshop_coins: float = 0.0
var run_coins_earned: float = 0.0
var run_kills: int = 0
var total_kills: int = 0
var total_runs: int = 0
var best_wave: int = 1
var free_upgrades_run: int = 0
var last_saved_unix: int = 0
var pending_offline_elapsed_sec: float = 0.0

var run_levels: Dictionary = {}
var workshop_levels: Dictionary = {}

# User preferences persisted in save
var pref_quality: int = 1 # 0=Low, 1=Med, 2=High
var pref_oled_dimmer: bool = false
var pref_muted: bool = false

# Computed Core Stats
var stat_damage: float = 14.0
var stat_attack_speed: float = 1.6
var stat_crit_chance: float = 0.08
var stat_crit_factor: float = 1.75
var stat_range: float = 12.5
var stat_multishot: int = 1
var stat_max_hp: float = 160.0
var stat_regen: float = 1.2
var stat_armor: float = 0.04
var stat_knockback: float = 2.4
var stat_lifesteal: float = 0.015
var stat_cash_bonus: float = 1.0
var stat_coin_bonus: float = 1.0
var stat_free_upgrade: float = 0.06

# Core runtime state
var core_hp: float = 160.0
var turret_angle: float = 0.0
var prev_turret_angle: float = 0.0
var fire_cooldown: float = 0.0
var next_barrel: int = 0
var recoil_left: float = 0.0
var recoil_right: float = 0.0
var muzzle_flash: float = 0.0
var shield_flash: float = 0.0
var priority_target_id: int = -1
var primary_target_idx: int = -1

# Wave Director
var wave: int = 1
var wave_spawned: int = 0
var wave_quota: int = 10
var wave_spawn_timer: float = 0.0
var wave_spawn_interval: float = 0.72
var wave_boss_spawned: bool = false
var wave_clear_delay: float = 0.0
var last_event_banner: String = ""
var last_event_timer: float = 0.0

# Counters
var active_enemy_count: int = 0
var active_bolt_count: int = 0
var active_spark_count: int = 0
var active_protector_count: int = 0
var _next_enemy_id: int = 1
var _bolt_cursor: int = 0
var _spark_cursor: int = 0

# Deterministic RNG
var _rng := RandomNumberGenerator.new()

# Enemy Pool (SoA - zero allocations per tick)
var e_active := PackedByteArray()
var e_id := PackedInt32Array()
var e_arch := PackedInt32Array()
var e_x := PackedFloat32Array()
var e_y := PackedFloat32Array()
var e_prev_x := PackedFloat32Array()
var e_prev_y := PackedFloat32Array()
var e_vx := PackedFloat32Array()
var e_vy := PackedFloat32Array()
var e_kx := PackedFloat32Array()
var e_ky := PackedFloat32Array()
var e_hp := PackedFloat32Array()
var e_max_hp := PackedFloat32Array()
var e_speed := PackedFloat32Array()
var e_radius := PackedFloat32Array()
var e_rot := PackedFloat32Array()
var e_prev_rot := PackedFloat32Array()
var e_spin := PackedFloat32Array()
var e_flank := PackedFloat32Array()
var e_atk_cd := PackedFloat32Array()
var e_hit_flash := PackedFloat32Array()
var e_cash := PackedFloat32Array()
var e_coin := PackedFloat32Array()
var e_dmg := PackedFloat32Array()
var e_kb_resist := PackedFloat32Array()
var e_protected := PackedByteArray()

# Projectile Pool (SoA)
var b_active := PackedByteArray()
var b_is_enemy := PackedByteArray()
var b_x := PackedFloat32Array()
var b_y := PackedFloat32Array()
var b_prev_x := PackedFloat32Array()
var b_prev_y := PackedFloat32Array()
var b_vx := PackedFloat32Array()
var b_vy := PackedFloat32Array()
var b_dmg := PackedFloat32Array()
var b_life := PackedFloat32Array()
var b_target_id := PackedInt32Array()
var b_crit := PackedByteArray()
var b_color := PackedInt32Array()

# Hit-Spark Particle Pool (SoA)
var p_active := PackedByteArray()
var p_x := PackedFloat32Array()
var p_y := PackedFloat32Array()
var p_z := PackedFloat32Array()
var p_vx := PackedFloat32Array()
var p_vy := PackedFloat32Array()
var p_vz := PackedFloat32Array()
var p_life := PackedFloat32Array()
var p_max_life := PackedFloat32Array()
var p_size := PackedFloat32Array()
var p_color := PackedInt32Array()

# Pre-allocated scratch buffers
var _protector_indices := PackedInt32Array()
var _target_indices := PackedInt32Array()
var _target_dist_sq := PackedFloat32Array()
var _audio_queue := PackedInt32Array()
var _audio_read: int = 0
var _audio_write: int = 0
var _audio_count: int = 0

# Zero-alloc floating combat popup ring buffer (drained by HUD)
var _pop_x := PackedFloat32Array()
var _pop_y := PackedFloat32Array()
var _pop_val := PackedFloat32Array()
var _pop_coin := PackedFloat32Array()
var _pop_type := PackedInt32Array()
var _pop_read: int = 0
var _pop_write: int = 0
var _pop_count: int = 0
var last_pop_x: float = 0.0
var last_pop_y: float = 0.0
var last_pop_val: float = 0.0
var last_pop_coin: float = 0.0
var last_pop_type: int = POPUP_CRIT


func _init(seed_value: int = 0xAE615C0E) -> void:
	_rng.seed = seed_value
	for def in UPGRADE_DEFS:
		var uid: String = def["id"]
		_upgrade_def_map[uid] = def
		run_levels[uid] = 0
		workshop_levels[uid] = 0
	_alloc_pools()
	recompute_stats()
	start_new_run()


func _alloc_pools() -> void:
	e_active.resize(MAX_ENEMIES)
	e_id.resize(MAX_ENEMIES)
	e_arch.resize(MAX_ENEMIES)
	e_x.resize(MAX_ENEMIES)
	e_y.resize(MAX_ENEMIES)
	e_prev_x.resize(MAX_ENEMIES)
	e_prev_y.resize(MAX_ENEMIES)
	e_vx.resize(MAX_ENEMIES)
	e_vy.resize(MAX_ENEMIES)
	e_kx.resize(MAX_ENEMIES)
	e_ky.resize(MAX_ENEMIES)
	e_hp.resize(MAX_ENEMIES)
	e_max_hp.resize(MAX_ENEMIES)
	e_speed.resize(MAX_ENEMIES)
	e_radius.resize(MAX_ENEMIES)
	e_rot.resize(MAX_ENEMIES)
	e_prev_rot.resize(MAX_ENEMIES)
	e_spin.resize(MAX_ENEMIES)
	e_flank.resize(MAX_ENEMIES)
	e_atk_cd.resize(MAX_ENEMIES)
	e_hit_flash.resize(MAX_ENEMIES)
	e_cash.resize(MAX_ENEMIES)
	e_coin.resize(MAX_ENEMIES)
	e_dmg.resize(MAX_ENEMIES)
	e_kb_resist.resize(MAX_ENEMIES)
	e_protected.resize(MAX_ENEMIES)

	b_active.resize(MAX_BOLTS)
	b_is_enemy.resize(MAX_BOLTS)
	b_x.resize(MAX_BOLTS)
	b_y.resize(MAX_BOLTS)
	b_prev_x.resize(MAX_BOLTS)
	b_prev_y.resize(MAX_BOLTS)
	b_vx.resize(MAX_BOLTS)
	b_vy.resize(MAX_BOLTS)
	b_dmg.resize(MAX_BOLTS)
	b_life.resize(MAX_BOLTS)
	b_target_id.resize(MAX_BOLTS)
	b_crit.resize(MAX_BOLTS)
	b_color.resize(MAX_BOLTS)

	p_active.resize(MAX_SPARKS)
	p_x.resize(MAX_SPARKS)
	p_y.resize(MAX_SPARKS)
	p_z.resize(MAX_SPARKS)
	p_vx.resize(MAX_SPARKS)
	p_vy.resize(MAX_SPARKS)
	p_vz.resize(MAX_SPARKS)
	p_life.resize(MAX_SPARKS)
	p_max_life.resize(MAX_SPARKS)
	p_size.resize(MAX_SPARKS)
	p_color.resize(MAX_SPARKS)

	_protector_indices.resize(MAX_ENEMIES)
	_target_indices.resize(8)
	_target_dist_sq.resize(8)
	_audio_queue.resize(AUDIO_QUEUE_CAP)
	_pop_x.resize(POPUP_QUEUE_CAP)
	_pop_y.resize(POPUP_QUEUE_CAP)
	_pop_val.resize(POPUP_QUEUE_CAP)
	_pop_coin.resize(POPUP_QUEUE_CAP)
	_pop_type.resize(POPUP_QUEUE_CAP)


func clear_pools() -> void:
	for i in MAX_ENEMIES:
		e_active[i] = 0
		e_protected[i] = 0
	for i in MAX_BOLTS:
		b_active[i] = 0
	for i in MAX_SPARKS:
		p_active[i] = 0
	active_enemy_count = 0
	active_bolt_count = 0
	active_spark_count = 0
	active_protector_count = 0
	_bolt_cursor = 0
	_spark_cursor = 0
	priority_target_id = -1
	primary_target_idx = -1
	_pop_read = 0
	_pop_write = 0
	_pop_count = 0


func start_new_run() -> void:
	clear_pools()
	for def in UPGRADE_DEFS:
		run_levels[def["id"]] = 0
	recompute_stats()
	core_hp = stat_max_hp
	cash = 40.0
	run_coins_earned = 0.0
	run_kills = 0
	free_upgrades_run = 0
	run_time = 0.0
	total_run_upgrades = 0
	upgrade_flash_timer = 0.0
	last_upgraded_category = 0
	last_kill_x = 0.0
	last_kill_y = 0.0
	last_kill_reward = 0
	game_over = false
	paused = false
	accumulator = 0.0
	interp_alpha = 1.0
	prev_turret_angle = turret_angle
	fire_cooldown = 0.0
	recoil_left = 0.0
	recoil_right = 0.0
	muzzle_flash = 0.0
	shield_flash = 0.0
	total_runs += 1
	_setup_wave(1)


func cycle_sim_speed() -> float:
	sim_speed_index = (sim_speed_index + 1) % SPEED_OPTIONS.size()
	sim_speed = SPEED_OPTIONS[sim_speed_index]
	return sim_speed


func set_sim_speed(speed_val: float) -> void:
	sim_speed = speed_val
	for i in SPEED_OPTIONS.size():
		if is_equal_approx(SPEED_OPTIONS[i], speed_val):
			sim_speed_index = i
			return


func get_total_level(uid: String) -> int:
	return int(workshop_levels.get(uid, 0)) + int(run_levels.get(uid, 0))


func get_cash_upgrade_cost(uid: String) -> float:
	var def: Dictionary = _upgrade_def_map[uid]
	var lv: int = int(run_levels.get(uid, 0))
	return roundf(float(def["cash_base"]) * pow(float(def["cash_grow"]), float(lv)))


func get_workshop_upgrade_cost(uid: String) -> float:
	var def: Dictionary = _upgrade_def_map[uid]
	var lv: int = int(workshop_levels.get(uid, 0))
	return roundf(float(def["coin_base"]) * pow(float(def["coin_grow"]), float(lv)))


func is_upgrade_maxed(uid: String) -> bool:
	var def: Dictionary = _upgrade_def_map[uid]
	return get_total_level(uid) >= int(def["max_lv"])


func _tab_to_category(tab_name: String) -> int:
	match tab_name:
		"offense":
			return 0
		"defense":
			return 1
		"utility":
			return 2
	return 0


func get_tower_weapon_tier() -> int:
	var lv := (
		get_total_level("damage")
		+ get_total_level("attack_speed")
		+ get_total_level("crit_chance")
		+ get_total_level("crit_factor")
		+ get_total_level("range")
		+ get_total_level("multishot")
	)
	if lv >= 9:
		return 3
	elif lv >= 5:
		return 2
	elif lv >= 2:
		return 1
	return 0


func get_tower_shield_tier() -> int:
	var lv := (
		get_total_level("max_hp")
		+ get_total_level("regen")
		+ get_total_level("armor")
		+ get_total_level("knockback")
		+ get_total_level("lifesteal")
	)
	if lv >= 8:
		return 3
	elif lv >= 4:
		return 2
	elif lv >= 1:
		return 1
	return 0


func get_tower_eco_tier() -> int:
	var lv := (
		get_total_level("cash_bonus")
		+ get_total_level("coin_bonus")
		+ get_total_level("free_upgrade")
	)
	if lv >= 8:
		return 3
	elif lv >= 4:
		return 2
	elif lv >= 1:
		return 1
	return 0


func is_idle_upgrade_cue_active() -> bool:
	return total_run_upgrades == 0 and cash >= 15.0 and run_time >= 2.2


func buy_run_upgrade(uid: String) -> bool:
	if game_over or not _upgrade_def_map.has(uid):
		return false
	if is_upgrade_maxed(uid):
		return false
	var cost := get_cash_upgrade_cost(uid)
	if cash < cost:
		return false
	cash -= cost
	var prev_max_hp := stat_max_hp
	run_levels[uid] = int(run_levels[uid]) + 1
	total_run_upgrades += 1
	upgrade_flash_timer = 0.65
	last_upgraded_category = _tab_to_category(str(_upgrade_def_map[uid]["tab"]))
	recompute_stats()
	if uid == "max_hp":
		core_hp = minf(stat_max_hp, core_hp + (stat_max_hp - prev_max_hp))
	_push_audio(SFX_UPGRADE_BUY)
	return true


func buy_workshop_upgrade(uid: String) -> bool:
	if not _upgrade_def_map.has(uid):
		return false
	if is_upgrade_maxed(uid):
		return false
	var cost := get_workshop_upgrade_cost(uid)
	if workshop_coins < cost:
		return false
	workshop_coins -= cost
	var prev_max_hp := stat_max_hp
	workshop_levels[uid] = int(workshop_levels[uid]) + 1
	upgrade_flash_timer = 0.65
	last_upgraded_category = _tab_to_category(str(_upgrade_def_map[uid]["tab"]))
	recompute_stats()
	if uid == "max_hp":
		core_hp = minf(stat_max_hp, core_hp + (stat_max_hp - prev_max_hp))
	_push_audio(SFX_UPGRADE_BUY)
	return true


func recompute_stats() -> void:
	var lv_dmg := float(get_total_level("damage"))
	var lv_spd := float(get_total_level("attack_speed"))
	var lv_cc := float(get_total_level("crit_chance"))
	var lv_cf := float(get_total_level("crit_factor"))
	var lv_rng := float(get_total_level("range"))
	var lv_ms := get_total_level("multishot")
	var lv_hp := float(get_total_level("max_hp"))
	var lv_reg := float(get_total_level("regen"))
	var lv_arm := float(get_total_level("armor"))
	var lv_kb := float(get_total_level("knockback"))
	var lv_ls := float(get_total_level("lifesteal"))
	var lv_cb := float(get_total_level("cash_bonus"))
	var lv_cob := float(get_total_level("coin_bonus"))
	var lv_fu := float(get_total_level("free_upgrade"))

	stat_damage = 14.0 + lv_dmg * 4.8 * (1.0 + lv_dmg * 0.028)
	stat_attack_speed = minf(12.0, 1.6 + lv_spd * 0.22)
	stat_crit_chance = minf(0.85, 0.08 + lv_cc * 0.025)
	stat_crit_factor = minf(8.0, 1.75 + lv_cf * 0.25)
	stat_range = minf(21.5, 12.5 + lv_rng * 0.60)
	stat_multishot = mini(6, 1 + lv_ms)
	stat_max_hp = 160.0 + lv_hp * 46.0 * (1.0 + lv_hp * 0.022)
	stat_regen = 1.2 + lv_reg * 0.95
	stat_armor = minf(0.80, 0.04 + lv_arm * 0.025)
	stat_knockback = minf(14.0, 2.4 + lv_kb * 0.50)
	stat_lifesteal = minf(0.25, 0.015 + lv_ls * 0.008)
	stat_cash_bonus = 1.0 + lv_cb * 0.14
	stat_coin_bonus = 1.0 + lv_cob * 0.16
	stat_free_upgrade = minf(0.65, 0.06 + lv_fu * 0.03)


func format_stat_value(uid: String) -> String:
	match uid:
		"damage": return "%d" % int(round(stat_damage))
		"attack_speed": return "%.1f/s" % stat_attack_speed
		"crit_chance": return "%d%%" % int(round(stat_crit_chance * 100.0))
		"crit_factor": return "%.1f×" % stat_crit_factor
		"range": return "%.1f" % stat_range
		"multishot": return "%d" % stat_multishot
		"max_hp": return "%d" % int(round(stat_max_hp))
		"regen": return "%.1f/s" % stat_regen
		"armor": return "%d%%" % int(round(stat_armor * 100.0))
		"knockback": return "%.1f" % stat_knockback
		"lifesteal": return "%.1f%%" % (stat_lifesteal * 100.0)
		"cash_bonus": return "%.1f×" % stat_cash_bonus
		"coin_bonus": return "%.1f×" % stat_coin_bonus
		"free_upgrade": return "%d%%" % int(round(stat_free_upgrade * 100.0))
	return "-"


func format_popup_text(ptype: int, val: float, coin: float = 0.0) -> String:
	match ptype:
		POPUP_CRIT:
			return "%d!" % int(round(val))
		POPUP_KILL:
			return "+$%d" % int(round(val))
		POPUP_BOSS:
			return "★ +%d" % int(round(coin))
		POPUP_CORE_HIT:
			return "-%d" % int(round(val))
	return ""


func step_frame(real_dt: float) -> int:
	if paused or game_over:
		interp_alpha = 1.0
		return 0
	var clamped_dt := minf(maxf(real_dt, 0.0), 0.1)
	accumulator += clamped_dt * sim_speed
	var steps_run := 0
	while accumulator >= FIXED_DT and steps_run < MAX_FIXED_STEPS_PER_FRAME:
		accumulator -= FIXED_DT
		step_fixed()
		steps_run += 1
		if game_over:
			accumulator = 0.0
			interp_alpha = 1.0
			return steps_run
	# Drop any surplus beyond budget cleanly so OLED low-FPS + 3.5x never builds lag debt
	if accumulator >= FIXED_DT:
		accumulator = fmod(accumulator, FIXED_DT)
	interp_alpha = clampf(accumulator / FIXED_DT, 0.0, 1.0)
	return steps_run


func get_interpolated_enemy_pos(idx: int) -> Vector2:
	var a := clampf(interp_alpha, 0.0, 1.0)
	return Vector2(
		e_prev_x[idx] + (e_x[idx] - e_prev_x[idx]) * a,
		e_prev_y[idx] + (e_y[idx] - e_prev_y[idx]) * a
	)


func get_interpolated_bolt_pos(idx: int) -> Vector2:
	var a := clampf(interp_alpha, 0.0, 1.0)
	return Vector2(
		b_prev_x[idx] + (b_x[idx] - b_prev_x[idx]) * a,
		b_prev_y[idx] + (b_y[idx] - b_prev_y[idx]) * a
	)


func step_fixed() -> void:
	if game_over:
		return
	sim_time += FIXED_DT
	run_time += FIXED_DT
	tick_count += 1

	# Decay visual timers
	recoil_left = maxf(0.0, recoil_left - FIXED_DT * 5.5)
	recoil_right = maxf(0.0, recoil_right - FIXED_DT * 5.5)
	muzzle_flash = maxf(0.0, muzzle_flash - FIXED_DT * 9.0)
	shield_flash = maxf(0.0, shield_flash - FIXED_DT * 3.8)
	if upgrade_flash_timer > 0.0:
		upgrade_flash_timer = maxf(0.0, upgrade_flash_timer - FIXED_DT)
	if last_event_timer > 0.0:
		last_event_timer = maxf(0.0, last_event_timer - FIXED_DT)

	# Core regeneration
	if core_hp > 0.0 and core_hp < stat_max_hp:
		core_hp = minf(stat_max_hp, core_hp + stat_regen * FIXED_DT)

	_step_wave_director()
	_update_protector_auras()
	_step_enemies()
	_step_turret()
	_step_bolts()
	_step_sparks()


func _setup_wave(w: int) -> void:
	wave = w
	if wave > best_wave:
		best_wave = wave
	wave_spawned = 0
	wave_quota = mini(MAX_ENEMIES - 10, 9 + int(w * 2.6))
	wave_spawn_interval = maxf(0.14, 0.72 * pow(0.955, float(w - 1)))
	wave_spawn_timer = 0.25
	wave_boss_spawned = false
	wave_clear_delay = 0.0
	if w % 10 == 0:
		_set_banner("★ W%d" % w, 2.4)
		_push_audio(SFX_BOSS_SPAWN)


func _step_wave_director() -> void:
	if wave_spawned < wave_quota:
		wave_spawn_timer -= FIXED_DT
		if wave_spawn_timer <= 0.0 and active_enemy_count < MAX_ENEMIES:
			var arch := _pick_wave_archetype(wave)
			if wave % 10 == 0 and not wave_boss_spawned and wave_spawned >= int(wave_quota * 0.45):
				arch = ARCH_WARDEN
				wave_boss_spawned = true
			spawn_enemy(arch, wave)
			wave_spawned += 1
			wave_spawn_timer = wave_spawn_interval
	else:
		if active_enemy_count == 0:
			wave_clear_delay += FIXED_DT
			if wave_clear_delay >= 0.65:
				_on_wave_cleared()


func _pick_wave_archetype(w: int) -> int:
	var r := _rng.randf()
	if w >= 5:
		if r < 0.09:
			return ARCH_PROTECTOR
		elif r < 0.24:
			return ARCH_BASTION
		elif r < 0.42:
			return ARCH_ARTILLERY
		elif r < 0.66:
			return ARCH_DART
		return ARCH_SCOUT
	elif w == 4:
		if r < 0.12:
			return ARCH_PROTECTOR
		elif r < 0.34:
			return ARCH_ARTILLERY
		elif r < 0.62:
			return ARCH_DART
		return ARCH_SCOUT
	elif w == 3:
		if r < 0.25:
			return ARCH_ARTILLERY
		elif r < 0.58:
			return ARCH_DART
		return ARCH_SCOUT
	elif w == 2:
		if r < 0.38:
			return ARCH_DART
		return ARCH_SCOUT
	return ARCH_SCOUT


func _on_wave_cleared() -> void:
	var wave_cash_bonus := (18.0 + float(wave) * 7.5) * stat_cash_bonus
	var wave_coin_bonus := (3.0 + float(wave) * 1.1) * stat_coin_bonus
	cash += wave_cash_bonus
	workshop_coins += wave_coin_bonus
	run_coins_earned += wave_coin_bonus
	_push_audio(SFX_WAVE_CLEAR)

	# Roll Free Upgrade % across each category
	var free_procs := 0
	for tab_name in ["offense", "defense", "utility"]:
		if _rng.randf() < stat_free_upgrade:
			if _grant_random_free_upgrade(tab_name):
				free_procs += 1
	if free_procs > 0:
		free_upgrades_run += free_procs
		_push_audio(SFX_FREE_UPGRADE)
		_set_banner("★ +%d" % free_procs, 1.8)
	else:
		_set_banner("+$%d" % int(round(wave_cash_bonus)), 1.4)

	_setup_wave(wave + 1)


func _grant_random_free_upgrade(tab_name: String) -> bool:
	var eligible: Array[String] = []
	for def in UPGRADE_DEFS:
		if def["tab"] == tab_name and not is_upgrade_maxed(def["id"]):
			eligible.append(def["id"])
	if eligible.is_empty():
		return false
	var chosen: String = eligible[_rng.randi_range(0, eligible.size() - 1)]
	var prev_max := stat_max_hp
	run_levels[chosen] = int(run_levels[chosen]) + 1
	upgrade_flash_timer = 0.65
	last_upgraded_category = _tab_to_category(tab_name)
	recompute_stats()
	if chosen == "max_hp":
		core_hp = minf(stat_max_hp, core_hp + (stat_max_hp - prev_max))
	return true


func spawn_enemy(arch: int, for_wave: int, custom_x: float = NAN, custom_y: float = NAN) -> int:
	var slot := -1
	for i in MAX_ENEMIES:
		if e_active[i] == 0:
			slot = i
			break
	if slot == -1:
		return -1

	var angle := _rng.randf() * TAU
	var sx := cos(angle) * WORLD_RADIUS if is_nan(custom_x) else custom_x
	var sy := sin(angle) * WORLD_RADIUS if is_nan(custom_y) else custom_y

	var w_hp_scale := pow(1.175, float(maxi(0, for_wave - 1)))
	var w_dmg_scale := pow(1.105, float(maxi(0, for_wave - 1)))
	var w_val_scale := 1.0 + float(maxi(0, for_wave - 1)) * 0.18

	var base_hp := 24.0
	var base_speed := 2.35
	var base_radius := 0.58
	var base_dmg := 10.0
	var base_cash := 6.0
	var base_coin := 1.0
	var kb_res := 0.0
	var spin := 1.8

	match arch:
		ARCH_SCOUT:
			base_hp = 24.0
			base_speed = 2.45
			base_radius = 0.56
			base_dmg = 9.0
			base_cash = 6.0
			base_coin = 1.0
			kb_res = 0.05
			spin = 2.1
		ARCH_DART:
			base_hp = 16.0
			base_speed = 3.95
			base_radius = 0.48
			base_dmg = 8.0
			base_cash = 7.0
			base_coin = 1.3
			kb_res = 0.0
			spin = 3.6
		ARCH_ARTILLERY:
			base_hp = 34.0
			base_speed = 1.85
			base_radius = 0.66
			base_dmg = 12.0
			base_cash = 10.0
			base_coin = 1.8
			kb_res = 0.25
			spin = 1.2
		ARCH_BASTION:
			base_hp = 82.0
			base_speed = 1.35
			base_radius = 0.85
			base_dmg = 19.0
			base_cash = 15.0
			base_coin = 2.8
			kb_res = 0.65
			spin = 0.75
		ARCH_WARDEN:
			base_hp = 380.0
			base_speed = 1.05
			base_radius = 1.45
			base_dmg = 42.0
			base_cash = 85.0
			base_coin = 18.0
			kb_res = 0.88
			spin = 0.65
		ARCH_PROTECTOR:
			base_hp = 64.0
			base_speed = 1.65
			base_radius = 0.78
			base_dmg = 13.0
			base_cash = 18.0
			base_coin = 3.5
			kb_res = 0.45
			spin = 1.5

	e_active[slot] = 1
	e_id[slot] = _next_enemy_id
	_next_enemy_id += 1
	e_arch[slot] = arch
	e_x[slot] = sx
	e_y[slot] = sy
	e_prev_x[slot] = sx
	e_prev_y[slot] = sy
	e_vx[slot] = 0.0
	e_vy[slot] = 0.0
	e_kx[slot] = 0.0
	e_ky[slot] = 0.0
	e_max_hp[slot] = base_hp * w_hp_scale
	e_hp[slot] = e_max_hp[slot]
	e_speed[slot] = base_speed
	e_radius[slot] = base_radius
	e_rot[slot] = angle
	e_prev_rot[slot] = angle
	e_spin[slot] = spin * (1.0 if _rng.randf() < 0.5 else -1.0)
	e_flank[slot] = 1.0 if _rng.randf() < 0.5 else -1.0
	e_atk_cd[slot] = 1.1 if arch == ARCH_ARTILLERY else 0.0
	e_hit_flash[slot] = 0.0
	e_cash[slot] = base_cash * w_val_scale
	e_coin[slot] = base_coin * (1.0 + float(for_wave - 1) * 0.14)
	e_dmg[slot] = base_dmg * w_dmg_scale
	e_kb_resist[slot] = kb_res
	e_protected[slot] = 0
	active_enemy_count += 1
	return slot


func _update_protector_auras() -> void:
	var p_count := 0
	for i in MAX_ENEMIES:
		e_protected[i] = 0
		if e_active[i] == 1 and e_arch[i] == ARCH_PROTECTOR:
			_protector_indices[p_count] = i
			p_count += 1
	active_protector_count = p_count
	if p_count == 0:
		return

	for i in MAX_ENEMIES:
		if e_active[i] == 0:
			continue
		var ex := e_x[i]
		var ey := e_y[i]
		for k in p_count:
			var pi := _protector_indices[k]
			var dx := ex - e_x[pi]
			var dy := ey - e_y[pi]
			if dx * dx + dy * dy <= PROTECTOR_AURA_RADIUS_SQ:
				e_protected[i] = 1
				break


func _step_enemies() -> void:
	for i in MAX_ENEMIES:
		if e_active[i] == 0:
			continue

		if e_hit_flash[i] > 0.0:
			e_hit_flash[i] = maxf(0.0, e_hit_flash[i] - FIXED_DT * 6.5)

		var ex := e_x[i]
		var ey := e_y[i]
		e_prev_x[i] = ex
		e_prev_y[i] = ey
		e_prev_rot[i] = e_rot[i]
		var dist_sq := ex * ex + ey * ey
		var dist := sqrt(maxf(dist_sq, 0.0001))
		var inv_dist := 1.0 / dist
		var dir_x := -ex * inv_dist
		var dir_y := -ey * inv_dist

		var arch := e_arch[i]
		var spd := e_speed[i]
		var vx := dir_x * spd
		var vy := dir_y * spd

		if arch == ARCH_DART:
			# Agile flank weave toward core
			var tang_x := -dir_y * e_flank[i] * 0.42
			var tang_y := dir_x * e_flank[i] * 0.42
			vx = (dir_x + tang_x) * spd
			vy = (dir_y + tang_y) * spd
		elif arch == ARCH_ARTILLERY:
			var stop_dist := minf(stat_range * 0.84, 12.2)
			if dist <= stop_dist:
				vx = -dir_y * e_flank[i] * 0.45
				vy = dir_x * e_flank[i] * 0.45
				e_atk_cd[i] -= FIXED_DT
				if e_atk_cd[i] <= 0.0:
					e_atk_cd[i] = 2.15
					_spawn_bolt(true, ex, ey, dir_x * 9.5, dir_y * 9.5, e_dmg[i], -1, false, COL_VIOLET)

		# Apply knockback decay
		var kx := e_kx[i]
		var ky := e_ky[i]
		ex += (vx + kx) * FIXED_DT
		ey += (vy + ky) * FIXED_DT
		var kb_damp := maxf(0.0, 1.0 - 8.5 * FIXED_DT)
		e_kx[i] = kx * kb_damp
		e_ky[i] = ky * kb_damp

		# Clamp within outer boundary
		var new_dist_sq := ex * ex + ey * ey
		if new_dist_sq > WORLD_RADIUS * WORLD_RADIUS:
			var nd := sqrt(new_dist_sq)
			ex = ex * (WORLD_RADIUS / nd)
			ey = ey * (WORLD_RADIUS / nd)
			new_dist_sq = WORLD_RADIUS * WORLD_RADIUS

		e_x[i] = ex
		e_y[i] = ey
		e_vx[i] = vx
		e_vy[i] = vy
		if arch == ARCH_DART:
			e_rot[i] = atan2(vy, vx)
		else:
			e_rot[i] += e_spin[i] * FIXED_DT

		# Contact with Central AegisCore
		var hit_r := CORE_RADIUS + e_radius[i]
		if new_dist_sq <= hit_r * hit_r:
			e_atk_cd[i] -= FIXED_DT
			if e_atk_cd[i] <= 0.0:
				e_atk_cd[i] = 0.85
				_damage_core(e_dmg[i])
			# Bounce enemy slightly outward to maintain readable siege ring
			var nd := sqrt(maxf(new_dist_sq, 0.0001))
			e_x[i] = (ex / nd) * (hit_r + 0.12)
			e_y[i] = (ey / nd) * (hit_r + 0.12)
			e_kx[i] = (ex / nd) * 2.2
			e_ky[i] = (ey / nd) * 2.2


func _step_turret() -> void:
	prev_turret_angle = turret_angle
	fire_cooldown = maxf(0.0, fire_cooldown - FIXED_DT)

	var range_sq := stat_range * stat_range
	var max_tgts := stat_multishot
	var found := 0
	var prio_slot := -1

	# Fill up to max_tgts closest active enemies inside stat_range
	for i in MAX_ENEMIES:
		if e_active[i] == 0:
			continue
		var dsq := e_x[i] * e_x[i] + e_y[i] * e_y[i]
		if dsq > range_sq:
			continue
		if priority_target_id != -1 and e_id[i] == priority_target_id:
			prio_slot = i
			continue
		if found < max_tgts:
			_target_indices[found] = i
			_target_dist_sq[found] = dsq
			found += 1
		else:
			# Replace farthest among current selected targets
			var worst_k := 0
			var worst_d := _target_dist_sq[0]
			for k in range(1, found):
				if _target_dist_sq[k] > worst_d:
					worst_d = _target_dist_sq[k]
					worst_k = k
			if dsq < worst_d:
				_target_indices[worst_k] = i
				_target_dist_sq[worst_k] = dsq

	# Insert priority lock target into slot 0 if in range
	if prio_slot != -1:
		if found < max_tgts:
			_target_indices[found] = _target_indices[0] if found > 0 else prio_slot
			_target_dist_sq[found] = _target_dist_sq[0] if found > 0 else 0.0
			found += 1
		_target_indices[0] = prio_slot
		_target_dist_sq[0] = 0.0
	else:
		# Ensure closest target is index 0 for turret barrel aim
		if found > 1:
			var best_k := 0
			var best_d := _target_dist_sq[0]
			for k in range(1, found):
				if _target_dist_sq[k] < best_d:
					best_d = _target_dist_sq[k]
					best_k = k
			if best_k != 0:
				var tmp_i := _target_indices[0]
				var tmp_d := _target_dist_sq[0]
				_target_indices[0] = _target_indices[best_k]
				_target_dist_sq[0] = _target_dist_sq[best_k]
				_target_indices[best_k] = tmp_i
				_target_dist_sq[best_k] = tmp_d

	if found == 0:
		primary_target_idx = -1
		return

	primary_target_idx = _target_indices[0]
	var aim_x := e_x[primary_target_idx]
	var aim_y := e_y[primary_target_idx]
	var desired_angle := atan2(aim_y, aim_x)
	turret_angle = lerp_angle(turret_angle, desired_angle, minf(1.0, FIXED_DT * 16.0))

	if fire_cooldown <= 0.0:
		fire_cooldown = 1.0 / maxf(0.1, stat_attack_speed)
		muzzle_flash = 1.0
		if next_barrel == 0:
			recoil_left = 1.0
			next_barrel = 1
		else:
			recoil_right = 1.0
			next_barrel = 0

		var side_sign := -1.0 if next_barrel == 1 else 1.0
		var cos_a := cos(turret_angle)
		var sin_a := sin(turret_angle)
		var muzzle_x := cos_a * 1.45 - sin_a * (0.42 * side_sign)
		var muzzle_y := sin_a * 1.45 + cos_a * (0.42 * side_sign)

		for k in found:
			var ti := _target_indices[k]
			var dx := e_x[ti] - muzzle_x
			var dy := e_y[ti] - muzzle_y
			var inv_d := 1.0 / sqrt(maxf(dx * dx + dy * dy, 0.0001))
			var is_crit := _rng.randf() < stat_crit_chance
			var dmg := stat_damage * (stat_crit_factor if is_crit else 1.0)
			var col := COL_GOLD if is_crit else COL_CYAN
			_spawn_bolt(false, muzzle_x, muzzle_y, dx * inv_d * 29.0, dy * inv_d * 29.0, dmg, e_id[ti], is_crit, col)

		_push_audio(SFX_PULSE_SHOT)


func _spawn_bolt(is_enemy: bool, x: float, y: float, vx: float, vy: float, dmg: float, target_id: int, is_crit: bool, col: int) -> void:
	for _attempt in MAX_BOLTS:
		var idx := _bolt_cursor
		_bolt_cursor = (_bolt_cursor + 1) % MAX_BOLTS
		if b_active[idx] == 0:
			b_active[idx] = 1
			b_is_enemy[idx] = 1 if is_enemy else 0
			b_x[idx] = x
			b_y[idx] = y
			b_prev_x[idx] = x
			b_prev_y[idx] = y
			b_vx[idx] = vx
			b_vy[idx] = vy
			b_dmg[idx] = dmg
			b_life[idx] = 1.5 if not is_enemy else 2.6
			b_target_id[idx] = target_id
			b_crit[idx] = 1 if is_crit else 0
			b_color[idx] = col
			active_bolt_count += 1
			return


func _step_bolts() -> void:
	for i in MAX_BOLTS:
		if b_active[i] == 0:
			continue
		b_life[i] -= FIXED_DT
		if b_life[i] <= 0.0:
			b_active[i] = 0
			active_bolt_count -= 1
			continue

		var prev_bx := b_x[i]
		var prev_by := b_y[i]
		b_prev_x[i] = prev_bx
		b_prev_y[i] = prev_by
		var bx := prev_bx + b_vx[i] * FIXED_DT
		var by := prev_by + b_vy[i] * FIXED_DT
		b_x[i] = bx
		b_y[i] = by

		if b_is_enemy[i] == 1:
			if bx * bx + by * by <= CORE_RADIUS * CORE_RADIUS:
				_damage_core(b_dmg[i])
				_spawn_spark_burst(bx, by, COL_VIOLET, 4)
				b_active[i] = 0
				active_bolt_count -= 1
			continue

		# Player bolt hit check against active enemies (fast AABB pre-reject)
		var hit_idx := -1
		for j in MAX_ENEMIES:
			if e_active[j] == 0:
				continue
			var r := e_radius[j] + 0.38
			var dx := bx - e_x[j]
			if dx > r or dx < -r:
				continue
			var dy := by - e_y[j]
			if dy > r or dy < -r:
				continue
			if dx * dx + dy * dy <= r * r:
				hit_idx = j
				break

		if hit_idx != -1:
			var bspd := sqrt(maxf(b_vx[i] * b_vx[i] + b_vy[i] * b_vy[i], 0.0001))
			var dir_x := b_vx[i] / bspd
			var dir_y := b_vy[i] / bspd
			apply_damage_to_enemy(hit_idx, b_dmg[i], b_crit[i] == 1, dir_x, dir_y)
			b_active[i] = 0
			active_bolt_count -= 1
		elif bx * bx + by * by > (WORLD_RADIUS + 3.0) * (WORLD_RADIUS + 3.0):
			b_active[i] = 0
			active_bolt_count -= 1


func apply_damage_to_enemy(idx: int, raw_damage: float, is_crit: bool, dir_x: float = 0.0, dir_y: float = 0.0) -> float:
	if idx < 0 or idx >= MAX_ENEMIES or e_active[idx] == 0:
		return 0.0

	var final_dmg := raw_damage
	if e_protected[idx] == 1:
		final_dmg *= (1.0 - PROTECTOR_DAMAGE_REDUCTION)

	e_hp[idx] -= final_dmg
	e_hit_flash[idx] = 1.0

	# Lifesteal heal
	if stat_lifesteal > 0.0 and core_hp > 0.0 and core_hp < stat_max_hp:
		core_hp = minf(stat_max_hp, core_hp + final_dmg * stat_lifesteal)

	# Knockback impulse
	var kb := stat_knockback * (1.0 - e_kb_resist[idx])
	if kb > 0.0:
		e_kx[idx] += dir_x * kb
		e_ky[idx] += dir_y * kb

	if is_crit:
		_push_audio(SFX_CRIT_HIT)
		_spawn_spark_burst(e_x[idx], e_y[idx], COL_GOLD, 5)
		_push_popup(e_x[idx], e_y[idx], final_dmg, 0.0, POPUP_CRIT)
	else:
		_spawn_spark_burst(e_x[idx], e_y[idx], COL_EMERALD if e_protected[idx] == 1 else COL_CYAN, 2)

	if e_hp[idx] <= 0.0:
		_kill_enemy(idx)

	return final_dmg


func _kill_enemy(idx: int) -> void:
	var arch := e_arch[idx]
	var ex := e_x[idx]
	var ey := e_y[idx]
	var eid := e_id[idx]

	var earned_cash := e_cash[idx] * stat_cash_bonus
	var earned_coins := e_coin[idx] * stat_coin_bonus
	cash += earned_cash
	workshop_coins += earned_coins
	run_coins_earned += earned_coins
	run_kills += 1
	total_kills += 1
	coin_arc_seq += 1
	last_kill_x = ex
	last_kill_y = ey
	last_kill_reward = maxi(1, int(round(earned_cash)))

	e_active[idx] = 0
	e_protected[idx] = 0
	active_enemy_count -= 1
	if priority_target_id == eid:
		priority_target_id = -1

	var burst_col := COL_CYAN
	var burst_count := 6
	match arch:
		ARCH_DART: burst_col = COL_GOLD
		ARCH_ARTILLERY: burst_col = COL_VIOLET
		ARCH_BASTION:
			burst_col = COL_CORAL
			burst_count = 9
		ARCH_WARDEN:
			burst_col = COL_CRIMSON
			burst_count = 16
			_set_banner("★ +%d" % int(round(earned_coins)), 2.2)
		ARCH_PROTECTOR:
			burst_col = COL_EMERALD
			burst_count = 10

	_spawn_spark_burst(ex, ey, burst_col, burst_count)
	_push_popup(ex, ey, earned_cash, earned_coins, POPUP_BOSS if arch == ARCH_WARDEN else POPUP_KILL)
	_push_audio(SFX_ENEMY_KILL)


func _damage_core(raw_dmg: float) -> void:
	if game_over:
		return
	var mitigated := maxf(1.0, raw_dmg * (1.0 - stat_armor))
	core_hp -= mitigated
	shield_flash = 1.0
	_push_popup(0.0, 0.0, mitigated, 0.0, POPUP_CORE_HIT)
	_push_audio(SFX_CORE_HIT)
	if core_hp <= 0.0:
		core_hp = 0.0
		game_over = true
		_set_banner("W%d" % wave, 3.0)
		_push_audio(SFX_GAME_OVER)
		save_persistent()


func _spawn_spark_burst(x: float, y: float, col: int, count: int) -> void:
	for _n in count:
		var idx := _spark_cursor
		_spark_cursor = (_spark_cursor + 1) % MAX_SPARKS
		if p_active[idx] == 0:
			active_spark_count += 1
		var ang := _rng.randf() * TAU
		var spd := 2.4 + _rng.randf() * 5.2
		p_active[idx] = 1
		p_x[idx] = x
		p_y[idx] = y
		p_z[idx] = 0.55 + _rng.randf() * 0.45
		p_vx[idx] = cos(ang) * spd
		p_vy[idx] = sin(ang) * spd
		p_vz[idx] = 2.0 + _rng.randf() * 3.5
		p_max_life[idx] = 0.22 + _rng.randf() * 0.24
		p_life[idx] = p_max_life[idx]
		p_size[idx] = 0.16 + _rng.randf() * 0.14
		p_color[idx] = col


func _step_sparks() -> void:
	for i in MAX_SPARKS:
		if p_active[i] == 0:
			continue
		p_life[i] -= FIXED_DT
		if p_life[i] <= 0.0:
			p_active[i] = 0
			active_spark_count -= 1
			continue
		p_x[i] += p_vx[i] * FIXED_DT
		p_y[i] += p_vy[i] * FIXED_DT
		p_vz[i] -= 11.5 * FIXED_DT
		p_z[i] = maxf(0.05, p_z[i] + p_vz[i] * FIXED_DT)
		var drag := maxf(0.0, 1.0 - 4.0 * FIXED_DT)
		p_vx[i] *= drag
		p_vy[i] *= drag


func select_priority_target_near(world_x: float, world_y: float, max_pick_dist: float = 3.2) -> int:
	var best_id := -1
	var best_dsq := max_pick_dist * max_pick_dist
	for i in MAX_ENEMIES:
		if e_active[i] == 0:
			continue
		var dx := e_x[i] - world_x
		var dy := e_y[i] - world_y
		var dsq := dx * dx + dy * dy
		if dsq < best_dsq:
			best_dsq = dsq
			best_id = e_id[i]
	priority_target_id = best_id
	return best_id


func _set_banner(text: String, duration: float) -> void:
	last_event_banner = text
	last_event_timer = duration


func _push_audio(event_id: int) -> void:
	if _audio_count >= AUDIO_QUEUE_CAP:
		return
	_audio_queue[_audio_write] = event_id
	_audio_write = (_audio_write + 1) % AUDIO_QUEUE_CAP
	_audio_count += 1


func pop_audio_event() -> int:
	if _audio_count <= 0:
		return SFX_NONE
	var ev := _audio_queue[_audio_read]
	_audio_read = (_audio_read + 1) % AUDIO_QUEUE_CAP
	_audio_count -= 1
	return ev


func _push_popup(x: float, y: float, val: float, coin: float, ptype: int) -> void:
	if _pop_count >= POPUP_QUEUE_CAP:
		return
	_pop_x[_pop_write] = x
	_pop_y[_pop_write] = y
	_pop_val[_pop_write] = val
	_pop_coin[_pop_write] = coin
	_pop_type[_pop_write] = ptype
	_pop_write = (_pop_write + 1) % POPUP_QUEUE_CAP
	_pop_count += 1


func pop_popup_event() -> bool:
	if _pop_count <= 0:
		return false
	last_pop_x = _pop_x[_pop_read]
	last_pop_y = _pop_y[_pop_read]
	last_pop_val = _pop_val[_pop_read]
	last_pop_coin = _pop_coin[_pop_read]
	last_pop_type = _pop_type[_pop_read]
	_pop_read = (_pop_read + 1) % POPUP_QUEUE_CAP
	_pop_count -= 1
	return true


# =============================================================================
# DETERMINISTIC OFFLINE RUN SIMULATOR (No wall-clock or UI dependencies)
# =============================================================================
func simulate_offline_run(elapsed_sec: float, seed_value: int = 0x51A7E001) -> Dictionary:
	var requested := maxf(0.0, elapsed_sec)
	var was_capped := requested > BASE_OFFLINE_CAP_SEC
	var budget := minf(requested, BASE_OFFLINE_CAP_SEC)

	var sim_run_levels: Dictionary = run_levels.duplicate(true)
	var cur_wave := maxi(1, wave)
	var start_wave := cur_wave
	var hp := core_hp if core_hp > 0.0 else stat_max_hp

	if budget <= 0.0:
		return {
			"start_wave": start_wave,
			"end_wave": start_wave,
			"waves_cleared": 0,
			"elapsed_requested_sec": requested,
			"budget_sec": 0.0,
			"cap_sec": BASE_OFFLINE_CAP_SEC,
			"simulated_sec": 0.0,
			"was_capped": false,
			"survived": true,
			"cash_earned": 0.0,
			"coins_earned": 0.0,
			"enemies_destroyed": 0,
			"free_upgrades_triggered": 0,
			"end_hp": hp,
			"updated_run_levels": sim_run_levels,
		}

	var off_rng := RandomNumberGenerator.new()
	off_rng.seed = (seed_value ^ (start_wave * 2654435761)) & 0x7FFFFFFF

	var remaining_sec := budget
	var total_cash := 0.0
	var total_coins := 0.0
	var total_enemies := 0
	var total_free := 0
	var survived := true

	while remaining_sec > 0.0:
		var stats := _compute_stats_from_levels(workshop_levels, sim_run_levels)
		var quota := mini(MAX_ENEMIES - 10, 9 + int(cur_wave * 2.6))
		var spawn_iv := maxf(0.14, 0.72 * pow(0.955, float(cur_wave - 1)))
		var wave_duration := float(quota) * spawn_iv + 3.2

		if remaining_sec < wave_duration * 0.55:
			break

		var w_hp_scale := pow(1.175, float(maxi(0, cur_wave - 1)))
		var w_dmg_scale := pow(1.105, float(maxi(0, cur_wave - 1)))
		var w_val_scale := 1.0 + float(maxi(0, cur_wave - 1)) * 0.18
		var is_boss_wave := (cur_wave % 10 == 0)

		# Effective Tower DPS (crit EV + multishot efficiency + range containment)
		var crit_ev: float = 1.0 + float(stats["crit_chance"]) * (float(stats["crit_factor"]) - 1.0)
		var ms_eff: float = 1.0 + float(int(stats["multishot"]) - 1) * 0.78
		var raw_dps: float = float(stats["damage"]) * float(stats["attack_speed"]) * crit_ev * ms_eff

		# Protector aura tax on waves 4+
		var aura_factor := 0.86 if cur_wave >= 4 else 1.0
		var effective_dps := raw_dps * aura_factor

		# Total wave EHP & incoming pressure
		var avg_enemy_hp := (30.0 + (8.0 if cur_wave >= 5 else 0.0)) * w_hp_scale
		var total_wave_hp := float(quota) * avg_enemy_hp + (380.0 * w_hp_scale if is_boss_wave else 0.0)
		var time_to_clear := total_wave_hp / maxf(1.0, effective_dps)

		# Knockback + range containment reduces how many enemies reach core
		var containment := clampf(
			(float(stats["range"]) / 18.0) * 0.45 + (float(stats["knockback"]) / 10.0) * 0.38,
			0.15,
			0.88
		)
		var pressure_ratio := maxf(0.0, (time_to_clear / wave_duration) - (0.55 + containment * 0.45))
		var incoming_raw := pressure_ratio * float(quota) * 9.5 * w_dmg_scale * (1.55 if is_boss_wave else 1.0)
		var incoming_net := incoming_raw * (1.0 - float(stats["armor"]))
		var sustain := (float(stats["regen"]) * wave_duration) + (total_wave_hp * float(stats["lifesteal"]) * 0.55)

		hp = minf(float(stats["max_hp"]), hp + sustain - incoming_net)
		if hp <= 0.0:
			# Partial credit before core breach
			var frac := clampf(1.0 - absf(hp) / maxf(1.0, incoming_net), 0.15, 0.85)
			var killed_part := int(round(float(quota) * frac))
			total_enemies += killed_part
			total_cash += float(killed_part) * 8.5 * w_val_scale * float(stats["cash_bonus"])
			total_coins += float(killed_part) * 1.45 * (1.0 + float(cur_wave - 1) * 0.14) * float(stats["coin_bonus"])
			hp = 0.0
			survived = false
			remaining_sec = maxf(0.0, remaining_sec - wave_duration * frac)
			break

		# Full wave cleared
		var kill_cash := float(quota) * 8.5 * w_val_scale + (85.0 * w_val_scale if is_boss_wave else 0.0)
		var wave_cash := 18.0 + float(cur_wave) * 7.5
		total_cash += (kill_cash + wave_cash) * float(stats["cash_bonus"])

		var kill_coins := float(quota) * 1.45 * (1.0 + float(cur_wave - 1) * 0.14) + (18.0 * (1.0 + float(cur_wave - 1) * 0.14) if is_boss_wave else 0.0)
		var wave_coins := 3.0 + float(cur_wave) * 1.1
		total_coins += (kill_coins + wave_coins) * float(stats["coin_bonus"])
		total_enemies += quota + (1 if is_boss_wave else 0)

		# Free Upgrade % procs per wave
		var fu_chance: float = float(stats["free_upgrade"])
		for tab_name in ["offense", "defense", "utility"]:
			if off_rng.randf() < fu_chance:
				var eligible: Array[String] = []
				for def in UPGRADE_DEFS:
					if def["tab"] == tab_name:
						var tot := int(workshop_levels.get(def["id"], 0)) + int(sim_run_levels.get(def["id"], 0))
						if tot < int(def["max_lv"]):
							eligible.append(def["id"])
				if not eligible.is_empty():
					var pick := eligible[off_rng.randi_range(0, eligible.size() - 1)]
					sim_run_levels[pick] = int(sim_run_levels[pick]) + 1
					total_free += 1

		remaining_sec -= wave_duration
		cur_wave += 1

	return {
		"start_wave": start_wave,
		"end_wave": cur_wave,
		"waves_cleared": cur_wave - start_wave,
		"elapsed_requested_sec": requested,
		"budget_sec": budget,
		"cap_sec": BASE_OFFLINE_CAP_SEC,
		"simulated_sec": budget - remaining_sec,
		"was_capped": was_capped,
		"survived": survived,
		"cash_earned": roundf(total_cash),
		"coins_earned": roundf(total_coins),
		"enemies_destroyed": total_enemies,
		"free_upgrades_triggered": total_free,
		"end_hp": roundf(hp),
		"updated_run_levels": sim_run_levels,
	}


func apply_offline_report(report: Dictionary, should_save: bool = true) -> void:
	cash += float(report["cash_earned"])
	workshop_coins += float(report["coins_earned"])
	run_coins_earned += float(report["coins_earned"])
	run_kills += int(report["enemies_destroyed"])
	total_kills += int(report["enemies_destroyed"])
	free_upgrades_run += int(report["free_upgrades_triggered"])

	var updated: Dictionary = report["updated_run_levels"]
	for uid in updated.keys():
		run_levels[uid] = int(updated[uid])
	recompute_stats()

	var end_w := int(report["end_wave"])
	if end_w > best_wave:
		best_wave = end_w

	if bool(report["survived"]):
		clear_pools()
		core_hp = clampf(float(report["end_hp"]), 1.0, stat_max_hp)
		game_over = false
		_setup_wave(end_w)
		_set_banner("★ +%d" % int(report["coins_earned"]), 2.6)
	else:
		clear_pools()
		wave = end_w
		core_hp = 0.0
		game_over = true
		_set_banner("W%d" % end_w, 2.6)
	if should_save:
		save_persistent()


func _compute_stats_from_levels(w_lv: Dictionary, r_lv: Dictionary) -> Dictionary:
	var lv := func(id: String) -> float:
		return float(int(w_lv.get(id, 0)) + int(r_lv.get(id, 0)))
	var lv_dmg: float = lv.call("damage")
	var lv_hp: float = lv.call("max_hp")
	return {
		"damage": 14.0 + lv_dmg * 4.8 * (1.0 + lv_dmg * 0.028),
		"attack_speed": minf(12.0, 1.6 + lv.call("attack_speed") * 0.22),
		"crit_chance": minf(0.85, 0.08 + lv.call("crit_chance") * 0.025),
		"crit_factor": minf(8.0, 1.75 + lv.call("crit_factor") * 0.25),
		"range": minf(21.5, 12.5 + lv.call("range") * 0.60),
		"multishot": mini(6, 1 + int(lv.call("multishot"))),
		"max_hp": 160.0 + lv_hp * 46.0 * (1.0 + lv_hp * 0.022),
		"regen": 1.2 + lv.call("regen") * 0.95,
		"armor": minf(0.80, 0.04 + lv.call("armor") * 0.025),
		"knockback": minf(14.0, 2.4 + lv.call("knockback") * 0.50),
		"lifesteal": minf(0.25, 0.015 + lv.call("lifesteal") * 0.008),
		"cash_bonus": 1.0 + lv.call("cash_bonus") * 0.14,
		"coin_bonus": 1.0 + lv.call("coin_bonus") * 0.16,
		"free_upgrade": minf(0.65, 0.06 + lv.call("free_upgrade") * 0.03),
	}


# =============================================================================
# PERSISTENT SAVE / LOAD (user://aegiscore_save.json)
# =============================================================================
static func compute_offline_elapsed_sec(saved_unix: int, now_unix: int) -> float:
	if saved_unix <= 0 or now_unix <= saved_unix:
		return 0.0
	var elapsed := float(now_unix - saved_unix)
	if elapsed < MIN_OFFLINE_CLAIM_SEC:
		return 0.0
	return elapsed


func build_pending_offline_report(seed_value: int = 0x51A7E001) -> Dictionary:
	if pending_offline_elapsed_sec < MIN_OFFLINE_CLAIM_SEC:
		return {}
	return simulate_offline_run(pending_offline_elapsed_sec, seed_value)


func claim_pending_offline_earnings(seed_value: int = 0x51A7E001, should_save: bool = true) -> Dictionary:
	var report := build_pending_offline_report(seed_value)
	pending_offline_elapsed_sec = 0.0
	if report.is_empty():
		return {}
	apply_offline_report(report, should_save)
	return report


func save_persistent(path: String = DEFAULT_SAVE_PATH, now_unix: int = -1) -> bool:
	var stamp: int = int(Time.get_unix_time_from_system()) if now_unix < 0 else now_unix
	last_saved_unix = stamp
	var payload := {
		"version": 1,
		"workshop_coins": workshop_coins,
		"workshop_levels": workshop_levels,
		"best_wave": best_wave,
		"total_kills": total_kills,
		"total_runs": total_runs,
		"pref_quality": pref_quality,
		"pref_oled_dimmer": pref_oled_dimmer,
		"pref_muted": pref_muted,
		"last_saved_unix": stamp,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload, "  "))
	f.close()
	return true


func load_persistent(path: String = DEFAULT_SAVE_PATH, now_unix: int = -1) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var raw := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var data: Dictionary = parsed
	workshop_coins = maxf(0.0, float(data.get("workshop_coins", 0.0)))
	best_wave = maxi(1, int(data.get("best_wave", 1)))
	total_kills = maxi(0, int(data.get("total_kills", 0)))
	total_runs = maxi(0, int(data.get("total_runs", 0)))
	pref_quality = clampi(int(data.get("pref_quality", 1)), 0, 2)
	pref_oled_dimmer = bool(data.get("pref_oled_dimmer", false))
	pref_muted = bool(data.get("pref_muted", false))
	last_saved_unix = maxi(0, int(data.get("last_saved_unix", 0)))
	var now: int = int(Time.get_unix_time_from_system()) if now_unix < 0 else now_unix
	pending_offline_elapsed_sec = compute_offline_elapsed_sec(last_saved_unix, now)

	var wl: Variant = data.get("workshop_levels", {})
	if typeof(wl) == TYPE_DICTIONARY:
		for def in UPGRADE_DEFS:
			var uid: String = def["id"]
			workshop_levels[uid] = maxi(0, int(wl.get(uid, 0)))

	recompute_stats()
	core_hp = stat_max_hp
	return true
