class_name AppUpdateChecker
extends Node

## Lightweight, zero-offline-error In-App Update Checker & Pure-Vector Update Banner
## for AegisCore 3D (Godot 4.7.2).
## - Pure SemVer comparator (major.minor.patch, optional v-prefix).
## - Optional HTTPRequest check ONLY when GAME_UPDATE_MANIFEST_URL env/setting is set
##   or when the player explicitly taps Check for Updates (3.0s timeout, silent offline fallback).
## - 24h Later snooze persisted in user://update_prefs.json (ignored when forceUpdate is true).
## - OS.shell_open(store_url) on Update Now with Google Play / Galaxy Store / App Store resolution.
## - Clean _exit_tree() and dispose() teardown guaranteeing 0 ObjectDB leaks.

signal status_changed(snapshot: Dictionary)
signal update_available(snapshot: Dictionary)

const APP_VERSION := "1.0.0"
const PACKAGE_ID := "com.aegiscore.godot3d"
const SNOOZE_DURATION_SEC := 86400
const REQUEST_TIMEOUT_SEC := 3.0
const DEFAULT_PREFS_PATH := "user://update_prefs.json"
const DEFAULT_RELEASE_NOTES := "New fixes and performance improvements are ready."

var _app_version: String = APP_VERSION
var _package_id: String = PACKAGE_ID
var _prefs_path: String = DEFAULT_PREFS_PATH
var _manifest_url_override: String = ""
var _http: HTTPRequest = null
var _pending_manual: bool = false
var _shell_open_cb: Callable = Callable()

var _status: String = "idle"
var _latest_version: String = APP_VERSION
var _release_notes: String = ""
var _store_url: String = ""
var _force_update: bool = false
var _checked_at_unix: int = 0
var _source: String = "none"


func _init() -> void:
	var cfg_ver := str(ProjectSettings.get_setting("application/config/version", "")).strip_edges()
	if not cfg_ver.is_empty() and parse_semver(cfg_ver).size() == 3:
		_app_version = cfg_ver
		_latest_version = cfg_ver


func setup(app_version: String = APP_VERSION, package_id: String = PACKAGE_ID, manifest_url: String = "") -> void:
	if not app_version.strip_edges().is_empty():
		_app_version = app_version.strip_edges()
		_latest_version = _app_version
	if not package_id.strip_edges().is_empty():
		_package_id = package_id.strip_edges()
	_manifest_url_override = manifest_url.strip_edges()


func set_prefs_path(path: String) -> void:
	if not path.strip_edges().is_empty():
		_prefs_path = path.strip_edges()


func set_shell_open_callback(cb: Callable) -> void:
	_shell_open_cb = cb


func _exit_tree() -> void:
	_cleanup_http(false)


func dispose() -> void:
	_cleanup_http(true)
	_shell_open_cb = Callable()


func _cleanup_http(free_node: bool) -> void:
	if _http != null and is_instance_valid(_http):
		if _http.request_completed.is_connected(_on_request_completed):
			_http.request_completed.disconnect(_on_request_completed)
		_http.cancel_request()
		if free_node:
			var parent := _http.get_parent()
			if parent != null:
				parent.remove_child(_http)
			if not _http.is_queued_for_deletion():
				_http.free()
	_http = null


static func parse_semver(raw: String) -> PackedInt32Array:
	var cleaned := raw.strip_edges()
	if cleaned.begins_with("v") or cleaned.begins_with("V"):
		cleaned = cleaned.substr(1)
	var dash_idx := cleaned.find("-")
	if dash_idx >= 0:
		cleaned = cleaned.substr(0, dash_idx)
	var plus_idx := cleaned.find("+")
	if plus_idx >= 0:
		cleaned = cleaned.substr(0, plus_idx)
	if cleaned.is_empty():
		return PackedInt32Array()
	var parts := cleaned.split(".")
	if parts.is_empty() or parts.size() > 3:
		return PackedInt32Array()
	var out := PackedInt32Array()
	for p in parts:
		if p.is_empty() or not p.is_valid_int():
			return PackedInt32Array()
		var val := p.to_int()
		if val < 0:
			return PackedInt32Array()
		out.append(val)
	while out.size() < 3:
		out.append(0)
	return out


static func compare_semver(latest: String, current: String) -> int:
	var a := parse_semver(latest)
	var b := parse_semver(current)
	if a.size() != 3 or b.size() != 3:
		return 0
	for i in 3:
		if a[i] > b[i]:
			return 1
		if a[i] < b[i]:
			return -1
	return 0


func get_app_version() -> String:
	return _app_version


func get_manifest_url() -> String:
	if not _manifest_url_override.is_empty():
		return _manifest_url_override
	var env_url := OS.get_environment("GAME_UPDATE_MANIFEST_URL").strip_edges()
	if not env_url.is_empty():
		return env_url
	var cfg_url := str(ProjectSettings.get_setting("application/config/update_manifest_url", "")).strip_edges()
	return cfg_url


func resolve_store_url(manifest: Dictionary = {}, os_name: String = "", model_name: String = "") -> String:
	var plat := os_name if not os_name.is_empty() else OS.get_name()
	var mdl := model_name if not model_name.is_empty() else OS.get_model_name()
	var mdl_up := mdl.to_upper()

	var store_generic := str(manifest.get("storeUrl", "")).strip_edges()
	var store_android := str(manifest.get("androidStoreUrl", "")).strip_edges()
	var store_ios := str(manifest.get("iosStoreUrl", "")).strip_edges()
	var store_galaxy := str(manifest.get("galaxyStoreUrl", "")).strip_edges()

	var play_fallback := "https://play.google.com/store/apps/details?id=" + _package_id
	var galaxy_fallback := "https://galaxystore.samsung.com/detail/" + _package_id

	if plat == "iOS" or plat == "macOS":
		if not store_ios.is_empty():
			return store_ios
		return store_generic
	if plat == "Android":
		var is_samsung := mdl_up.begins_with("SM-") or mdl_up.contains("SAMSUNG") or mdl_up.contains("GALAXY")
		if is_samsung:
			if not store_galaxy.is_empty():
				return store_galaxy
			if not store_android.is_empty():
				return store_android
			if not store_generic.is_empty():
				return store_generic
			return galaxy_fallback
		if not store_android.is_empty():
			return store_android
		if not store_generic.is_empty():
			return store_generic
		return play_fallback

	if not store_generic.is_empty():
		return store_generic
	if not store_android.is_empty():
		return store_android
	return play_fallback


func _read_prefs() -> Dictionary:
	if not FileAccess.file_exists(_prefs_path):
		return {}
	var f := FileAccess.open(_prefs_path, FileAccess.READ)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


func _write_prefs(data: Dictionary) -> void:
	var f := FileAccess.open(_prefs_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data))
	f.close()


func is_version_snoozed(version: String, force_update: bool = false, now_unix: int = -1) -> bool:
	if force_update:
		return false
	var prefs := _read_prefs()
	var snoozed_ver := str(prefs.get("snoozed_version", "")).strip_edges()
	var snoozed_until := int(prefs.get("snoozed_until", 0))
	if snoozed_ver.is_empty() or snoozed_until <= 0:
		return false
	var now_t := now_unix if now_unix >= 0 else int(Time.get_unix_time_from_system())
	return compare_semver(snoozed_ver, version) == 0 and now_t < snoozed_until


func snooze_version(version: String = "", now_unix: int = -1) -> void:
	var target_ver := version.strip_edges() if not version.strip_edges().is_empty() else _latest_version
	if target_ver.is_empty():
		return
	var now_t := now_unix if now_unix >= 0 else int(Time.get_unix_time_from_system())
	_write_prefs({
		"snoozed_version": target_ver,
		"snoozed_until": now_t + SNOOZE_DURATION_SEC,
	})
	if _status == "update_available" and not _force_update:
		_status = "snoozed"
		status_changed.emit(get_snapshot())


func clear_snooze() -> void:
	if FileAccess.file_exists(_prefs_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_prefs_path))


func get_snapshot() -> Dictionary:
	return {
		"status": _status,
		"current_version": _app_version,
		"latest_version": _latest_version,
		"release_notes": _release_notes,
		"store_url": _store_url,
		"force_update": _force_update,
		"checked_at_unix": _checked_at_unix,
		"source": _source,
	}


func get_settings_button_text() -> String:
	match _status:
		"checking":
			return "CHECKING... · v%s" % _app_version
		"update_available", "snoozed":
			return "UPDATE READY · v%s" % _latest_version
		"up_to_date":
			return "UP TO DATE · v%s" % _app_version
		"offline":
			return "OFFLINE · v%s" % _app_version
		_:
			return "CHECK FOR UPDATES · v%s" % _app_version


func has_pending_update() -> bool:
	return _status == "update_available" or _status == "snoozed"


func should_show_banner() -> bool:
	return _status == "update_available"


func apply_manifest_dict(data: Dictionary, manual: bool = false, now_unix: int = -1) -> Dictionary:
	var now_t := now_unix if now_unix >= 0 else int(Time.get_unix_time_from_system())
	_checked_at_unix = now_t
	var latest := str(data.get("version", "")).strip_edges()
	if latest.is_empty() or parse_semver(latest).size() != 3:
		_status = "up_to_date" if manual else "idle"
		_source = "manifest"
		var snap_bad := get_snapshot()
		status_changed.emit(snap_bad)
		return snap_bad

	var forced := bool(data.get("forceUpdate", false))
	var notes := str(data.get("releaseNotes", "")).strip_edges()
	if notes.is_empty():
		notes = DEFAULT_RELEASE_NOTES
	var resolved_url := resolve_store_url(data)

	_latest_version = latest
	_force_update = forced
	_store_url = resolved_url
	_source = "manifest"

	if compare_semver(latest, _app_version) > 0:
		_release_notes = notes
		if manual:
			clear_snooze()
		if not manual and is_version_snoozed(latest, forced, now_t):
			_status = "snoozed"
		else:
			_status = "update_available"
			update_available.emit(get_snapshot())
	else:
		_release_notes = ""
		_force_update = false
		_status = "up_to_date"

	var snap := get_snapshot()
	status_changed.emit(snap)
	return snap


func check_for_updates(manual: bool = false) -> bool:
	var preview_ver := OS.get_environment("GAME_UPDATE_PREVIEW_VERSION").strip_edges()
	if not preview_ver.is_empty() and parse_semver(preview_ver).size() == 3:
		var preview_force := OS.get_environment("GAME_UPDATE_PREVIEW_FORCE").strip_edges() == "1"
		apply_manifest_dict({
			"version": preview_ver,
			"releaseNotes": DEFAULT_RELEASE_NOTES,
			"forceUpdate": preview_force,
		}, manual)
		return true

	var url := get_manifest_url()
	if url.is_empty():
		_checked_at_unix = int(Time.get_unix_time_from_system())
		_status = "up_to_date" if manual else "idle"
		_source = "none"
		status_changed.emit(get_snapshot())
		return false

	if not is_inside_tree():
		_checked_at_unix = int(Time.get_unix_time_from_system())
		_status = "offline" if manual else "idle"
		status_changed.emit(get_snapshot())
		return false

	_pending_manual = manual
	_status = "checking"
	status_changed.emit(get_snapshot())

	if _http == null or not is_instance_valid(_http):
		_http = HTTPRequest.new()
		_http.name = "UpdateHTTPRequest"
		_http.timeout = REQUEST_TIMEOUT_SEC
		_http.use_threads = false
		add_child(_http)
		_http.request_completed.connect(_on_request_completed)
	else:
		_http.cancel_request()
		_http.timeout = REQUEST_TIMEOUT_SEC

	var err := _http.request(url, PackedStringArray(["Accept: application/json"]), HTTPClient.METHOD_GET)
	if err != OK:
		_status = "offline" if manual else "idle"
		_checked_at_unix = int(Time.get_unix_time_from_system())
		status_changed.emit(get_snapshot())
		return false
	return true


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var was_manual := _pending_manual
	_pending_manual = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_status = "offline" if was_manual else "idle"
		_checked_at_unix = int(Time.get_unix_time_from_system())
		status_changed.emit(get_snapshot())
		return
	var text := body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		apply_manifest_dict(parsed as Dictionary, was_manual)
	else:
		_status = "offline" if was_manual else "idle"
		_checked_at_unix = int(Time.get_unix_time_from_system())
		status_changed.emit(get_snapshot())


func open_store_url(url_override: String = "") -> bool:
	var target := url_override.strip_edges() if not url_override.strip_edges().is_empty() else _store_url
	if target.is_empty():
		target = resolve_store_url()
	if target.is_empty():
		return false
	var low := target.to_lower()
	var allowed := (
		low.begins_with("https://")
		or low.begins_with("http://")
		or low.begins_with("market://")
		or low.begins_with("samsungapps://")
		or low.begins_with("itms-apps://")
	)
	if not allowed:
		return false
	if _shell_open_cb.is_valid():
		_shell_open_cb.call(target)
		return true
	return OS.shell_open(target) == OK


# =============================================================================
# PURE-VECTOR UPDATE ICON (Zero emoji / font tofu on any OS)
# =============================================================================
class UpdateVectorIcon extends Control:
	var icon_color: Color = Color(0.98, 0.86, 0.30)
	var ring_color: Color = Color(0.24, 0.90, 1.0)

	func setup(col: Color = Color(0.98, 0.86, 0.30), ring: Color = Color(0.24, 0.90, 1.0), min_sz: Vector2 = Vector2(26, 26)) -> void:
		icon_color = col
		ring_color = ring
		custom_minimum_size = min_sz
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.44
		if r <= 1.0:
			return
		draw_arc(c, r, 0.0, TAU, 24, ring_color, maxf(2.0, r * 0.18), true)
		var stem_w := maxf(2.2, r * 0.22)
		draw_line(c + Vector2(0.0, r * 0.46), c + Vector2(0.0, -r * 0.22), icon_color, stem_w, true)
		var head := PackedVector2Array([
			c + Vector2(0.0, -r * 0.56),
			c + Vector2(r * 0.44, -r * 0.06),
			c + Vector2(-r * 0.44, -r * 0.06),
		])
		draw_colored_polygon(head, icon_color)


# =============================================================================
# PHONE-FIRST PURE-VECTOR UPDATE BANNER (>= 44x44px buttons, 0px overflow)
# =============================================================================
class UpdateBanner extends PanelContainer:
	signal update_now_pressed
	signal later_pressed

	var _icon: UpdateVectorIcon
	var _lbl_title: Label
	var _lbl_sub: Label
	var _btn_later: Button
	var _btn_update: Button

	func _init() -> void:
		name = "AppUpdateBanner"
		visible = false
		mouse_filter = Control.MOUSE_FILTER_STOP
		_build_ui()

	func _make_box(bg: Color, border: Color, radius: int, pad_x: int, pad_y: int, bw: int = 2) -> StyleBoxFlat:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(bw)
		sb.set_corner_radius_all(radius)
		sb.content_margin_left = pad_x
		sb.content_margin_right = pad_x
		sb.content_margin_top = pad_y
		sb.content_margin_bottom = pad_y
		return sb

	func _build_ui() -> void:
		add_theme_stylebox_override("panel", _make_box(Color(0.04, 0.09, 0.19, 0.96), Color(0.98, 0.82, 0.28, 0.90), 14, 10, 8, 2))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		add_child(row)

		_icon = UpdateVectorIcon.new()
		_icon.setup(Color(1.0, 0.88, 0.34), Color(0.26, 0.90, 1.0), Vector2(26, 26))
		_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(_icon)

		var text_col := VBoxContainer.new()
		text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		text_col.add_theme_constant_override("separation", 2)
		row.add_child(text_col)

		_lbl_title = Label.new()
		_lbl_title.text = "UPDATE AVAILABLE"
		_lbl_title.add_theme_font_size_override("font_size", 13)
		_lbl_title.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
		_lbl_title.clip_text = true
		text_col.add_child(_lbl_title)

		_lbl_sub = Label.new()
		_lbl_sub.text = "v1.0.0"
		_lbl_sub.add_theme_font_size_override("font_size", 11)
		_lbl_sub.add_theme_color_override("font_color", Color(0.76, 0.86, 0.96))
		_lbl_sub.clip_text = true
		text_col.add_child(_lbl_sub)

		_btn_later = Button.new()
		_btn_later.name = "UpdateLaterBtn"
		_btn_later.text = "LATER"
		_btn_later.custom_minimum_size = Vector2(64, 44)
		_btn_later.focus_mode = Control.FOCUS_NONE
		_btn_later.add_theme_font_size_override("font_size", 12)
		_btn_later.add_theme_color_override("font_color", Color(0.86, 0.92, 0.98))
		_btn_later.add_theme_stylebox_override("normal", _make_box(Color(0.12, 0.18, 0.30, 0.95), Color(0.42, 0.56, 0.74, 0.70), 10, 10, 6, 1))
		_btn_later.add_theme_stylebox_override("hover", _make_box(Color(0.18, 0.25, 0.38, 0.98), Color(0.62, 0.76, 0.94, 0.85), 10, 10, 6, 1))
		_btn_later.add_theme_stylebox_override("pressed", _make_box(Color(0.08, 0.13, 0.22, 0.98), Color(0.42, 0.56, 0.74, 0.85), 10, 10, 6, 1))
		_btn_later.pressed.connect(func() -> void: later_pressed.emit())
		row.add_child(_btn_later)

		_btn_update = Button.new()
		_btn_update.name = "UpdateNowBtn"
		_btn_update.text = "UPDATE"
		_btn_update.custom_minimum_size = Vector2(82, 44)
		_btn_update.focus_mode = Control.FOCUS_NONE
		_btn_update.add_theme_font_size_override("font_size", 12)
		_btn_update.add_theme_color_override("font_color", Color(0.04, 0.08, 0.14))
		_btn_update.add_theme_stylebox_override("normal", _make_box(Color(0.98, 0.80, 0.22, 0.98), Color(1.0, 0.96, 0.72, 0.95), 10, 12, 6, 1))
		_btn_update.add_theme_stylebox_override("hover", _make_box(Color(1.0, 0.86, 0.34, 1.0), Color(1.0, 0.98, 0.86, 1.0), 10, 12, 6, 1))
		_btn_update.add_theme_stylebox_override("pressed", _make_box(Color(0.84, 0.66, 0.14, 0.98), Color(1.0, 0.92, 0.60, 0.95), 10, 12, 6, 1))
		_btn_update.pressed.connect(func() -> void: update_now_pressed.emit())
		row.add_child(_btn_update)

	func sync_from_checker(checker: AppUpdateChecker) -> void:
		if checker == null or not checker.should_show_banner():
			visible = false
			return
		var snap := checker.get_snapshot()
		var forced := bool(snap.get("force_update", false))
		var latest := str(snap.get("latest_version", ""))
		_lbl_title.text = "UPDATE REQUIRED · v%s" % latest if forced else "UPDATE READY · v%s" % latest
		var notes := str(snap.get("release_notes", "")).strip_edges()
		_lbl_sub.text = notes if not notes.is_empty() else "Tap Update to install latest build"
		_btn_later.visible = not forced
		visible = true
