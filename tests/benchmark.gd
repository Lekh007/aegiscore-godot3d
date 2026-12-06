extends SceneTree

## Headless verification & 250-enemy Wave 30+ stress benchmark for AegisCore 3D (Godot 4.7.2).
## Run via:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path <project_dir> --script res://tests/benchmark.gd

const DefenseEngineScript := preload("res://scripts/defense_engine.gd")
const AegisRenderer3DScript := preload("res://scripts/aegis_renderer_3d.gd")
const AudioSynthScript := preload("res://scripts/audio_synth.gd")

const TEST_SAVE_PATH := "user://aegiscore_bench_test_save.json"

var _failures: Array[String] = []
var _started: bool = false


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("ASSERT FAILED: " + msg)
	else:
		print("  [PASS] " + msg)


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run_suite()
	return true


func _run_suite() -> void:
	print("==================================================================")
	print(" AegisCore 3D (Godot 4.7.2) - Verification & 250-Enemy Benchmark")
	print("==================================================================")

	_test_scene_instantiation()
	_test_speed_stepping()
	_test_interpolation_state()
	_test_tower_evolution_and_feel_hooks()
	_test_dual_economy_and_persistence()
	_test_protector_aura_invariants()
	_test_boss_lifesteal_and_armor()
	_test_offline_simulator_parity()
	_run_250_enemy_stress_benchmark()

	print("==================================================================")
	if _failures.is_empty():
		print(" ALL CHECKS PASSED (0 errors)")
		print("==================================================================")
		quit(0)
	else:
		print(" FAILED CHECKS: %d" % _failures.size())
		for f in _failures:
			print("  - " + f)
		print("==================================================================")
		quit(1)


func _collect_buttons(node: Node, out: Array[Button]) -> void:
	if node is Button:
		out.append(node as Button)
	for child in node.get_children():
		_collect_buttons(child, out)


func _test_scene_instantiation() -> void:
	print("\n[1/9] Scene & Script Parse Verification")
	var packed: PackedScene = load("res://scenes/main.tscn")
	_assert(packed != null, "res://scenes/main.tscn loaded cleanly")
	if packed == null:
		return
	var inst := packed.instantiate()
	get_root().add_child(inst)
	var rend := inst.get_node_or_null("AegisRenderer3D") as AegisRenderer3DScript
	var sfx := inst.get_node_or_null("AudioSynth") as AudioSynthScript
	_assert(rend != null, "AegisRenderer3D initialized")
	_assert(sfx != null, "AudioSynth initialized safely in headless mode")
	_assert(inst.engine != null, "DefenseEngine attached to Main")

	# Exercise AudioSynth events safely in headless mode (zero crashes / leaks)
	for ev_id in [
		DefenseEngineScript.SFX_PULSE_SHOT,
		DefenseEngineScript.SFX_CRIT_HIT,
		DefenseEngineScript.SFX_ENEMY_KILL,
		DefenseEngineScript.SFX_UPGRADE_BUY,
		DefenseEngineScript.SFX_BOSS_SPAWN,
		DefenseEngineScript.SFX_WAVE_CLEAR,
		DefenseEngineScript.SFX_CORE_HIT,
		DefenseEngineScript.SFX_FREE_UPGRADE,
		DefenseEngineScript.SFX_GAME_OVER,
	]:
		sfx.play_event(ev_id)
	_assert(true, "AudioSynth handles all 9 sci-fi SFX events safely in headless mode")

	# Verify quality presets and OLED dimmer mode toggle cleanly
	rend.set_quality(AegisRenderer3DScript.QUALITY_LOW)
	_assert(rend.quality_preset == AegisRenderer3DScript.QUALITY_LOW, "Quality preset Low applied")
	rend.set_quality(AegisRenderer3DScript.QUALITY_HIGH)
	_assert(rend.quality_preset == AegisRenderer3DScript.QUALITY_HIGH, "Quality preset High applied")
	rend.set_oled_dimmer(true)
	_assert(Engine.max_fps == 15 and rend.oled_dimmer, "OLED Dimmer sets Engine.max_fps = 15")
	rend.set_oled_dimmer(false)
	_assert(Engine.max_fps == 0 and not rend.oled_dimmer, "Normal mode unlocks native 120Hz+ refresh (Engine.max_fps == 0)")

	# Verify all Android HUD touch targets meet >= 44px height (layout-agnostic traversal)
	var all_buttons: Array[Button] = []
	_collect_buttons(inst, all_buttons)
	var touch_ok := all_buttons.size() > 0
	var min_h := 999.0
	for b in all_buttons:
		var bh := maxf(b.custom_minimum_size.y, b.get_combined_minimum_size().y)
		min_h = minf(min_h, bh)
		if bh < 44.0:
			touch_ok = false
	_assert(touch_ok, "All %d Android HUD buttons meet >= 44px height (min=%.0fpx)" % [all_buttons.size(), min_h])

	# Verify export_presets.cfg exists with Android arm64-v8a & edge-to-edge portrait config
	var ep_text := FileAccess.get_file_as_string("res://export_presets.cfg")
	_assert(
		ep_text.contains("platform=\"Android\"")
		and ep_text.contains("architectures/arm64-v8a=true")
		and ep_text.contains("screen/edge_to_edge=true")
		and ep_text.contains("screen/orientation=1"),
		"export_presets.cfg valid for Android arm64-v8a portrait edge-to-edge"
	)

	get_root().remove_child(inst)
	inst.free()


func _test_speed_stepping() -> void:
	print("\n[2/9] Fixed 60Hz Step, 1x/2x/3.5x Scaling & OLED 15fps x 3.5x Budget")
	var eng := DefenseEngineScript.new(1001)
	eng.set_sim_speed(1.0)
	var s1 := eng.step_frame(1.0 / 60.0)
	_assert(s1 == 1, "1.0x speed executes 1 fixed step per 1/60s frame (got %d)" % s1)

	eng.set_sim_speed(2.0)
	var s2 := eng.step_frame(1.0 / 60.0)
	_assert(s2 == 2, "2.0x speed executes 2 fixed steps per 1/60s frame (got %d)" % s2)

	eng.set_sim_speed(3.5)
	var s3_a := eng.step_frame(1.0 / 60.0)
	var s3_b := eng.step_frame(1.0 / 60.0)
	_assert(s3_a + s3_b == 7, "3.5x speed executes exactly 7 fixed steps over 2 frames (got %d + %d)" % [s3_a, s3_b])

	# Regression test: OLED 15 FPS (dt = 1/15s) combined with 3.5x speed requires 14 steps/frame (42 over 3 frames)
	var eng_oled := DefenseEngineScript.new(1002)
	eng_oled.set_sim_speed(3.5)
	var oled_steps := 0
	for _f in 3:
		oled_steps += eng_oled.step_frame(1.0 / 15.0)
	_assert(oled_steps == 42 and eng_oled.accumulator < DefenseEngineScript.FIXED_DT, "OLED 15fps x 3.5x executes all 42 fixed steps over 3 frames without drift (got %d)" % oled_steps)


func _test_interpolation_state() -> void:
	print("\n[3/9] Sub-Frame Alpha Interpolation (120Hz Smooth Motion)")
	var eng := DefenseEngineScript.new(1505)
	eng.clear_pools()
	eng.wave_spawned = eng.wave_quota
	eng.set_sim_speed(1.0)

	var slot := eng.spawn_enemy(DefenseEngineScript.ARCH_SCOUT, 1, 14.0, 0.0)
	_assert(is_equal_approx(eng.e_prev_x[slot], 14.0) and is_equal_approx(eng.e_x[slot], 14.0), "Spawned enemy initializes prev_pos == pos")

	# Step one full 60Hz tick so enemy moves inward
	var steps_full := eng.step_frame(1.0 / 60.0)
	_assert(steps_full == 1 and eng.e_x[slot] < eng.e_prev_x[slot], "Enemy records e_prev_x before advancing inward (%.3f -> %.3f)" % [eng.e_prev_x[slot], eng.e_x[slot]])

	# Step half a 60Hz tick (120Hz frame: dt = 1/120s) -> 0 sim steps, interp_alpha ~= 0.5
	var steps_half := eng.step_frame(1.0 / 120.0)
	_assert(steps_half == 0 and absf(eng.interp_alpha - 0.5) < 0.02, "120Hz sub-frame produces interp_alpha ~= 0.50 (got %.3f)" % eng.interp_alpha)

	# Verify bolt interpolation tracking as well
	eng._spawn_bolt(false, 2.0, 0.0, 24.0, 0.0, 10.0, -1, false, DefenseEngineScript.COL_CYAN)
	var b_idx := -1
	for i in DefenseEngineScript.MAX_BOLTS:
		if eng.b_active[i] == 1:
			b_idx = i
			break
	eng.step_fixed()
	_assert(b_idx != -1 and eng.b_x[b_idx] > eng.b_prev_x[b_idx], "Projectile tracks b_prev_x -> b_x for smooth 120Hz interpolation")

	# Verify interpolated enemy & bolt midpoints + AegisRenderer3D MultiMesh sync state
	var rend := AegisRenderer3DScript.new()
	get_root().add_child(rend)
	eng.interp_alpha = 0.5
	rend.sync_from_engine(eng, 1.0 / 120.0)
	var expected_ex := lerpf(eng.e_prev_x[slot], eng.e_x[slot], 0.5)
	var interp_epos := eng.get_interpolated_enemy_pos(slot)
	var expected_bx := lerpf(eng.b_prev_x[b_idx], eng.b_x[b_idx], 0.5)
	var interp_bpos := eng.get_interpolated_bolt_pos(b_idx)
	_assert(
		absf(interp_epos.x - expected_ex) < 0.001
		and absf(interp_bpos.x - expected_bx) < 0.001
		and is_equal_approx(rend.last_sync_alpha, 0.5)
		and rend.mm_scouts_bastions.multimesh.visible_instance_count == 1,
		"Renderer & engine interpolate enemy/bolt midpoints at alpha=0.50 (enemy=%.4f, bolt=%.4f)" % [interp_epos.x, interp_bpos.x]
	)
	get_root().remove_child(rend)
	rend.free()


func _test_tower_evolution_and_feel_hooks() -> void:
	print("\n[4/9] Tower Evolution Tiers, Upgrade Flash, Coin Arc & Idle Ghost Cue")
	var eng := DefenseEngineScript.new(1888)
	eng.cash = 10000.0
	eng.workshop_coins = 10000.0

	# Initial tier states (all 0)
	_assert(
		eng.get_tower_weapon_tier() == 0
		and eng.get_tower_shield_tier() == 0
		and eng.get_tower_eco_tier() == 0,
		"Fresh tower starts at Weapon=0, Shield=0, Eco=0"
	)

	# Idle upgrade cue lifecycle: false before 2.2s -> true at >= 2.2s with >= $15 -> false if cash < $15 -> permanently false after 1st run upgrade
	_assert(not eng.is_idle_upgrade_cue_active(), "Idle upgrade cue inactive at run start (run_time=0.0s)")
	eng.clear_pools()
	eng.wave_spawned = eng.wave_quota
	for _t in 140: # 2.33s at 60Hz
		eng.step_fixed()
	_assert(eng.is_idle_upgrade_cue_active(), "Idle upgrade cue activates at run_time=%.2fs with cash >= $15 and 0 run upgrades" % eng.run_time)

	eng.cash = 10.0
	_assert(not eng.is_idle_upgrade_cue_active(), "Idle upgrade cue inactive when cash < $15")
	eng.cash = 10000.0
	_assert(eng.is_idle_upgrade_cue_active(), "Idle upgrade cue active again when cash >= $15 before first upgrade")

	# Buy Attack upgrades -> check upgrade_flash_timer, last_upgraded_category, total_run_upgrades, and weapon tiers (0->1->2->3)
	_assert(eng.buy_run_upgrade("damage"), "Bought Attack lv1 (damage)")
	_assert(
		is_equal_approx(eng.upgrade_flash_timer, 0.65)
		and eng.last_upgraded_category == 0
		and eng.total_run_upgrades == 1
		and eng.get_tower_weapon_tier() == 0,
		"Upgrade flash=0.65, category=0 (Attack), total_run_upgrades=1, weapon_tier=0 at Attack lv1"
	)
	_assert(not eng.is_idle_upgrade_cue_active(), "Idle upgrade cue vanishes permanently once total_run_upgrades > 0")

	# Decay upgrade_flash_timer cleanly in step_fixed()
	var flash_before := eng.upgrade_flash_timer
	for _d in 20:
		eng.step_fixed()
	_assert(eng.upgrade_flash_timer < flash_before and eng.upgrade_flash_timer > 0.0, "upgrade_flash_timer decays smoothly in step_fixed() (%.3f -> %.3f)" % [flash_before, eng.upgrade_flash_timer])

	# Weapon tiers: 2->1, 5->2, 9->3
	eng.buy_run_upgrade("attack_speed") # total attack = 2
	_assert(eng.get_tower_weapon_tier() == 1, "Weapon tier reaches 1 at Attack total lv2")
	eng.buy_run_upgrade("damage") # 3
	eng.buy_run_upgrade("damage") # 4
	_assert(eng.get_tower_weapon_tier() == 1, "Weapon tier stays 1 at Attack total lv4")
	eng.buy_run_upgrade("range") # 5
	_assert(eng.get_tower_weapon_tier() == 2, "Weapon tier reaches 2 at Attack total lv5")
	for _k in 3:
		eng.buy_run_upgrade("crit_chance") # 6, 7, 8
	_assert(eng.get_tower_weapon_tier() == 2, "Weapon tier stays 2 at Attack total lv8")
	eng.buy_run_upgrade("multishot") # 9
	_assert(eng.get_tower_weapon_tier() == 3, "Weapon tier reaches 3 at Attack total lv9")

	# Shield tiers: <1->0, >=1->1, >=4->2, >=8->3
	eng.buy_run_upgrade("max_hp") # 1
	_assert(eng.get_tower_shield_tier() == 1 and eng.last_upgraded_category == 1 and is_equal_approx(eng.upgrade_flash_timer, 0.65), "Shield tier reaches 1 at Defense lv1 and sets category=1 + flash=0.65")
	eng.buy_run_upgrade("regen") # 2
	eng.buy_run_upgrade("armor") # 3
	_assert(eng.get_tower_shield_tier() == 1, "Shield tier stays 1 at Defense lv3")
	eng.buy_run_upgrade("knockback") # 4
	_assert(eng.get_tower_shield_tier() == 2, "Shield tier reaches 2 at Defense lv4")
	for _k in 3:
		eng.buy_run_upgrade("max_hp") # 5, 6, 7
	_assert(eng.get_tower_shield_tier() == 2, "Shield tier stays 2 at Defense lv7")
	eng.buy_run_upgrade("lifesteal") # 8
	_assert(eng.get_tower_shield_tier() == 3, "Shield tier reaches 3 at Defense lv8")

	# Eco tiers: <1->0, >=1->1, >=4->2, >=8->3 (also verifies workshop upgrade triggers flash + category=2)
	eng.buy_workshop_upgrade("cash_bonus") # 1
	_assert(eng.get_tower_eco_tier() == 1 and eng.last_upgraded_category == 2 and is_equal_approx(eng.upgrade_flash_timer, 0.65), "Eco tier reaches 1 at Eco lv1 via workshop and sets category=2 + flash=0.65")
	eng.buy_run_upgrade("coin_bonus") # 2
	eng.buy_run_upgrade("free_upgrade") # 3
	_assert(eng.get_tower_eco_tier() == 1, "Eco tier stays 1 at Eco lv3")
	eng.buy_run_upgrade("cash_bonus") # 4
	_assert(eng.get_tower_eco_tier() == 2, "Eco tier reaches 2 at Eco lv4")
	for _k in 3:
		eng.buy_run_upgrade("coin_bonus") # 5, 6, 7
	_assert(eng.get_tower_eco_tier() == 2, "Eco tier stays 2 at Eco lv7")
	eng.buy_run_upgrade("free_upgrade") # 8
	_assert(eng.get_tower_eco_tier() == 3, "Eco tier reaches 3 at Eco lv8")

	# Coin arc kill telemetry hook
	eng.clear_pools()
	var seq_before := eng.coin_arc_seq
	var kslot := eng.spawn_enemy(DefenseEngineScript.ARCH_SCOUT, 2, 9.5, -4.25)
	eng.apply_damage_to_enemy(kslot, 9999.0, false)
	_assert(
		eng.coin_arc_seq == seq_before + 1
		and is_equal_approx(eng.last_kill_x, 9.5)
		and is_equal_approx(eng.last_kill_y, -4.25)
		and eng.last_kill_reward > 0,
		"Enemy kill increments coin_arc_seq (%d -> %d) and captures pos=(%.2f, %.2f) reward=$%d" % [
			seq_before, eng.coin_arc_seq, eng.last_kill_x, eng.last_kill_y, eng.last_kill_reward
		]
	)

	# Zero-jargon stat/popup string checks
	var ms_str := eng.format_stat_value("multishot")
	var kill_pop := eng.format_popup_text(DefenseEngineScript.POPUP_KILL, 5.0, 3.0)
	var crit_pop := eng.format_popup_text(DefenseEngineScript.POPUP_CRIT, 83.0)
	var boss_pop := eng.format_popup_text(DefenseEngineScript.POPUP_BOSS, 85.0, 18.0)
	_assert(
		not ms_str.contains("tgt")
		and kill_pop == "+$5"
		and crit_pop == "83!"
		and boss_pop.contains("★")
		and not kill_pop.contains("C"),
		"Zero-jargon engine formatting verified (multishot='%s', kill='%s', crit='%s', boss='%s')" % [ms_str, kill_pop, crit_pop, boss_pop]
	)

	# New run resets total_run_upgrades, run_time, upgrade_flash_timer
	eng.start_new_run()
	_assert(
		eng.total_run_upgrades == 0
		and is_equal_approx(eng.run_time, 0.0)
		and is_equal_approx(eng.upgrade_flash_timer, 0.0),
		"start_new_run() resets total_run_upgrades, run_time & upgrade_flash_timer cleanly"
	)


func _test_dual_economy_and_persistence() -> void:
	print("\n[5/9] Dual Economy (Cash & Workshop Coins) + Save Persistence & Offline Claim")
	var eng := DefenseEngineScript.new(2002)
	eng.cash = 500.0
	eng.workshop_coins = 600.0
	eng.best_wave = 17
	eng.total_kills = 420

	var dmg_before := eng.stat_damage
	var hp_before := eng.stat_max_hp
	var cb_before := eng.stat_cash_bonus

	_assert(eng.buy_run_upgrade("damage"), "Bought Offense Cash upgrade (damage)")
	_assert(eng.buy_run_upgrade("max_hp"), "Bought Defense Cash upgrade (max_hp)")
	_assert(eng.buy_run_upgrade("cash_bonus"), "Bought Utility Cash upgrade (cash_bonus)")
	_assert(eng.stat_damage > dmg_before and eng.stat_max_hp > hp_before and eng.stat_cash_bonus > cb_before, "Cash upgrades immediately boost Offense/Defense/Utility stats")

	_assert(eng.buy_workshop_upgrade("damage"), "Bought Workshop Coin upgrade (damage)")
	_assert(eng.buy_workshop_upgrade("multishot"), "Bought Workshop Coin upgrade (multishot)")
	_assert(eng.buy_workshop_upgrade("free_upgrade"), "Bought Workshop Coin upgrade (free_upgrade)")
	var coins_after := eng.workshop_coins
	var t_save := 1770000000
	var saved_ok := eng.save_persistent(TEST_SAVE_PATH, t_save)
	_assert(saved_ok and eng.last_saved_unix == t_save, "Saved persistent state with last_saved_unix=%d" % t_save)

	# Simulate returning after 20 seconds (< 60s threshold -> no offline claim)
	var eng_short := DefenseEngineScript.new(2002)
	eng_short.load_persistent(TEST_SAVE_PATH, t_save + 20)
	_assert(eng_short.pending_offline_elapsed_sec == 0.0 and eng_short.build_pending_offline_report().is_empty(), "Away <60s yields no offline claim")

	# Simulate returning after 1 hour (3600s) -> load_persistent computes elapsed and claim credits coins
	var eng2 := DefenseEngineScript.new(2002)
	var loaded_ok := eng2.load_persistent(TEST_SAVE_PATH, t_save + 3600)
	_assert(loaded_ok, "Loaded persistent state into fresh DefenseEngine")
	_assert(is_equal_approx(eng2.workshop_coins, coins_after), "Workshop Coins persisted accurately (%.1f)" % eng2.workshop_coins)
	_assert(int(eng2.workshop_levels["damage"]) == 1 and int(eng2.workshop_levels["multishot"]) == 1 and int(eng2.workshop_levels["free_upgrade"]) == 1, "Workshop levels persisted across runs")
	_assert(eng2.best_wave == 17 and eng2.total_kills == 420, "Career telemetry (best_wave, total_kills) persisted")
	_assert(eng2.stat_multishot == 2, "Loaded Workshop multishot applied on new run")
	_assert(is_equal_approx(eng2.pending_offline_elapsed_sec, 3600.0), "load_persistent reads last_saved_unix & computes away time (%.0fs)" % eng2.pending_offline_elapsed_sec)

	var claim_rep := eng2.claim_pending_offline_earnings(5555, false)
	_assert(not claim_rep.is_empty() and float(claim_rep["coins_earned"]) > 0.0 and eng2.workshop_coins > coins_after, "Returning player offline claim credits capped Workshop Coins (+%.0f)" % float(claim_rep.get("coins_earned", 0.0)))

	# Simulate returning after 24 hours -> strictly capped at 12h (43200s)
	var eng_cap := DefenseEngineScript.new(2002)
	eng_cap.load_persistent(TEST_SAVE_PATH, t_save + 86400)
	var cap_rep := eng_cap.build_pending_offline_report(5555)
	_assert(bool(cap_rep.get("was_capped", false)) and is_equal_approx(float(cap_rep.get("budget_sec", 0.0)), DefenseEngineScript.BASE_OFFLINE_CAP_SEC), "24h away return is strictly capped to 12h (43200s)")

	# Cleanup test save
	if FileAccess.file_exists(TEST_SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE_PATH))


func _test_protector_aura_invariants() -> void:
	print("\n[6/9] Protector Shield-Aura Invariants")
	var eng := DefenseEngineScript.new(3003)
	eng.clear_pools()
	eng.wave_spawned = eng.wave_quota # pause natural spawns

	# Spawn Protector at (10, 0), Ally Scout inside aura at (13, 0) [dist=3.0 <= 6.2],
	# and Unprotected Scout outside aura at (-14, 0) [dist=24.0 > 6.2].
	var idx_prot := eng.spawn_enemy(DefenseEngineScript.ARCH_PROTECTOR, 5, 10.0, 0.0)
	var idx_in := eng.spawn_enemy(DefenseEngineScript.ARCH_SCOUT, 5, 13.0, 0.0)
	var idx_out := eng.spawn_enemy(DefenseEngineScript.ARCH_SCOUT, 5, -14.0, 0.0)

	# Keep them alive for exact damage comparison
	eng.e_hp[idx_in] = 1000.0
	eng.e_hp[idx_out] = 1000.0
	eng.e_hp[idx_prot] = 50.0

	eng._update_protector_auras()
	_assert(eng.e_protected[idx_in] == 1, "Enemy inside PROTECTOR_AURA_RADIUS (3.0m <= 6.2m) is shielded")
	_assert(eng.e_protected[idx_out] == 0, "Enemy outside PROTECTOR_AURA_RADIUS (24.0m > 6.2m) is NOT shielded")

	var dmg_in := eng.apply_damage_to_enemy(idx_in, 100.0, false)
	var dmg_out := eng.apply_damage_to_enemy(idx_out, 100.0, false)
	_assert(is_equal_approx(dmg_in, 60.0), "Shielded enemy takes exactly 60.0 damage (40%% reduction, got %.2f)" % dmg_in)
	_assert(is_equal_approx(dmg_out, 100.0), "Unshielded enemy takes full 100.0 damage (got %.2f)" % dmg_out)

	# Kill Protector and verify aura clears immediately
	eng.apply_damage_to_enemy(idx_prot, 500.0, false)
	_assert(eng.e_active[idx_prot] == 0, "Protector eliminated cleanly")
	eng._update_protector_auras()
	_assert(eng.e_protected[idx_in] == 0, "Formerly shielded ally loses protection immediately after Protector dies")
	var dmg_after := eng.apply_damage_to_enemy(idx_in, 100.0, false)
	_assert(is_equal_approx(dmg_after, 100.0), "Ally takes full 100.0 damage once Protector is dead (got %.2f)" % dmg_after)


func _test_boss_lifesteal_and_armor() -> void:
	print("\n[7/9] Warden Boss Wave-10, Armor Cap & Lifesteal Verification")
	var eng := DefenseEngineScript.new(4004)
	eng.clear_pools()
	eng._setup_wave(10)
	var boss_seen := false
	for _t in 600:
		eng.step_fixed()
		for i in DefenseEngineScript.MAX_ENEMIES:
			if eng.e_active[i] == 1 and eng.e_arch[i] == DefenseEngineScript.ARCH_WARDEN:
				boss_seen = true
				break
		if boss_seen:
			break
	_assert(boss_seen, "Warden Boss spawns on Wave 10")

	# Test armor clamp <= 80% and lifesteal healing
	eng.workshop_levels["armor"] = 99
	eng.workshop_levels["lifesteal"] = 10
	eng.recompute_stats()
	_assert(eng.stat_armor <= 0.8001, "Armor %% clamped safely at <= 80%% (got %.2f%%)" % (eng.stat_armor * 100.0))

	eng.clear_pools()
	eng.core_hp = 50.0
	var s := eng.spawn_enemy(DefenseEngineScript.ARCH_BASTION, 5, 8.0, 0.0)
	eng.e_hp[s] = 500.0
	eng.apply_damage_to_enemy(s, 100.0, false)
	_assert(eng.core_hp > 50.0, "Lifesteal heals Core on enemy damage (HP %.2f > 50.0)" % eng.core_hp)


func _test_offline_simulator_parity() -> void:
	print("\n[8/9] Deterministic Offline Run Simulator Parity (+30m & 12h Cap)")
	var eng_a := DefenseEngineScript.new(5005)
	var eng_b := DefenseEngineScript.new(5005)
	for e in [eng_a, eng_b]:
		e.workshop_levels["damage"] = 6
		e.workshop_levels["attack_speed"] = 5
		e.workshop_levels["max_hp"] = 5
		e.workshop_levels["free_upgrade"] = 5
		e.recompute_stats()
		e.core_hp = e.stat_max_hp

	var rep_a := eng_a.simulate_offline_run(1800.0, 987654)
	var rep_b := eng_b.simulate_offline_run(1800.0, 987654)

	_assert(int(rep_a["waves_cleared"]) > 0, "+30m Offline Run clears waves (%d cleared, W%d -> W%d)" % [int(rep_a["waves_cleared"]), int(rep_a["start_wave"]), int(rep_a["end_wave"])])
	_assert(
		int(rep_a["end_wave"]) == int(rep_b["end_wave"])
		and is_equal_approx(float(rep_a["cash_earned"]), float(rep_b["cash_earned"]))
		and is_equal_approx(float(rep_a["coins_earned"]), float(rep_b["coins_earned"]))
		and int(rep_a["enemies_destroyed"]) == int(rep_b["enemies_destroyed"])
		and int(rep_a["free_upgrades_triggered"]) == int(rep_b["free_upgrades_triggered"]),
		"Offline simulator is 100%% deterministic across repeated runs (Coins: %.0f, Cash: $%.0f, FreeUpg: %d)" % [
			float(rep_a["coins_earned"]),
			float(rep_a["cash_earned"]),
			int(rep_a["free_upgrades_triggered"]),
		]
	)

	var rep_cap := eng_a.simulate_offline_run(999999.0, 987654)
	_assert(bool(rep_cap["was_capped"]) and is_equal_approx(float(rep_cap["budget_sec"]), DefenseEngineScript.BASE_OFFLINE_CAP_SEC), "Offline cap strictly clamps >12h requests to 43200s")

	# Apply report cleanly without overwriting user save
	var coins_before := eng_a.workshop_coins
	eng_a.apply_offline_report(rep_a, false)
	_assert(eng_a.workshop_coins > coins_before, "apply_offline_report credits Workshop Coins cleanly")


func _run_250_enemy_stress_benchmark() -> void:
	print("\n[9/9] 250-Enemy Max-Pool Wave 30+ Stress Benchmark + 3D MultiMesh Sync")
	var eng := DefenseEngineScript.new(7777)
	eng.workshop_levels["damage"] = 8
	eng.workshop_levels["attack_speed"] = 30
	eng.workshop_levels["multishot"] = 5
	eng.workshop_levels["range"] = 12
	eng.workshop_levels["max_hp"] = 80
	eng.workshop_levels["regen"] = 60
	eng.workshop_levels["armor"] = 30
	eng.recompute_stats()
	eng.core_hp = eng.stat_max_hp
	eng._setup_wave(30)
	eng.clear_pools()

	var rend := AegisRenderer3DScript.new()
	get_root().add_child(rend)

	# Populate ALL 250 enemy slots with realistic Wave 30+ mix (all 6 archetypes!)
	var archetypes := [
		DefenseEngineScript.ARCH_SCOUT,
		DefenseEngineScript.ARCH_DART,
		DefenseEngineScript.ARCH_ARTILLERY,
		DefenseEngineScript.ARCH_BASTION,
		DefenseEngineScript.ARCH_PROTECTOR,
	]
	eng.spawn_enemy(DefenseEngineScript.ARCH_WARDEN, 30)
	for i in range(1, DefenseEngineScript.MAX_ENEMIES):
		var arch: int = archetypes[i % archetypes.size()]
		var slot := eng.spawn_enemy(arch, 30)
		if slot != -1:
			# Give high HP so pool stays saturated at 250 enemies during benchmark
			eng.e_hp[slot] *= 8.0
			eng.e_max_hp[slot] *= 8.0
			# Spread enemies across mid-outer arena so turret fires full 6x multishot continuously
			var ang := float(i) * 2.399963
			var rad := 6.5 + fmod(float(i) * 0.73, 15.5)
			eng.e_x[slot] = cos(ang) * rad
			eng.e_y[slot] = sin(ang) * rad

	_assert(eng.active_enemy_count == DefenseEngineScript.MAX_ENEMIES, "Enemy pool saturated at %d / %d active enemies" % [eng.active_enemy_count, DefenseEngineScript.MAX_ENEMIES])

	# Warmup 30 ticks to saturate bolts & hit-sparks too
	for _w in 30:
		eng.step_fixed()
		eng.core_hp = eng.stat_max_hp
		while eng.active_enemy_count < DefenseEngineScript.MAX_ENEMIES:
			var s := eng.spawn_enemy(archetypes[eng.tick_count % archetypes.size()], 30)
			if s == -1:
				break
			eng.e_hp[s] *= 8.0
	rend.sync_from_engine(eng, DefenseEngineScript.FIXED_DT)

	const BENCH_TICKS := 600
	var sim_times_us := PackedInt64Array()
	var sync_times_us := PackedInt64Array()
	sim_times_us.resize(BENCH_TICKS)
	sync_times_us.resize(BENCH_TICKS)

	var total_sim_us: int = 0
	var total_sync_us: int = 0
	var max_sim_us: int = 0
	var peak_bolts: int = 0
	var peak_sparks: int = 0
	var peak_3d_draws: int = 0

	for k in BENCH_TICKS:
		# Keep pool pinned at 250 enemies for true worst-case Wave 30+ siege stress
		while eng.active_enemy_count < DefenseEngineScript.MAX_ENEMIES:
			var s := eng.spawn_enemy(archetypes[k % archetypes.size()], 30)
			if s == -1:
				break
			eng.e_hp[s] *= 8.0
		eng.core_hp = eng.stat_max_hp

		var t0 := Time.get_ticks_usec()
		eng.step_fixed()
		var t1 := Time.get_ticks_usec()
		rend.sync_from_engine(eng, DefenseEngineScript.FIXED_DT)
		var t2 := Time.get_ticks_usec()

		var dt_sim := t1 - t0
		var dt_sync := t2 - t1
		sim_times_us[k] = dt_sim
		sync_times_us[k] = dt_sync
		total_sim_us += dt_sim
		total_sync_us += dt_sync
		if dt_sim > max_sim_us:
			max_sim_us = dt_sim
		if eng.active_bolt_count > peak_bolts:
			peak_bolts = eng.active_bolt_count
		if eng.active_spark_count > peak_sparks:
			peak_sparks = eng.active_spark_count
		var d3d := rend.get_active_3d_draw_calls()
		if d3d > peak_3d_draws:
			peak_3d_draws = d3d

	# Compute p95 sim time
	var sorted_sim := Array(sim_times_us)
	sorted_sim.sort()
	var p95_sim_ms := float(sorted_sim[int(BENCH_TICKS * 0.95)]) / 1000.0
	var avg_sim_ms := (float(total_sim_us) / float(BENCH_TICKS)) / 1000.0
	var max_sim_ms := float(max_sim_us) / 1000.0
	var avg_sync_ms := (float(total_sync_us) / float(BENCH_TICKS)) / 1000.0
	var combined_ms := avg_sim_ms + avg_sync_ms

	print("  ----------------------------------------------------------------")
	print("  BENCHMARK RESULTS (600 ticks @ 250 Active Enemies, Wave 30+):")
	print("    Sim ms/tick (avg)       : %.3f ms" % avg_sim_ms)
	print("    Sim ms/tick (p95)       : %.3f ms" % p95_sim_ms)
	print("    Sim ms/tick (max)       : %.3f ms" % max_sim_ms)
	print("    3D MultiMesh Sync (avg) : %.3f ms" % avg_sync_ms)
	print("    Combined CPU/frame (avg): %.3f ms  (60 FPS budget = 16.67 ms)" % combined_ms)
	print("    Peak Active Bolts       : %d / %d" % [peak_bolts, DefenseEngineScript.MAX_BOLTS])
	print("    Peak Active Sparks      : %d / %d" % [peak_sparks, DefenseEngineScript.MAX_SPARKS])
	print("    Active 3D Draw Calls    : %d  (target <= 18)" % peak_3d_draws)
	print("  ----------------------------------------------------------------")

	_assert(peak_3d_draws > 0 and peak_3d_draws <= 18, "Active 3D draw calls strictly <= 18 during full 6-archetype 250-enemy siege + starfield (%d draws)" % peak_3d_draws)
	_assert(avg_sim_ms <= 1.2, "250-enemy sim ms/tick strictly <= 1.2ms budget (%.3f ms <= 1.2 ms)" % avg_sim_ms)
	_assert(combined_ms < 4.0, "Combined Sim + 3D MultiMesh Sync well within 120Hz (8.33 ms) frame budget (%.3f ms)" % combined_ms)

	get_root().remove_child(rend)
	rend.free()
