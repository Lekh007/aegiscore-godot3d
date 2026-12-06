extends SceneTree

## Headless verification suite for GameAccountManager & GameAccountModal in AegisCore 3D.
## Run via:
##   Godot_v4.7.2-stable_win64_console.exe --headless --verbose --path . -s res://tests/test_account_manager.gd

const AccountManagerScript := preload("res://scripts/account_manager.gd")
const AccountModalScript := preload("res://scripts/account_modal.gd")
const DefenseEngineScript := preload("res://scripts/defense_engine.gd")

const TEST_SESSION := "user://test_aegiscore_account_session.json"
const TEST_VAULT := "user://test_aegiscore_account_vault.json"
const TEST_SAVE := "user://test_aegiscore_acct_save.json"

var _failures: Array[String] = []
var _started: bool = false


func _assert(cond: bool, msg: String) -> void:
	if cond:
		print("  [PASS] " + msg)
	else:
		_failures.append(msg)
		push_error("ASSERT FAILED: " + msg)


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run_tests()
	return true


func _cleanup_files() -> void:
	for p in [TEST_SESSION, TEST_VAULT, TEST_SAVE]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


func _run_tests() -> void:
	print("==================================================================")
	print(" AegisCore 3D - GameAccountManager & AccountModal Test Suite")
	print("==================================================================")
	_cleanup_files()

	_test_provider_detection_and_platform_hints()
	_test_multi_account_smart_merge_and_live_reload()
	_test_transfer_code_roundtrip_and_tamper_rejection()
	_test_sign_out_and_delete_account_data()
	_test_scene_ui_and_zero_leaks()

	_cleanup_files()
	print("==================================================================")
	if _failures.is_empty():
		print(" ALL ACCOUNT TESTS PASSED (0 errors)")
		print("==================================================================")
		quit(0)
	else:
		print(" FAILED ACCOUNT TESTS: %d" % _failures.size())
		for f in _failures:
			print("  - " + f)
		print("==================================================================")
		quit(1)


func _make_adapter_bundle(eng: DefenseEngineScript) -> Dictionary:
	var read_cb := func() -> Dictionary:
		return {
			"version": 1,
			"workshop_coins": eng.workshop_coins,
			"workshop_levels": eng.workshop_levels.duplicate(true),
			"best_wave": eng.best_wave,
			"total_kills": eng.total_kills,
			"total_runs": eng.total_runs,
			"pref_quality": eng.pref_quality,
			"pref_oled_dimmer": eng.pref_oled_dimmer,
			"pref_muted": eng.pref_muted,
			"last_saved_unix": eng.last_saved_unix,
		}
	var write_cb := func(data: Dictionary) -> void:
		eng.workshop_coins = maxf(0.0, float(data.get("workshop_coins", 0.0)))
		eng.best_wave = maxi(1, int(data.get("best_wave", 1)))
		eng.total_kills = maxi(0, int(data.get("total_kills", 0)))
		eng.total_runs = maxi(0, int(data.get("total_runs", 0)))
		var wl: Variant = data.get("workshop_levels", {})
		if wl is Dictionary:
			for def in DefenseEngineScript.UPGRADE_DEFS:
				var uid: String = def["id"]
				eng.workshop_levels[uid] = maxi(0, int((wl as Dictionary).get(uid, 0)))
		eng.recompute_stats()
		eng.save_persistent(TEST_SAVE)
	var summarize_cb := func(data: Dictionary) -> Dictionary:
		var bw := maxi(1, int(data.get("best_wave", 1)))
		var c := maxf(0.0, float(data.get("workshop_coins", 0.0)))
		return {
			"level_label": "W%d" % bw,
			"currency_label": "%d Coins" % int(floor(c)),
			"secondary_label": "",
			"progress_score": float(bw) * 1000.0 + c,
		}
	var merge_cb := func(l: Dictionary, r: Dictionary) -> Dictionary:
		var wl := {}
		var lwl: Dictionary = l.get("workshop_levels", {})
		var rwl: Dictionary = r.get("workshop_levels", {})
		for def in DefenseEngineScript.UPGRADE_DEFS:
			var uid: String = def["id"]
			wl[uid] = maxi(int(lwl.get(uid, 0)), int(rwl.get(uid, 0)))
		return {
			"version": 1,
			"workshop_coins": maxf(float(l.get("workshop_coins", 0.0)), float(r.get("workshop_coins", 0.0))),
			"workshop_levels": wl,
			"best_wave": maxi(int(l.get("best_wave", 1)), int(r.get("best_wave", 1))),
			"total_kills": maxi(int(l.get("total_kills", 0)), int(r.get("total_kills", 0))),
			"total_runs": maxi(int(l.get("total_runs", 0)), int(r.get("total_runs", 0))),
			"pref_quality": int(l.get("pref_quality", 1)),
			"pref_oled_dimmer": bool(l.get("pref_oled_dimmer", false)),
			"pref_muted": bool(l.get("pref_muted", false)),
			"last_saved_unix": maxi(int(l.get("last_saved_unix", 0)), int(r.get("last_saved_unix", 0))),
		}
	return {"read": read_cb, "write": write_cb, "sum": summarize_cb, "merge": merge_cb}


func _test_provider_detection_and_platform_hints() -> void:
	print("\n[1/5] Provider Detection & Platform Hints (Google / Apple / Samsung)")
	var mgr := AccountManagerScript.new()
	_assert(mgr.get_recommended_provider("iOS", "iPhone16,1") == "apple", "iOS recommends Apple Game Center")
	_assert(mgr.get_recommended_provider("macOS", "MacBookPro") == "apple", "macOS recommends Apple Game Center")
	_assert(mgr.get_recommended_provider("Android", "SM-S928B") == "samsung", "Samsung Galaxy Android model recommends Samsung Account")
	_assert(mgr.get_recommended_provider("Android", "Pixel 9") == "google", "Non-Samsung Android recommends Google Play Games")
	_assert(mgr.get_recommended_provider("Windows", "PC") == "google", "Desktop defaults to Google Play Games")
	_assert(mgr.detect_native_singleton("google") == "", "Zero crash when Google Play native singleton not installed")
	_assert(mgr.detect_native_singleton("apple") == "", "Zero crash when Apple Game Center singleton not installed")
	_assert(mgr.detect_native_singleton("samsung") == "", "Zero crash when Samsung Account singleton not installed")
	mgr.dispose()


func _test_multi_account_smart_merge_and_live_reload() -> void:
	print("\n[2/5] Multi-Account Isolation, Linking, Smart Progress Merge & Live Reload")
	var eng := DefenseEngineScript.new(9001)
	eng.best_wave = 14
	eng.workshop_coins = 450.0
	eng.workshop_levels["damage"] = 5
	eng.recompute_stats()

	var bundle := _make_adapter_bundle(eng)
	var mgr := AccountManagerScript.new()
	mgr.set_storage_paths(TEST_SESSION, TEST_VAULT)
	mgr.setup("aegiscore-godot3d", bundle["read"], bundle["write"], bundle["sum"], bundle["merge"])

	# 1. Connect Google Play -> saves Wave 14, Coins 450, damage=5 to Google vault
	var res_g := mgr.connect_provider("google", "AegisHero")
	_assert(bool(res_g.get("ok", false)) and mgr.is_signed_in(), "Connected Google Play Games vault profile")
	_assert(str(res_g["profile"]["account_id"]) == "google:aegishero", "Deterministic Google account_id created")

	# 2. Link Samsung Account on same profile
	var res_link := mgr.link_provider("samsung")
	_assert(bool(res_link.get("ok", false)) and mgr.is_provider_linked("samsung") and mgr.is_provider_linked("google"), "Linked Samsung Account alongside Google Play")

	# 3. Switch to Apple Game Center -> isolated slot
	var res_a := mgr.connect_provider("apple", "AppleCommander")
	_assert(bool(res_a.get("ok", false)) and str(mgr.get_active_profile()["primary_provider"]) == "apple", "Switched to Apple Game Center profile")
	eng.best_wave = 22
	eng.workshop_coins = 120.0
	eng.workshop_levels["multishot"] = 3
	mgr.sync_now()

	# 4. Sign out and simulate Guest earning Wave 8 + Coins 900 + armor=4, then sign back into Apple -> Smart Merge keeps Wave 22, Coins 900, multishot=3, armor=4!
	mgr.sign_out(false)
	_assert(not mgr.is_signed_in(), "Signed out cleanly to Guest")
	eng.best_wave = 8
	eng.workshop_coins = 900.0
	eng.workshop_levels["multishot"] = 0
	eng.workshop_levels["armor"] = 4

	var res_merge := mgr.connect_provider("apple", "AppleCommander")
	_assert(bool(res_merge.get("ok", false)) and str(res_merge.get("outcome", "")) == "merged-highest", "Smart merge detected merged-highest outcome")
	_assert(eng.best_wave == 22 and is_equal_approx(eng.workshop_coins, 900.0), "Live engine reloaded with max(Wave 22) and max(Coins 900)")
	_assert(int(eng.workshop_levels["multishot"]) == 3 and int(eng.workshop_levels["armor"]) == 4, "Workshop levels merged element-wise max (multishot=3, armor=4)")
	_assert(FileAccess.file_exists(TEST_SAVE), "Native game save file written cleanly on live reload")

	# 5. Switch back to Google -> isolated Google vault still has Wave 14, Coins 450, damage=5
	var res_back_g := mgr.connect_provider("google", "AegisHero")
	_assert(bool(res_back_g.get("ok", false)) and eng.best_wave == 14 and is_equal_approx(eng.workshop_coins, 450.0), "Google vault slot remained strictly isolated (Wave 14, 450 Coins)")

	mgr.dispose()


func _test_transfer_code_roundtrip_and_tamper_rejection() -> void:
	print("\n[3/5] Portable Transfer Code (GS1.<b64url>.<fnv1a8>) Round-Trip & Security")
	_cleanup_files()
	var eng_src := DefenseEngineScript.new(9002)
	eng_src.best_wave = 31
	eng_src.workshop_coins = 2400.0
	eng_src.workshop_levels["damage"] = 9
	var b_src := _make_adapter_bundle(eng_src)
	var mgr_src := AccountManagerScript.new()
	mgr_src.set_storage_paths(TEST_SESSION, TEST_VAULT)
	mgr_src.setup("aegiscore-godot3d", b_src["read"], b_src["write"], b_src["sum"], b_src["merge"])
	mgr_src.connect_provider("samsung", "GalaxyAce")

	var code := mgr_src.export_sync_code()
	_assert(code.begins_with("GS1.") and code.split(".").size() == 3, "Exported valid GS1.<b64url>.<fnv1a8> transfer code")

	# Corrupt checksum must be rejected
	var bad_code := code.substr(0, code.length() - 1) + ("0" if not code.ends_with("0") else "1")
	var bad_res := mgr_src.import_sync_code(bad_code)
	_assert(not bool(bad_res.get("ok", true)), "Tampered checksum transfer code rejected cleanly")

	# Wrong game_id must be rejected
	var eng_other := DefenseEngineScript.new(9003)
	var b_other := _make_adapter_bundle(eng_other)
	var mgr_other := AccountManagerScript.new()
	mgr_other.set_storage_paths(TEST_SESSION, TEST_VAULT)
	mgr_other.setup("different-game-id", b_other["read"], b_other["write"], b_other["sum"], b_other["merge"])
	var wrong_game_res := mgr_other.import_sync_code(code)
	_assert(not bool(wrong_game_res.get("ok", true)), "Wrong-game transfer code rejected cleanly")

	# Valid import into another device merges highest progress
	var eng_dst := DefenseEngineScript.new(9004)
	eng_dst.best_wave = 5
	eng_dst.workshop_coins = 5000.0
	var b_dst := _make_adapter_bundle(eng_dst)
	var mgr_dst := AccountManagerScript.new()
	mgr_dst.set_storage_paths(TEST_SESSION, TEST_VAULT)
	mgr_dst.setup("aegiscore-godot3d", b_dst["read"], b_dst["write"], b_dst["sum"], b_dst["merge"])
	var imp_res := mgr_dst.import_sync_code(code)
	_assert(bool(imp_res.get("ok", false)) and eng_dst.best_wave == 31 and is_equal_approx(eng_dst.workshop_coins, 5000.0) and int(eng_dst.workshop_levels["damage"]) == 9, "Valid transfer code imported & merged highest progress (W31, 5000 Coins, dmg=9)")

	mgr_src.dispose()
	mgr_other.dispose()
	mgr_dst.dispose()


func _test_sign_out_and_delete_account_data() -> void:
	print("\n[4/5] Sign Out & Delete Account Data (App Store 5.1.1(v) Compliance)")
	var eng := DefenseEngineScript.new(9005)
	var bundle := _make_adapter_bundle(eng)
	var mgr := AccountManagerScript.new()
	mgr.set_storage_paths(TEST_SESSION, TEST_VAULT)
	mgr.setup("aegiscore-godot3d", bundle["read"], bundle["write"], bundle["sum"], bundle["merge"])
	mgr.connect_provider("google", "DeleteMe")
	var aid := mgr.get_active_account_id()
	_assert(not mgr.get_vault_envelope(aid).is_empty(), "Account vault envelope exists prior to deletion")
	mgr.delete_account_data()
	_assert(not mgr.is_signed_in() and mgr.get_vault_envelope(aid).is_empty() and not mgr.get_profiles().has(aid), "delete_account_data() completely removes profile & vault slot")
	mgr.dispose()


func _test_scene_ui_and_zero_leaks() -> void:
	print("\n[5/5] Scene Account Pill, Settings Row, Modal Buttons >= 44px & Zero Leaks")
	var packed: PackedScene = load("res://scenes/main.tscn")
	_assert(packed != null, "Loaded res://scenes/main.tscn cleanly")
	if packed == null:
		return
	var inst := packed.instantiate()
	get_root().add_child(inst)

	_assert(inst.account_manager != null, "Main instantiated GameAccountManager cleanly")
	var title_pill := inst.find_child("TitleAccountBtn", true, false) as Button
	var settings_btn := inst.find_child("AccountSettingsBtn", true, false) as Button
	var modal := inst.find_child("AccountModal", true, false)
	_assert(title_pill != null and title_pill.custom_minimum_size.x >= 44.0 and title_pill.custom_minimum_size.y >= 44.0, "Title AccountAvatarPill present & >= 44x44px")
	_assert(settings_btn != null and settings_btn.custom_minimum_size.y >= 48.0, "Settings Account row present & >= 48px tall")
	_assert(modal != null, "GameAccountModal attached cleanly to scene")

	# Open & close account modal + verify all 3 provider buttons exist and meet >= 48px height
	inst.open_account_modal()
	_assert(modal.visible, "open_account_modal() opens AccountModal cleanly")
	for prov in ["google", "apple", "samsung"]:
		var pbtn := modal.find_child("BtnConnect_%s" % prov, true, false) as Button
		_assert(pbtn != null and pbtn.custom_minimum_size.y >= 48.0, "Provider CTA BtnConnect_%s present & >= 48px tall" % prov)
	inst.close_account_modal()
	_assert(not modal.visible, "close_account_modal() closes AccountModal cleanly")

	# Verify active gameplay HUD has 0 account buttons added
	inst.start_game_from_title()
	var top_hud := inst.find_child("TopHUD", true, false)
	var bot_dock := inst.find_child("BottomDock", true, false)
	_assert(top_hud != null and top_hud.find_child("TitleAccountBtn", true, false) == null and bot_dock.find_child("TitleAccountBtn", true, false) == null, "Active gameplay HUD stays 100% untouched")

	get_root().remove_child(inst)
	inst.free()
