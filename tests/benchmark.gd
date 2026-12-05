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


func _test_scene_instantiation() -> void:
	print("\n[1/7] Scene & Script Parse Verification")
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

	# Verify quality presets and OLED dimmer mode toggle cleanly
	rend.set_quality(AegisRenderer3DScript.QUALITY_LOW)
	_assert(rend.quality_preset == AegisRenderer3DScript.QUALITY_LOW, "Quality preset Low applied")
	rend.set_quality(AegisRenderer3DScript.QUALITY_HIGH)
	_assert(rend.quality_preset == AegisRenderer3DScript.QUALITY_HIGH, "Quality preset High applied")
	rend.set_oled_dimmer(true)
	_assert(Engine.max_fps == 15 and rend.oled_dimmer, "OLED Dimmer sets Engine.max_fps = 15")
	rend.set_oled_dimmer(false)
	_assert(Engine.max_fps == 60 and not rend.oled_dimmer, "OLED Dimmer restores Engine.max_fps = 60")

	inst.queue_free()


func _test_speed_stepping() -> void:
	print("\n[2/7] Fixed 60Hz Step & 1x / 2x / 3.5x Speed Scaling")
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


func _test_dual_economy_and_persistence() -> void:
	print("\n[3/7] Dual Economy (Cash & Workshop Coins) + Save Persistence")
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
	var saved_ok := eng.save_persistent(TEST_SAVE_PATH)
	_assert(saved_ok, "Saved persistent state to JSON")

	var eng2 := DefenseEngineScript.new(2002)
	var loaded_ok := eng2.load_persistent(TEST_SAVE_PATH)
	_assert(loaded_ok, "Loaded persistent state into fresh DefenseEngine")
	_assert(is_equal_approx(eng2.workshop_coins, coins_after), "Workshop Coins persisted accurately (%.1f)" % eng2.workshop_coins)
	_assert(int(eng2.workshop_levels["damage"]) == 1 and int(eng2.workshop_levels["multishot"]) == 1 and int(eng2.workshop_levels["free_upgrade"]) == 1, "Workshop levels persisted across runs")
	_assert(eng2.best_wave == 17 and eng2.total_kills == 420, "Career telemetry (best_wave, total_kills) persisted")
	_assert(eng2.stat_multishot == 2, "Loaded Workshop multishot applied on new run")

	# Cleanup test save
	if FileAccess.file_exists(TEST_SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE_PATH))


func _test_protector_aura_invariants() -> void:
	print("\n[4/7] Protector Shield-Aura Invariants")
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
	print("\n[5/7] Warden Boss Wave-10, Armor Cap & Lifesteal Verification")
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
	print("\n[6/7] Deterministic Offline Run Simulator Parity (+30m & 12h Cap)")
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
	print("\n[7/7] 250-Enemy Max-Pool Wave 30+ Stress Benchmark + 3D MultiMesh Sync")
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
	print("    Active 3D Draw Calls    : %d  (target < 15)" % peak_3d_draws)
	print("  ----------------------------------------------------------------")

	_assert(peak_3d_draws > 0 and peak_3d_draws < 15, "Active 3D draw calls strictly 1..14 during full 6-archetype 250-enemy siege (%d draws)" % peak_3d_draws)
	_assert(avg_sim_ms < 8.0, "250-enemy sim ms/tick well within mobile 60 FPS budget (%.3f ms < 8.0 ms)" % avg_sim_ms)
	_assert(combined_ms < 16.67, "Combined Sim + 3D MultiMesh Sync under 16.67 ms 60 FPS frame budget (%.3f ms)" % combined_ms)

	rend.queue_free()
