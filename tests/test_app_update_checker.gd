extends SceneTree

## Headless verification suite for AppUpdateChecker & UpdateBanner in AegisCore 3D.
## Run via:
##   Godot_v4.7.2-stable_win64_console.exe --headless --verbose --path . -s res://tests/test_app_update_checker.gd

const UpdateCheckerScript := preload("res://scripts/app_update_checker.gd")
const TEST_PREFS_PATH := "user://test_aegiscore_update_prefs.json"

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
	if FileAccess.file_exists(TEST_PREFS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PREFS_PATH))


func _run_tests() -> void:
	print("==================================================================")
	print(" AegisCore 3D - AppUpdateChecker & UpdateBanner Test Suite")
	print("==================================================================")
	_cleanup_files()

	_test_semver_comparison()
	_test_offline_default_and_store_urls()
	_test_snooze_and_force_update()
	_test_banner_ui_and_zero_leaks()

	_cleanup_files()
	print("==================================================================")
	if _failures.is_empty():
		print(" ALL UPDATE CHECKER TESTS PASSED (0 errors)")
		print("==================================================================")
		quit(0)
	else:
		print(" FAILED UPDATE CHECKER TESTS: %d" % _failures.size())
		for f in _failures:
			print("  - " + f)
		print("==================================================================")
		quit(1)


func _test_semver_comparison() -> void:
	print("\n[1/4] SemVer Parsing & Comparison")
	_assert(UpdateCheckerScript.compare_semver("1.0.1", "1.0.0") == 1, "Patch bump detected as newer")
	_assert(UpdateCheckerScript.compare_semver("1.2.0", "1.1.9") == 1, "Minor bump beats higher patch")
	_assert(UpdateCheckerScript.compare_semver("2.0.0", "1.9.9") == 1, "Major bump beats higher minor")
	_assert(UpdateCheckerScript.compare_semver("v1.0.0", "1.0.0") == 0, "v-prefix normalized cleanly")
	_assert(UpdateCheckerScript.compare_semver("1.0", "1.0.0") == 0, "Two-part version padded cleanly")
	_assert(UpdateCheckerScript.compare_semver("1.0.0", "1.0.1") == -1, "Older version returns -1")
	_assert(UpdateCheckerScript.compare_semver("invalid", "1.0.0") == 0, "Invalid version handled without error")


func _test_offline_default_and_store_urls() -> void:
	print("\n[2/4] Zero-Network Offline Default & Store URL Resolution")
	var checker := UpdateCheckerScript.new()
	checker.setup("1.0.0", "com.aegiscore.godot3d", "")
	checker.set_prefs_path(TEST_PREFS_PATH)

	var started_auto := checker.check_for_updates(false)
	_assert(not started_auto, "Auto check does not trigger HTTP when manifest URL is unset")
	_assert(str(checker.get_snapshot()["status"]) == "idle", "Auto check stays idle with zero errors")
	_assert(not checker.should_show_banner(), "Banner stays hidden when idle")

	var play_url := checker.resolve_store_url({}, "Android", "Pixel 9")
	_assert(play_url == "https://play.google.com/store/apps/details?id=com.aegiscore.godot3d", "Pixel resolves Google Play store URL")
	var galaxy_url := checker.resolve_store_url({}, "Android", "SM-S928B")
	_assert(galaxy_url == "https://galaxystore.samsung.com/detail/com.aegiscore.godot3d", "Samsung resolves Galaxy Store URL")
	var ios_url := checker.resolve_store_url({"iosStoreUrl": "https://apps.apple.com/app/id999"}, "iOS", "iPhone16,1")
	_assert(ios_url == "https://apps.apple.com/app/id999", "iOS resolves App Store URL")

	var opened_urls: Array[String] = []
	checker.set_shell_open_callback(func(u: String) -> void: opened_urls.append(u))
	_assert(checker.open_store_url(play_url), "open_store_url accepts valid https store URL")
	_assert(opened_urls.size() == 1 and opened_urls[0] == play_url, "Store opener invoked with exact URL")
	_assert(not checker.open_store_url("javascript:alert(1)"), "Unsafe URL scheme rejected")

	checker.dispose()
	checker.free()


func _test_snooze_and_force_update() -> void:
	print("\n[3/4] 24h Snooze Persistence & Force Update Override")
	var checker := UpdateCheckerScript.new()
	checker.setup("1.0.0", "com.aegiscore.godot3d", "")
	checker.set_prefs_path(TEST_PREFS_PATH)
	var now_t := 1700000000

	var snap := checker.apply_manifest_dict({
		"version": "1.2.0",
		"releaseNotes": "Orbital balance and bug fixes.",
		"forceUpdate": false,
	}, false, now_t)
	_assert(str(snap["status"]) == "update_available", "Newer manifest triggers update_available")
	_assert(checker.should_show_banner(), "Banner visible on available update")

	checker.snooze_version("1.2.0", now_t)
	_assert(checker.is_version_snoozed("1.2.0", false, now_t + 3600), "Version stays snoozed within 24h")
	_assert(not checker.is_version_snoozed("1.2.0", true, now_t + 3600), "forceUpdate bypasses 24h snooze")
	_assert(not checker.is_version_snoozed("1.2.0", false, now_t + 86401), "Snooze expires after 24h")

	var snoozed_snap := checker.apply_manifest_dict({
		"version": "1.2.0",
		"forceUpdate": false,
	}, false, now_t + 120)
	_assert(str(snoozed_snap["status"]) == "snoozed", "Auto check respects active 24h snooze")
	_assert(not checker.should_show_banner(), "Banner hidden while snoozed")

	var forced_snap := checker.apply_manifest_dict({
		"version": "1.2.0",
		"forceUpdate": true,
	}, false, now_t + 120)
	_assert(str(forced_snap["status"]) == "update_available", "Force update shows even during snooze window")

	var manual_snap := checker.apply_manifest_dict({
		"version": "1.0.0",
		"forceUpdate": false,
	}, true, now_t + 200)
	_assert(str(manual_snap["status"]) == "up_to_date", "Same version reports up_to_date")
	_assert(checker.get_settings_button_text() == "UP TO DATE · v1.0.0", "Settings button shows crisp version status")

	checker.dispose()
	checker.free()


func _test_banner_ui_and_zero_leaks() -> void:
	print("\n[4/4] Pure-Vector Banner >= 44px Targets & Zero ObjectDB Leaks")
	var host := Control.new()
	root.add_child(host)

	var checker := UpdateCheckerScript.new()
	checker.setup("1.0.0", "com.aegiscore.godot3d", "")
	checker.set_prefs_path(TEST_PREFS_PATH)
	host.add_child(checker)

	var banner := UpdateCheckerScript.UpdateBanner.new()
	host.add_child(banner)
	banner.sync_from_checker(checker)
	_assert(not banner.visible, "Banner hidden by default when no update exists")

	checker.apply_manifest_dict({
		"version": "1.3.0",
		"releaseNotes": "Performance update.",
		"forceUpdate": false,
	}, true)
	banner.sync_from_checker(checker)
	_assert(banner.visible, "Banner becomes visible when newer version is available")

	var btn_update := banner.find_child("UpdateNowBtn", true, false) as Button
	var btn_later := banner.find_child("UpdateLaterBtn", true, false) as Button
	_assert(btn_update != null and btn_update.custom_minimum_size.y >= 44.0, "Update Now button meets >= 44px touch height")
	_assert(btn_later != null and btn_later.custom_minimum_size.y >= 44.0 and btn_later.visible, "Later button meets >= 44px touch height and is visible")

	checker.apply_manifest_dict({
		"version": "1.4.0",
		"forceUpdate": true,
	}, true)
	banner.sync_from_checker(checker)
	_assert(not btn_later.visible, "Later button hidden when forceUpdate is true")

	checker.dispose()
	root.remove_child(host)
	host.free()

	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_assert(orphans == 0, "Zero orphan nodes after full teardown (orphans=%d)" % orphans)
