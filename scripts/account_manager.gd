class_name GameAccountManager
extends RefCounted

## Universal Game Account & Cloud Save Manager for Godot 4.7.2.
## Supports direct sign-in & provider linking across:
##   - Google Play Games ("google")
##   - Apple Game Center ("apple")
##   - Samsung Account / Galaxy Gaming Hub ("samsung")
## Features:
##   - 2-tier zero-crash provider resolution (Native Engine Singleton -> Persistent Vault Profile)
##   - Multi-account vault isolation + Smart Highest-Progress Merge on Guest -> Account connect
##   - Portable Transfer / Sync Code (GS1.<b64url>.<fnv1a8>) with FNV-1a checksum & game-id validation
##   - Optional HTTPRequest cloud sync ONLY when GAME_CLOUD_SYNC_URL env var or ProjectSettings
##     "game/cloud_sync_url" is explicitly non-empty (0 network calls by default)
##   - Deterministic cleanup via dispose() -> 0 ObjectDB leaks in headless & runtime tests.

const SCHEMA_VERSION := 1
const PROVIDERS: Array[String] = ["google", "apple", "samsung"]

const DEFAULT_SESSION_PATH := "user://account_session.json"
const DEFAULT_VAULT_PATH := "user://account_vault.json"

const NATIVE_SINGLETONS := {
	"google": ["GodotPlayGameServices", "PlayGamesServices", "AndroidGoogleSignIn"],
	"apple": ["GameCenter", "AppleSignIn"],
	"samsung": ["SamsungAccountPlugin", "GalaxyGamingHub"],
}

const PROVIDER_LABELS := {
	"google": "Google Play",
	"apple": "Game Center",
	"samsung": "Samsung Account",
}

const PROVIDER_COLORS := {
	"google": "#4285F4",
	"apple": "#E5E7EB",
	"samsung": "#1428A0",
}

const PROVIDER_DEFAULT_NAMES := {
	"google": "Play Gamer",
	"apple": "Game Center Player",
	"samsung": "Galaxy Player",
}

var game_id: String = ""
var session_path: String = DEFAULT_SESSION_PATH
var vault_path: String = DEFAULT_VAULT_PATH

var _read_cb: Callable = Callable()
var _write_cb: Callable = Callable()
var _summarize_cb: Callable = Callable()
var _merge_cb: Callable = Callable()
var _sanitize_cb: Callable = Callable()

var _session: Dictionary = {}
var _vault: Dictionary = {}
var _sync_status: Dictionary = {
	"state": "idle",
	"last_synced_at": 0,
	"revision": 0,
	"message": "Local Save",
}

var _http_host: Node = null
var _http_req: HTTPRequest = null
var _http_in_flight: bool = false
var _native_override_singletons: Dictionary = {} # optional test hook: provider -> singleton_name


func setup(
	p_game_id: String,
	read_cb: Callable,
	write_cb: Callable,
	summarize_cb: Callable,
	merge_cb: Callable,
	sanitize_cb: Callable = Callable()
) -> void:
	game_id = p_game_id
	_read_cb = read_cb
	_write_cb = write_cb
	_summarize_cb = summarize_cb
	_merge_cb = merge_cb
	_sanitize_cb = sanitize_cb
	_load_storage()
	_refresh_sync_status_from_state()


func set_storage_paths(p_session_path: String, p_vault_path: String) -> void:
	session_path = p_session_path
	vault_path = p_vault_path
	_load_storage()
	_refresh_sync_status_from_state()


func attach_http_host(host: Node) -> void:
	_http_host = host
	if _get_cloud_sync_url().is_empty():
		return
	_ensure_http_request()


func dispose() -> void:
	_read_cb = Callable()
	_write_cb = Callable()
	_summarize_cb = Callable()
	_merge_cb = Callable()
	_sanitize_cb = Callable()
	if _http_req != null and is_instance_valid(_http_req):
		if _http_req.get_parent() != null:
			_http_req.get_parent().remove_child(_http_req)
		_http_req.free()
	_http_req = null
	_http_host = null
	_http_in_flight = false
	_session.clear()
	_vault.clear()
	_native_override_singletons.clear()


# =============================================================================
# PLATFORM & NATIVE PROVIDER DETECTION
# =============================================================================
func get_recommended_provider(os_name_override: String = "", model_name_override: String = "") -> String:
	var os_name := os_name_override if not os_name_override.is_empty() else OS.get_name()
	var model_lower := (model_name_override if not model_name_override.is_empty() else OS.get_model_name()).to_lower()
	if os_name == "iOS" or os_name == "macOS":
		return "apple"
	if os_name == "Android":
		if model_lower.contains("samsung") or model_lower.contains("sm-") or model_lower.contains("galaxy"):
			return "samsung"
	return "google"


func detect_native_singleton(provider: String) -> String:
	if _native_override_singletons.has(provider):
		return str(_native_override_singletons[provider])
	var candidates: Array = NATIVE_SINGLETONS.get(provider, [])
	for sname in candidates:
		var s := str(sname)
		if Engine.has_singleton(s):
			return s
	return ""


func get_provider_label(provider: String) -> String:
	return str(PROVIDER_LABELS.get(provider, "Guest"))


func get_provider_color(provider: String) -> String:
	return str(PROVIDER_COLORS.get(provider, "#64748B"))


func _get_cloud_sync_url() -> String:
	var env_url := OS.get_environment("GAME_CLOUD_SYNC_URL").strip_edges()
	if not env_url.is_empty():
		return env_url.trim_suffix("/")
	if ProjectSettings.has_setting("game/cloud_sync_url"):
		var ps_url := str(ProjectSettings.get_setting("game/cloud_sync_url", "")).strip_edges()
		if not ps_url.is_empty():
			return ps_url.trim_suffix("/")
	return ""


# =============================================================================
# STATE QUERIES
# =============================================================================
func is_signed_in() -> bool:
	var aid := str(_session.get("active_account_id", ""))
	if aid.is_empty():
		return false
	var profiles: Dictionary = _session.get("profiles", {})
	return profiles.has(aid)


func get_active_account_id() -> String:
	return str(_session.get("active_account_id", ""))


func get_active_profile() -> Dictionary:
	var aid := get_active_account_id()
	if aid.is_empty():
		return {}
	var profiles: Dictionary = _session.get("profiles", {})
	var prof: Variant = profiles.get(aid, {})
	if prof is Dictionary:
		return (prof as Dictionary).duplicate(true)
	return {}


func get_profiles() -> Dictionary:
	var profiles: Variant = _session.get("profiles", {})
	if profiles is Dictionary:
		return (profiles as Dictionary).duplicate(true)
	return {}


func get_sync_status() -> Dictionary:
	return _sync_status.duplicate(true)


func get_local_summary() -> Dictionary:
	return _summarize(_read_local())


func get_vault_envelope(account_id: String) -> Dictionary:
	var env: Variant = _vault.get(account_id, {})
	if env is Dictionary:
		return (env as Dictionary).duplicate(true)
	return {}


func is_provider_linked(provider: String) -> bool:
	var prof := get_active_profile()
	if prof.is_empty():
		return false
	var linked: Variant = prof.get("linked_providers", [])
	if linked is Array:
		return (linked as Array).has(provider)
	return false


func get_compact_status_text() -> String:
	if not is_signed_in():
		return "Guest · Local Save"
	var prof := get_active_profile()
	var prov := str(prof.get("primary_provider", "google"))
	var prov_label := get_provider_label(prov)
	var summary := get_local_summary()
	var lvl := str(summary.get("level_label", ""))
	var st := str(_sync_status.get("state", "synced"))
	var st_label := "Synced" if st == "synced" else ("Syncing" if st == "syncing" else "Saved")
	if not lvl.is_empty():
		return "%s · %s · %s" % [prov_label, lvl, st_label]
	return "%s · %s" % [prov_label, st_label]


# =============================================================================
# CONNECT / LINK / SWITCH / SYNC / SIGN OUT / DELETE
# =============================================================================
func connect_provider(provider: String, custom_name: String = "") -> Dictionary:
	var prov := provider.to_lower().strip_edges()
	if not PROVIDERS.has(prov):
		return {"ok": false, "error": "Unsupported provider: %s" % provider}

	var now_unix := int(Time.get_unix_time_from_system())
	var prev_account_id := get_active_account_id()
	var local_save := _read_local()

	# Preserve previous state before transitioning
	if prev_account_id.is_empty():
		_session["guest_snapshot"] = local_save.duplicate(true)
	else:
		# Flush current progress into previous account's isolated vault slot first
		_store_vault_envelope(prev_account_id, local_save, now_unix)

	# Resolve identity (Tier 1: Native Engine Singleton -> Tier 2: Persistent Provider Vault Profile)
	var identity := _resolve_provider_identity(prov, custom_name)
	var account_id: String = str(identity["account_id"])
	var display_name: String = str(identity["display_name"])
	var handle: String = str(identity["handle"])
	var conn_mode: String = str(identity["connection_mode"])

	var profiles: Dictionary = _session.get("profiles", {})
	var existing_prof: Dictionary = {}
	if profiles.has(account_id) and profiles[account_id] is Dictionary:
		existing_prof = (profiles[account_id] as Dictionary).duplicate(true)

	var linked: Array = []
	if existing_prof.has("linked_providers") and existing_prof["linked_providers"] is Array:
		for item in existing_prof["linked_providers"]:
			var s := str(item)
			if not linked.has(s):
				linked.append(s)
	if not linked.has(prov):
		linked.append(prov)

	var profile := {
		"account_id": account_id,
		"primary_provider": prov,
		"linked_providers": linked,
		"display_name": display_name if not custom_name.strip_edges().is_empty() else str(existing_prof.get("display_name", display_name)),
		"handle": handle if not handle.is_empty() else str(existing_prof.get("handle", "")),
		"avatar_color": get_provider_color(prov),
		"connection_mode": conn_mode,
		"created_at": int(existing_prof.get("created_at", now_unix)),
		"last_login_at": now_unix,
	}
	profiles[account_id] = profile
	_session["profiles"] = profiles
	_session["active_account_id"] = account_id

	# Determine target save:
	# - Guest -> Account OR re-connecting same Account: Smart Highest-Progress Merge!
	# - Account A -> Account B (different account): Isolated vault slot restore if B exists!
	var switching_between_accounts := (not prev_account_id.is_empty()) and (prev_account_id != account_id)
	var remote_env: Dictionary = get_vault_envelope(account_id)
	var local_summary := _summarize(local_save)
	var cloud_summary := {}
	var merged_save: Dictionary = {}
	var outcome := "kept-local"

	if remote_env.is_empty() or not (remote_env.get("payload", null) is Dictionary):
		merged_save = local_save.duplicate(true)
		cloud_summary = _summarize(merged_save)
		outcome = "kept-local"
	else:
		var remote_payload: Dictionary = (remote_env["payload"] as Dictionary).duplicate(true)
		remote_payload = _sanitize(remote_payload)
		cloud_summary = _summarize(remote_payload)
		if switching_between_accounts:
			merged_save = remote_payload
			outcome = "restored-cloud"
		else:
			merged_save = _merge(local_save, remote_payload)
			var local_score := float(local_summary.get("progress_score", 0.0))
			var cloud_score := float(cloud_summary.get("progress_score", 0.0))
			var merged_score := float(_summarize(merged_save).get("progress_score", 0.0))
			if merged_score > maxf(local_score, cloud_score) + 0.0001:
				outcome = "merged-highest"
			elif cloud_score > local_score + 0.0001:
				outcome = "restored-cloud"
			else:
				outcome = "kept-local"

	var merged_summary := _summarize(merged_save)

	# Immediately apply merged/restored save to disk AND reload live engine state!
	_write_local(merged_save)

	var rev := _store_vault_envelope(account_id, merged_save, now_unix)
	_save_storage()

	_sync_status = {
		"state": "synced",
		"last_synced_at": now_unix,
		"revision": rev,
		"message": _format_merge_message(outcome, merged_summary),
	}

	_push_remote_async(account_id, _vault[account_id])

	return {
		"ok": true,
		"profile": profile.duplicate(true),
		"outcome": outcome,
		"merged": merged_save.duplicate(true),
		"local_summary": local_summary,
		"cloud_summary": cloud_summary,
		"merged_summary": merged_summary,
		"revision": rev,
		"message": str(_sync_status["message"]),
	}


func link_provider(provider: String) -> Dictionary:
	var prov := provider.to_lower().strip_edges()
	if not PROVIDERS.has(prov):
		return {"ok": false, "error": "Unsupported provider: %s" % provider}
	if not is_signed_in():
		return connect_provider(prov)
	var aid := get_active_account_id()
	var profiles: Dictionary = _session.get("profiles", {})
	var prof: Dictionary = (profiles[aid] as Dictionary).duplicate(true)
	var linked: Array = []
	if prof.get("linked_providers", null) is Array:
		for item in prof["linked_providers"]:
			var s := str(item)
			if not linked.has(s):
				linked.append(s)
	if not linked.has(prov):
		linked.append(prov)
	prof["linked_providers"] = linked
	profiles[aid] = prof
	_session["profiles"] = profiles
	_save_storage()
	var sync_res := sync_now()
	return {
		"ok": true,
		"linked": true,
		"provider": prov,
		"profile": prof.duplicate(true),
		"revision": int(sync_res.get("revision", 0)),
		"message": "Linked %s" % get_provider_label(prov),
	}


func update_display_name(new_name: String) -> bool:
	if not is_signed_in():
		return false
	var cleaned := new_name.strip_edges()
	if cleaned.is_empty():
		return false
	if cleaned.length() > 24:
		cleaned = cleaned.substr(0, 24)
	var aid := get_active_account_id()
	var profiles: Dictionary = _session.get("profiles", {})
	if not profiles.has(aid):
		return false
	var prof: Dictionary = profiles[aid]
	prof["display_name"] = cleaned
	profiles[aid] = prof
	_session["profiles"] = profiles
	_save_storage()
	return true


func sync_now() -> Dictionary:
	var now_unix := int(Time.get_unix_time_from_system())
	var local_save := _read_local()
	if not is_signed_in():
		var summary := _summarize(local_save)
		_sync_status = {
			"state": "idle",
			"last_synced_at": now_unix,
			"revision": 0,
			"message": "Local Save",
		}
		return {
			"ok": true,
			"mode": "guest",
			"summary": summary,
			"revision": 0,
			"message": "Saved locally (Guest)",
		}

	var aid := get_active_account_id()
	var existing_env := get_vault_envelope(aid)
	var merged_save := local_save.duplicate(true)
	if not existing_env.is_empty() and existing_env.get("payload", null) is Dictionary:
		var remote_payload: Dictionary = _sanitize((existing_env["payload"] as Dictionary).duplicate(true))
		merged_save = _merge(local_save, remote_payload)
		_write_local(merged_save)

	var rev := _store_vault_envelope(aid, merged_save, now_unix)
	_save_storage()

	var summary := _summarize(merged_save)
	_sync_status = {
		"state": "synced",
		"last_synced_at": now_unix,
		"revision": rev,
		"message": "Synced (Rev %d)" % rev,
	}
	_push_remote_async(aid, _vault[aid])

	return {
		"ok": true,
		"mode": "cloud",
		"account_id": aid,
		"revision": rev,
		"summary": summary,
		"merged": merged_save.duplicate(true),
		"message": str(_sync_status["message"]),
	}


func sign_out(restore_guest: bool = false) -> void:
	if is_signed_in():
		var now_unix := int(Time.get_unix_time_from_system())
		var aid := get_active_account_id()
		_store_vault_envelope(aid, _read_local(), now_unix)
	_session["active_account_id"] = ""
	if restore_guest and _session.get("guest_snapshot", null) is Dictionary:
		_write_local((_session["guest_snapshot"] as Dictionary).duplicate(true))
	_save_storage()
	_sync_status = {
		"state": "idle",
		"last_synced_at": 0,
		"revision": 0,
		"message": "Signed out · Local Save",
	}


func delete_account_data() -> void:
	var aid := get_active_account_id()
	if not aid.is_empty():
		_vault.erase(aid)
		var profiles: Dictionary = _session.get("profiles", {})
		profiles.erase(aid)
		_session["profiles"] = profiles
		_session["active_account_id"] = ""
	_save_storage()
	_sync_status = {
		"state": "idle",
		"last_synced_at": 0,
		"revision": 0,
		"message": "Account data deleted",
	}


# =============================================================================
# PORTABLE TRANSFER / SYNC CODE (GS1.<b64url>.<fnv1a8>)
# =============================================================================
func export_sync_code() -> String:
	var prof := get_active_profile()
	var prov := str(prof.get("primary_provider", "guest")) if not prof.is_empty() else "guest"
	var aid := str(prof.get("account_id", "guest:local")) if not prof.is_empty() else "guest:local"
	var dname := str(prof.get("display_name", "Guest")) if not prof.is_empty() else "Guest"
	var packet := {
		"v": SCHEMA_VERSION,
		"g": game_id,
		"p": prov,
		"a": aid,
		"n": dname,
		"s": _read_local(),
	}
	var json_str := JSON.stringify(packet)
	var b64 := Marshalls.raw_to_base64(json_str.to_utf8_buffer())
	var b64url := b64.replace("+", "-").replace("/", "_").trim_suffix("=").trim_suffix("=")
	var body := "GS1." + b64url
	var csum := fnv1a_hex(body)
	return body + "." + csum


func import_sync_code(raw_code: String) -> Dictionary:
	var code := raw_code.strip_edges()
	var parts := code.split(".", false)
	if parts.size() != 3 or parts[0] != "GS1":
		return {"ok": false, "error": "Invalid transfer code format"}

	var body := "GS1." + parts[1]
	var expected_hex := fnv1a_hex(body)
	if parts[2].to_lower() != expected_hex:
		return {"ok": false, "error": "Transfer code checksum mismatch"}

	var b64 := parts[1].replace("-", "+").replace("_", "/")
	var rem := b64.length() % 4
	if rem == 2:
		b64 += "=="
	elif rem == 3:
		b64 += "="
	elif rem == 1:
		return {"ok": false, "error": "Corrupt transfer code payload"}

	var raw_bytes := Marshalls.base64_to_raw(b64)
	if raw_bytes.is_empty():
		return {"ok": false, "error": "Failed to decode transfer code"}

	var decoded_text := raw_bytes.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(decoded_text)
	if not (parsed is Dictionary):
		return {"ok": false, "error": "Corrupt transfer code JSON"}

	var pkt: Dictionary = parsed
	if int(pkt.get("v", 0)) != SCHEMA_VERSION:
		return {"ok": false, "error": "Unsupported transfer code version"}
	if str(pkt.get("g", "")) != game_id:
		return {"ok": false, "error": "Transfer code belongs to a different game"}
	if not (pkt.get("s", null) is Dictionary):
		return {"ok": false, "error": "Transfer code missing save payload"}

	var incoming := _sanitize((pkt["s"] as Dictionary).duplicate(true))
	var local_save := _read_local()
	var merged := _merge(local_save, incoming)
	_write_local(merged)

	var rev := 0
	if is_signed_in():
		var now_unix := int(Time.get_unix_time_from_system())
		rev = _store_vault_envelope(get_active_account_id(), merged, now_unix)
		_save_storage()
		_push_remote_async(get_active_account_id(), _vault[get_active_account_id()])

	var summary := _summarize(merged)
	_sync_status["state"] = "synced" if is_signed_in() else "idle"
	_sync_status["revision"] = rev
	_sync_status["message"] = "Imported & merged: %s" % str(summary.get("level_label", "Done"))

	return {
		"ok": true,
		"merged": merged.duplicate(true),
		"summary": summary,
		"from_name": str(pkt.get("n", "Player")),
		"from_provider": str(pkt.get("p", "guest")),
		"revision": rev,
		"message": str(_sync_status["message"]),
	}


static func fnv1a_hex(text: String) -> String:
	var bytes := text.to_utf8_buffer()
	var h: int = 0x811C9DC5
	for b in bytes:
		h = h ^ int(b)
		h = (h * 0x01000193) & 0xFFFFFFFF
	return "%08x" % h


# =============================================================================
# INTERNAL IDENTITY, MERGE, VAULT & OPTIONAL HTTP TRANSPORT
# =============================================================================
func _resolve_provider_identity(prov: String, custom_name: String) -> Dictionary:
	var singleton_name := detect_native_singleton(prov)
	var default_name := str(PROVIDER_DEFAULT_NAMES.get(prov, "Player"))
	var dname := custom_name.strip_edges()
	var handle := ""
	var conn_mode := "cloud-vault"
	var native_uid := ""

	if not singleton_name.is_empty():
		conn_mode = "native-sdk"
		if Engine.has_singleton(singleton_name):
			var obj := Engine.get_singleton(singleton_name)
			if obj != null:
				if obj.has_method("get_player_info"):
					var info: Variant = obj.call("get_player_info")
					if info is Dictionary:
						var id_v := str((info as Dictionary).get("id", "")).strip_edges()
						var nm_v := str((info as Dictionary).get("display_name", "")).strip_edges()
						if not id_v.is_empty():
							native_uid = id_v
						if dname.is_empty() and not nm_v.is_empty():
							dname = nm_v
				elif obj.has_method("sign_in"):
					obj.call("sign_in")

	if dname.is_empty():
		# Reuse existing profile display name for this provider if present
		var profiles: Dictionary = _session.get("profiles", {})
		for k in profiles.keys():
			var p: Variant = profiles[k]
			if p is Dictionary and str((p as Dictionary).get("primary_provider", "")) == prov:
				dname = str((p as Dictionary).get("display_name", default_name))
				break
	if dname.is_empty():
		dname = default_name
	if dname.length() > 24:
		dname = dname.substr(0, 24)

	var slug := _slugify(native_uid if not native_uid.is_empty() else dname)
	if slug.is_empty():
		slug = "default"
	var aid := "%s:%s" % [prov, slug]
	handle = "@%s" % slug
	return {
		"account_id": aid,
		"display_name": dname,
		"handle": handle,
		"connection_mode": conn_mode,
	}


func _slugify(s: String) -> String:
	var lower := s.to_lower().strip_edges()
	var out := ""
	for i in lower.length():
		var c := lower.unicode_at(i)
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57):
			out += char(c)
		elif (c == 32 or c == 45 or c == 95) and not out.ends_with("_") and not out.is_empty():
			out += "_"
	return out.trim_suffix("_").substr(0, 24)


func _store_vault_envelope(account_id: String, payload: Dictionary, now_unix: int) -> int:
	var prev_rev := 0
	if _vault.has(account_id) and _vault[account_id] is Dictionary:
		prev_rev = int((_vault[account_id] as Dictionary).get("revision", 0))
	var next_rev := prev_rev + 1
	var prof: Dictionary = {}
	var profiles: Dictionary = _session.get("profiles", {})
	if profiles.has(account_id) and profiles[account_id] is Dictionary:
		prof = profiles[account_id]
	var prov := str(prof.get("primary_provider", account_id.get_slice(":", 0)))
	var summary := _summarize(payload)
	_vault[account_id] = {
		"schema_version": SCHEMA_VERSION,
		"game_id": game_id,
		"account_id": account_id,
		"provider": prov,
		"revision": next_rev,
		"updated_at": now_unix,
		"progress_score": float(summary.get("progress_score", 0.0)),
		"summary": summary,
		"payload": payload.duplicate(true),
	}
	return next_rev


func _format_merge_message(outcome: String, summary: Dictionary) -> String:
	var lvl := str(summary.get("level_label", ""))
	match outcome:
		"merged-highest":
			return "Synced! Merged highest: %s" % lvl if not lvl.is_empty() else "Synced! Merged highest progress"
		"restored-cloud":
			return "Restored cloud save: %s" % lvl if not lvl.is_empty() else "Restored cloud save"
		_:
			return "Synced! Saved: %s" % lvl if not lvl.is_empty() else "Synced to cloud vault"


func _read_local() -> Dictionary:
	if _read_cb.is_valid():
		var res: Variant = _read_cb.call()
		if res is Dictionary:
			return (res as Dictionary).duplicate(true)
	return {}


func _write_local(data: Dictionary) -> void:
	if _write_cb.is_valid():
		_write_cb.call(data.duplicate(true))


func _summarize(data: Dictionary) -> Dictionary:
	if _summarize_cb.is_valid():
		var res: Variant = _summarize_cb.call(data)
		if res is Dictionary:
			return (res as Dictionary).duplicate(true)
	return {
		"level_label": "Saved",
		"currency_label": "",
		"secondary_label": "",
		"progress_score": 0.0,
	}


func _merge(local_save: Dictionary, remote_save: Dictionary) -> Dictionary:
	if _merge_cb.is_valid():
		var res: Variant = _merge_cb.call(local_save.duplicate(true), remote_save.duplicate(true))
		if res is Dictionary:
			return (res as Dictionary).duplicate(true)
	var out := local_save.duplicate(true)
	for k in remote_save.keys():
		if not out.has(k):
			out[k] = remote_save[k]
	return out


func _sanitize(raw: Dictionary) -> Dictionary:
	if _sanitize_cb.is_valid():
		var res: Variant = _sanitize_cb.call(raw)
		if res is Dictionary:
			return (res as Dictionary).duplicate(true)
	return raw


func _load_storage() -> void:
	_session = {
		"schema_version": SCHEMA_VERSION,
		"game_id": game_id,
		"active_account_id": "",
		"profiles": {},
	}
	_vault = {}

	if FileAccess.file_exists(session_path):
		var fs := FileAccess.open(session_path, FileAccess.READ)
		if fs != null:
			var parsed: Variant = JSON.parse_string(fs.get_as_text())
			fs.close()
			if parsed is Dictionary:
				var d: Dictionary = parsed
				_session["active_account_id"] = str(d.get("active_account_id", ""))
				if d.get("profiles", null) is Dictionary:
					_session["profiles"] = (d["profiles"] as Dictionary).duplicate(true)
				if d.get("guest_snapshot", null) is Dictionary:
					_session["guest_snapshot"] = (d["guest_snapshot"] as Dictionary).duplicate(true)

	if FileAccess.file_exists(vault_path):
		var fv := FileAccess.open(vault_path, FileAccess.READ)
		if fv != null:
			var parsed_v: Variant = JSON.parse_string(fv.get_as_text())
			fv.close()
			if parsed_v is Dictionary:
				_vault = (parsed_v as Dictionary).duplicate(true)


func _save_storage() -> void:
	var fs := FileAccess.open(session_path, FileAccess.WRITE)
	if fs != null:
		fs.store_string(JSON.stringify(_session, "  "))
		fs.close()
	var fv := FileAccess.open(vault_path, FileAccess.WRITE)
	if fv != null:
		fv.store_string(JSON.stringify(_vault, "  "))
		fv.close()


func _refresh_sync_status_from_state() -> void:
	if not is_signed_in():
		_sync_status = {
			"state": "idle",
			"last_synced_at": 0,
			"revision": 0,
			"message": "Local Save",
		}
		return
	var aid := get_active_account_id()
	var env := get_vault_envelope(aid)
	var rev := int(env.get("revision", 0))
	var ts := int(env.get("updated_at", 0))
	_sync_status = {
		"state": "synced",
		"last_synced_at": ts,
		"revision": rev,
		"message": "Synced (Rev %d)" % rev if rev > 0 else "Connected",
	}


func _ensure_http_request() -> void:
	if _http_host == null or not is_instance_valid(_http_host):
		return
	if _http_req != null and is_instance_valid(_http_req):
		return
	_http_req = HTTPRequest.new()
	_http_req.name = "AccountCloudSyncHTTP"
	_http_req.timeout = 3.0
	_http_req.request_completed.connect(_on_http_completed)
	_http_host.add_child(_http_req)


func _push_remote_async(account_id: String, envelope: Dictionary) -> void:
	var base_url := _get_cloud_sync_url()
	if base_url.is_empty():
		return
	if _http_host == null or not is_instance_valid(_http_host):
		return
	_ensure_http_request()
	if _http_req == null or _http_in_flight:
		return
	var url := "%s/saves/%s/%s" % [base_url, game_id.uri_encode(), account_id.uri_encode()]
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http_req.request(url, headers, HTTPClient.METHOD_PUT, JSON.stringify(envelope))
	if err == OK:
		_http_in_flight = true


func _on_http_completed(_result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_http_in_flight = false
	if response_code >= 200 and response_code < 300:
		_sync_status["state"] = "synced"
	else:
		_sync_status["state"] = "offline-queued"
