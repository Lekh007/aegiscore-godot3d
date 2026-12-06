class_name GameAccountModal
extends PanelContainer

## Phone-First Pure-Vector Game Account & Cloud Save Modal + Circular Avatar Pill.
## Zero Unicode/emoji tofu — Google 4-color G, Apple silhouette, Samsung Galaxy emblem,
## user silhouette, cloud, sync, transfer, and close icons are all drawn via pure _draw().
## All buttons strictly meet >= 44x44px (CTAs >= 48px tall) with 0px horizontal overflow.

signal closed
signal account_changed

const AccountManagerScript := preload("res://scripts/account_manager.gd")

var _manager: RefCounted = null
var _transfer_expanded: bool = false
var _delete_armed: bool = false
var _toast_message: String = ""

# UI Nodes
var _profile_icon: AccountVectorIcon
var _lbl_profile_name: Label
var _lbl_profile_sub: Label
var _lbl_progress_chip: Label
var _lbl_sync_status: Label
var _toast_panel: PanelContainer
var _lbl_toast: Label

var _name_row: HBoxContainer
var _name_edit: LineEdit
var _btn_save_name: Button

var _provider_buttons: Dictionary = {} # provider -> { btn, lbl_title, badge_panel, lbl_badge }
var _btn_sync_now: Button
var _btn_toggle_transfer: Button
var _transfer_box: VBoxContainer
var _export_edit: LineEdit
var _import_edit: LineEdit

var _footer_row: HBoxContainer
var _btn_sign_out: Button
var _btn_delete: Button


# =============================================================================
# PURE-VECTOR ACCOUNT ICON (Zero emoji / font tofu on Windows, Android, iOS)
# =============================================================================
class AccountVectorIcon extends Control:
	var icon_id: String = "user"
	var icon_color: Color = Color(0.92, 0.96, 1.0)
	var accent_color: Color = Color(0.24, 0.94, 1.0)

	func setup(id: String, col: Color = Color(0.92, 0.96, 1.0), acc: Color = Color(0.24, 0.94, 1.0), min_sz: Vector2 = Vector2(22, 22)) -> void:
		icon_id = id
		icon_color = col
		accent_color = acc
		custom_minimum_size = min_sz
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.44
		if r <= 1.0:
			return
		match icon_id:
			"google":
				# Official 4-color Google G arcs + right crossbar
				var w := maxf(2.4, r * 0.34)
				var rr := r * 0.78
				draw_arc(c, rr, deg_to_rad(-42.0), deg_to_rad(42.0), 16, Color(0.259, 0.522, 0.957), w, true) # Blue
				draw_arc(c, rr, deg_to_rad(42.0), deg_to_rad(148.0), 16, Color(0.204, 0.659, 0.325), w, true) # Green
				draw_arc(c, rr, deg_to_rad(148.0), deg_to_rad(218.0), 14, Color(0.984, 0.737, 0.020), w, true) # Yellow
				draw_arc(c, rr, deg_to_rad(218.0), deg_to_rad(318.0), 16, Color(0.918, 0.263, 0.208), w, true) # Red
				draw_line(c + Vector2(0.0, 0.0), c + Vector2(rr + w * 0.34, 0.0), Color(0.259, 0.522, 0.957), w, true)
			"apple":
				# Crisp Apple silhouette (dual lobes + bottom contour + angled leaf)
				var col := icon_color
				var body := PackedVector2Array([
					c + Vector2(0.0, -r * 0.44),
					c + Vector2(r * 0.40, -r * 0.58),
					c + Vector2(r * 0.74, -r * 0.28),
					c + Vector2(r * 0.56, r * 0.04),
					c + Vector2(r * 0.72, r * 0.36),
					c + Vector2(r * 0.42, r * 0.84),
					c + Vector2(r * 0.14, r * 0.76),
					c + Vector2(0.0, r * 0.82),
					c + Vector2(-r * 0.14, r * 0.76),
					c + Vector2(-r * 0.44, r * 0.84),
					c + Vector2(-r * 0.78, r * 0.32),
					c + Vector2(-r * 0.80, -r * 0.22),
					c + Vector2(-r * 0.44, -r * 0.58),
				])
				draw_colored_polygon(body, col)
				# Tilted leaf
				var leaf := PackedVector2Array([
					c + Vector2(r * 0.02, -r * 0.62),
					c + Vector2(r * 0.20, -r * 0.96),
					c + Vector2(r * 0.44, -r * 0.92),
					c + Vector2(r * 0.24, -r * 0.58),
				])
				draw_colored_polygon(leaf, col)
			"samsung":
				# Crisp Samsung Galaxy tilted orbit oval + 4-point star
				var col := icon_color
				var pts := PackedVector2Array()
				var tilt := deg_to_rad(-18.0)
				var ct := cos(tilt)
				var st := sin(tilt)
				for i in 25:
					var a := float(i) * TAU / 24.0
					var lx := cos(a) * r * 0.96
					var ly := sin(a) * r * 0.56
					pts.append(c + Vector2(lx * ct - ly * st, lx * st + ly * ct))
				draw_polyline(pts, col, maxf(2.0, r * 0.18), true)
				var star := PackedVector2Array([
					c + Vector2(0.0, -r * 0.56),
					c + Vector2(r * 0.16, -r * 0.16),
					c + Vector2(r * 0.56, 0.0),
					c + Vector2(r * 0.16, r * 0.16),
					c + Vector2(0.0, r * 0.56),
					c + Vector2(-r * 0.16, r * 0.16),
					c + Vector2(-r * 0.56, 0.0),
					c + Vector2(-r * 0.16, -r * 0.16),
				])
				draw_colored_polygon(star, accent_color)
			"user":
				# Head + shoulders silhouette
				draw_circle(c + Vector2(0.0, -r * 0.34), r * 0.34, icon_color)
				var sh := PackedVector2Array()
				for i in 13:
					var a := PI + float(i) * PI / 12.0
					sh.append(c + Vector2(cos(a) * r * 0.74, r * 0.74 + sin(a) * r * 0.48))
				sh.append(c + Vector2(r * 0.74, r * 0.78))
				sh.append(c + Vector2(-r * 0.74, r * 0.78))
				draw_colored_polygon(sh, icon_color)
			"cloud":
				var col := icon_color
				draw_circle(c + Vector2(-r * 0.34, r * 0.12), r * 0.38, col)
				draw_circle(c + Vector2(r * 0.36, r * 0.16), r * 0.34, col)
				draw_circle(c + Vector2(0.0, -r * 0.16), r * 0.44, col)
				draw_rect(Rect2(c + Vector2(-r * 0.36, r * 0.10), Vector2(r * 0.74, r * 0.40)), col, true)
			"sync":
				var w := maxf(2.0, r * 0.22)
				draw_arc(c, r * 0.68, deg_to_rad(-150.0), deg_to_rad(15.0), 16, icon_color, w, true)
				draw_arc(c, r * 0.68, deg_to_rad(30.0), deg_to_rad(195.0), 16, accent_color, w, true)
				var a1 := c + Vector2(r * 0.68, -r * 0.08)
				draw_colored_polygon(PackedVector2Array([a1, a1 + Vector2(-r * 0.34, -r * 0.24), a1 + Vector2(-r * 0.04, r * 0.28)]), icon_color)
				var a2 := c + Vector2(-r * 0.68, r * 0.08)
				draw_colored_polygon(PackedVector2Array([a2, a2 + Vector2(r * 0.34, r * 0.24), a2 + Vector2(r * 0.04, -r * 0.28)]), accent_color)
			"transfer":
				var w := maxf(2.0, r * 0.20)
				draw_line(c + Vector2(-r * 0.70, -r * 0.28), c + Vector2(r * 0.56, -r * 0.28), icon_color, w, true)
				draw_colored_polygon(PackedVector2Array([
					c + Vector2(r * 0.80, -r * 0.28),
					c + Vector2(r * 0.36, -r * 0.56),
					c + Vector2(r * 0.36, 0.0),
				]), icon_color)
				draw_line(c + Vector2(r * 0.70, r * 0.28), c + Vector2(-r * 0.56, r * 0.28), accent_color, w, true)
				draw_colored_polygon(PackedVector2Array([
					c + Vector2(-r * 0.80, r * 0.28),
					c + Vector2(-r * 0.36, 0.0),
					c + Vector2(-r * 0.36, r * 0.56),
				]), accent_color)
			"close":
				var w := maxf(2.4, r * 0.24)
				draw_line(c + Vector2(-r * 0.56, -r * 0.56), c + Vector2(r * 0.56, r * 0.56), icon_color, w, true)
				draw_line(c + Vector2(r * 0.56, -r * 0.56), c + Vector2(-r * 0.56, r * 0.56), icon_color, w, true)
			_:
				draw_circle(c, r * 0.6, icon_color)


# =============================================================================
# 44x44px CIRCULAR ACCOUNT AVATAR PILL (For Title / Home Screens — 0 words!)
# =============================================================================
class AccountAvatarPill extends Button:
	var _icon: AccountVectorIcon
	var _dot: Control
	var _connected: bool = false
	var _pill_size: Vector2 = Vector2(44, 44)

	func setup_pill(btn_name: String = "TitleAccountBtn", sz: Vector2 = Vector2(44, 44)) -> void:
		name = btn_name
		text = ""
		_pill_size = Vector2(maxf(44.0, sz.x), maxf(44.0, sz.y))
		custom_minimum_size = _pill_size
		focus_mode = Control.FOCUS_NONE
		add_theme_stylebox_override("focus", StyleBoxEmpty.new())

		if _icon == null:
			var cc := CenterContainer.new()
			cc.set_anchors_preset(Control.PRESET_FULL_RECT)
			cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(cc)
			_icon = AccountVectorIcon.new()
			_icon.setup("user", Color(0.88, 0.96, 1.0), Color(0.24, 0.94, 1.0), Vector2(22, 22))
			cc.add_child(_icon)

		if _dot == null:
			_dot = _StatusDot.new()
			_dot.name = "ConnectedDot"
			_dot.size = Vector2(12, 12)
			_dot.position = Vector2(_pill_size.x - 13.0, 2.0)
			_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_dot.visible = false
			add_child(_dot)

		_apply_pill_style(Color(0.05, 0.12, 0.24, 0.86), Color(0.32, 0.82, 0.98, 0.72))

	func refresh_from_manager(mgr: RefCounted) -> void:
		if mgr == null:
			return
		var signed: bool = bool(mgr.call("is_signed_in"))
		_connected = signed
		if _dot != null:
			_dot.visible = signed
		if not signed:
			if _icon != null:
				_icon.setup("user", Color(0.88, 0.96, 1.0), Color(0.24, 0.94, 1.0), Vector2(22, 22))
			_apply_pill_style(Color(0.05, 0.12, 0.24, 0.86), Color(0.32, 0.82, 0.98, 0.72))
			return

		var prof: Dictionary = mgr.call("get_active_profile")
		var prov := str(prof.get("primary_provider", "google"))
		match prov:
			"google":
				_icon.setup("google", Color.WHITE, Color.WHITE, Vector2(22, 22))
				_apply_pill_style(Color(0.96, 0.98, 1.0, 0.96), Color(0.24, 0.88, 0.56, 0.95))
			"apple":
				_icon.setup("apple", Color(0.98, 0.99, 1.0), Color.WHITE, Vector2(22, 22))
				_apply_pill_style(Color(0.08, 0.10, 0.14, 0.96), Color(0.24, 0.88, 0.56, 0.95))
			"samsung":
				_icon.setup("samsung", Color.WHITE, Color(0.56, 0.84, 1.0), Vector2(24, 24))
				_apply_pill_style(Color(0.08, 0.16, 0.63, 0.96), Color(0.24, 0.88, 0.56, 0.95))
			_:
				_icon.setup("user", Color(0.92, 0.98, 1.0), Color(0.24, 0.94, 1.0), Vector2(22, 22))
				_apply_pill_style(Color(0.08, 0.18, 0.34, 0.92), Color(0.24, 0.88, 0.56, 0.95))

	func _apply_pill_style(bg: Color, border: Color) -> void:
		var rad := int(_pill_size.x * 0.5)
		add_theme_stylebox_override("normal", _make_pill_sb(bg, border, rad))
		add_theme_stylebox_override("hover", _make_pill_sb(bg.lightened(0.10), border.lightened(0.18), rad))
		add_theme_stylebox_override("pressed", _make_pill_sb(bg.darkened(0.12), border.lightened(0.24), rad))

	static func _make_pill_sb(bg: Color, border: Color, rad: int) -> StyleBoxFlat:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(rad)
		sb.content_margin_left = 4
		sb.content_margin_right = 4
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		return sb


class _StatusDot extends Control:
	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 5.2, Color(0.04, 0.08, 0.14, 0.95))
		draw_circle(c, 3.8, Color(0.18, 0.92, 0.52, 1.0))


# =============================================================================
# MODAL LIFECYCLE & LAYOUT
# =============================================================================
func setup_modal(manager: RefCounted) -> void:
	_manager = manager
	name = "AccountModal"
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	add_theme_stylebox_override("panel", _make_sb(Color(0.04, 0.07, 0.15, 0.98), Color(0.26, 0.78, 0.98, 0.84), 16, 12, 10, 2))
	_build_ui()
	_layout_centered()
	refresh()


func _exit_tree() -> void:
	_provider_buttons.clear()
	_manager = null


func open_modal() -> void:
	_delete_armed = false
	_toast_message = ""
	_layout_centered()
	refresh()
	visible = true


func close_modal() -> void:
	_delete_armed = false
	visible = false
	closed.emit()


func _layout_centered() -> void:
	var vp := get_viewport()
	var vp_sz := vp.get_visible_rect().size if vp != null else Vector2(420.0, 740.0)
	var modal_w := clampf(vp_sz.x - 24.0, 300.0, 376.0)
	var modal_h := clampf(vp_sz.y - 44.0, 420.0, 580.0)
	set_anchors_preset(Control.PRESET_CENTER)
	offset_left = -modal_w * 0.5
	offset_right = modal_w * 0.5
	offset_top = -modal_h * 0.5
	offset_bottom = modal_h * 0.5
	custom_minimum_size = Vector2(modal_w, 0.0)


func _build_ui() -> void:
	var root_vbox := VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 8)
	add_child(root_vbox)

	# 1. Header row (Cloud icon + Title + 44x44 Close button)
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	root_vbox.add_child(hdr)

	var cloud_ic := AccountVectorIcon.new()
	cloud_ic.setup("cloud", Color(0.32, 0.90, 1.0), Color.WHITE, Vector2(24, 24))
	cloud_ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr.add_child(cloud_ic)

	var lbl_title := _make_label("ACCOUNT & CLOUD", 17, Color(0.92, 0.98, 1.0))
	lbl_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hdr.add_child(lbl_title)

	var btn_close := Button.new()
	btn_close.name = "CloseAccountBtn"
	btn_close.text = ""
	btn_close.custom_minimum_size = Vector2(44, 44)
	btn_close.focus_mode = Control.FOCUS_NONE
	btn_close.add_theme_stylebox_override("normal", _make_sb(Color(0.14, 0.20, 0.34, 0.95), Color(0.46, 0.72, 0.92, 0.75), 10, 4, 4, 1))
	btn_close.add_theme_stylebox_override("hover", _make_sb(Color(0.20, 0.28, 0.44, 0.98), Color(0.62, 0.86, 1.0, 0.88), 10, 4, 4, 1))
	btn_close.add_theme_stylebox_override("pressed", _make_sb(Color(0.10, 0.15, 0.26, 0.98), Color(0.46, 0.72, 0.92, 0.75), 10, 4, 4, 1))
	btn_close.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var x_cc := CenterContainer.new()
	x_cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	x_cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var x_ic := AccountVectorIcon.new()
	x_ic.setup("close", Color(0.95, 0.98, 1.0), Color.WHITE, Vector2(18, 18))
	x_cc.add_child(x_ic)
	btn_close.add_child(x_cc)
	btn_close.pressed.connect(close_modal)
	hdr.add_child(btn_close)

	# Scrollable body so small viewports never clip any button
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_vbox.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	scroll.add_child(body)

	# 2. Profile Summary Card
	var prof_card := PanelContainer.new()
	prof_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prof_card.add_theme_stylebox_override("panel", _make_sb(Color(0.07, 0.11, 0.22, 0.96), Color(0.22, 0.56, 0.84, 0.58), 12, 10, 8, 1))
	body.add_child(prof_card)

	var prof_vbox := VBoxContainer.new()
	prof_vbox.add_theme_constant_override("separation", 5)
	prof_card.add_child(prof_vbox)

	var prof_top := HBoxContainer.new()
	prof_top.add_theme_constant_override("separation", 10)
	prof_vbox.add_child(prof_top)

	var avatar_box := PanelContainer.new()
	avatar_box.custom_minimum_size = Vector2(40, 40)
	avatar_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	avatar_box.add_theme_stylebox_override("panel", _make_sb(Color(0.11, 0.18, 0.34, 0.95), Color(0.32, 0.78, 0.96, 0.70), 20, 4, 4, 1))
	prof_top.add_child(avatar_box)

	var av_cc := CenterContainer.new()
	av_cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_icon = AccountVectorIcon.new()
	_profile_icon.setup("user", Color(0.90, 0.96, 1.0), Color(0.24, 0.94, 1.0), Vector2(22, 22))
	av_cc.add_child(_profile_icon)
	avatar_box.add_child(av_cc)

	var prof_info := VBoxContainer.new()
	prof_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prof_info.add_theme_constant_override("separation", 2)
	prof_top.add_child(prof_info)

	_lbl_profile_name = _make_label("Guest Player", 15, Color(0.96, 0.99, 1.0))
	prof_info.add_child(_lbl_profile_name)

	_lbl_profile_sub = _make_label("Local Save Only", 12, Color(0.64, 0.78, 0.94))
	prof_info.add_child(_lbl_profile_sub)

	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 6)
	prof_vbox.add_child(chip_row)

	_lbl_progress_chip = _make_label("Progress", 12, Color(1.0, 0.88, 0.36))
	_lbl_progress_chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chip_row.add_child(_lbl_progress_chip)

	_lbl_sync_status = _make_label("Local Save", 11, Color(0.42, 0.94, 0.68))
	_lbl_sync_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	chip_row.add_child(_lbl_sync_status)

	# Optional editable display name row (shown when signed in)
	_name_row = HBoxContainer.new()
	_name_row.add_theme_constant_override("separation", 6)
	_name_row.visible = false
	prof_vbox.add_child(_name_row)

	_name_edit = LineEdit.new()
	_name_edit.name = "DisplayNameEdit"
	_name_edit.placeholder_text = "Gamer Tag"
	_name_edit.max_length = 24
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.custom_minimum_size = Vector2(120, 44)
	_name_edit.add_theme_font_size_override("font_size", 13)
	_name_edit.add_theme_stylebox_override("normal", _make_sb(Color(0.04, 0.07, 0.14, 0.96), Color(0.28, 0.56, 0.80, 0.65), 8, 8, 4, 1))
	_name_row.add_child(_name_edit)

	_btn_save_name = _make_cta_button("SAVE", Color(0.12, 0.44, 0.58), Vector2(68, 44), 12)
	_btn_save_name.name = "BtnSaveDisplayName"
	_btn_save_name.pressed.connect(_on_save_name_pressed)
	_name_row.add_child(_btn_save_name)

	# 3. Toast Feedback Banner
	_toast_panel = PanelContainer.new()
	_toast_panel.visible = false
	_toast_panel.add_theme_stylebox_override("panel", _make_sb(Color(0.06, 0.28, 0.20, 0.96), Color(0.28, 0.92, 0.60, 0.85), 10, 10, 6, 1))
	body.add_child(_toast_panel)

	_lbl_toast = _make_label("", 12, Color(0.90, 1.0, 0.94))
	_lbl_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_panel.add_child(_lbl_toast)

	# 4. Three Official Direct Connect Buttons (>= 48px tall each)
	_build_provider_button(body, "google", "Continue with Google Play", Color(0.97, 0.98, 1.0), Color(0.10, 0.14, 0.22), Color(0.76, 0.84, 0.94))
	_build_provider_button(body, "apple", "Continue with Apple Game Center", Color(0.09, 0.10, 0.14), Color(0.98, 0.99, 1.0), Color(0.42, 0.48, 0.58))
	_build_provider_button(body, "samsung", "Continue with Samsung Account", Color(0.08, 0.16, 0.63), Color(0.98, 0.99, 1.0), Color(0.38, 0.58, 1.0))

	# 5. Sync Now CTA (>= 48px tall)
	_btn_sync_now = Button.new()
	_btn_sync_now.name = "BtnSyncNow"
	_btn_sync_now.text = ""
	_btn_sync_now.custom_minimum_size = Vector2(44, 48)
	_btn_sync_now.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_sync_now.focus_mode = Control.FOCUS_NONE
	_btn_sync_now.add_theme_stylebox_override("normal", _make_sb(Color(0.08, 0.44, 0.36, 0.96), Color(0.32, 0.92, 0.72, 0.85), 12, 10, 6, 1))
	_btn_sync_now.add_theme_stylebox_override("hover", _make_sb(Color(0.11, 0.54, 0.44, 0.98), Color(0.46, 0.98, 0.80, 0.95), 12, 10, 6, 1))
	_btn_sync_now.add_theme_stylebox_override("pressed", _make_sb(Color(0.06, 0.34, 0.28, 0.98), Color(0.32, 0.92, 0.72, 0.85), 12, 10, 6, 1))
	_btn_sync_now.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_btn_sync_now.pressed.connect(_on_sync_now_pressed)
	body.add_child(_btn_sync_now)

	var sync_row := HBoxContainer.new()
	sync_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	sync_row.alignment = BoxContainer.ALIGNMENT_CENTER
	sync_row.add_theme_constant_override("separation", 8)
	sync_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_btn_sync_now.add_child(sync_row)

	var sync_ic := AccountVectorIcon.new()
	sync_ic.setup("sync", Color(0.92, 1.0, 0.96), Color(0.44, 0.98, 0.80), Vector2(20, 20))
	sync_ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sync_row.add_child(sync_ic)

	var sync_lbl := _make_label("SYNC NOW", 14, Color(0.96, 1.0, 0.98))
	sync_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sync_row.add_child(sync_lbl)

	# 6. Collapsible Transfer Code Section
	_btn_toggle_transfer = Button.new()
	_btn_toggle_transfer.name = "BtnToggleTransfer"
	_btn_toggle_transfer.text = ""
	_btn_toggle_transfer.custom_minimum_size = Vector2(44, 46)
	_btn_toggle_transfer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_toggle_transfer.focus_mode = Control.FOCUS_NONE
	_btn_toggle_transfer.add_theme_stylebox_override("normal", _make_sb(Color(0.10, 0.15, 0.28, 0.95), Color(0.36, 0.56, 0.84, 0.60), 10, 10, 4, 1))
	_btn_toggle_transfer.add_theme_stylebox_override("hover", _make_sb(Color(0.14, 0.21, 0.36, 0.98), Color(0.50, 0.72, 0.96, 0.80), 10, 10, 4, 1))
	_btn_toggle_transfer.add_theme_stylebox_override("pressed", _make_sb(Color(0.08, 0.12, 0.22, 0.98), Color(0.36, 0.56, 0.84, 0.60), 10, 10, 4, 1))
	_btn_toggle_transfer.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_btn_toggle_transfer.pressed.connect(_on_toggle_transfer_pressed)
	body.add_child(_btn_toggle_transfer)

	var tr_row := HBoxContainer.new()
	tr_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr_row.alignment = BoxContainer.ALIGNMENT_CENTER
	tr_row.add_theme_constant_override("separation", 8)
	tr_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_btn_toggle_transfer.add_child(tr_row)

	var tr_ic := AccountVectorIcon.new()
	tr_ic.setup("transfer", Color(0.76, 0.90, 1.0), Color(1.0, 0.86, 0.36), Vector2(18, 18))
	tr_ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr_row.add_child(tr_ic)

	var tr_lbl := _make_label("TRANSFER CODE", 13, Color(0.86, 0.94, 1.0))
	tr_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tr_row.add_child(tr_lbl)

	_transfer_box = VBoxContainer.new()
	_transfer_box.visible = false
	_transfer_box.add_theme_constant_override("separation", 6)
	body.add_child(_transfer_box)

	var exp_row := HBoxContainer.new()
	exp_row.add_theme_constant_override("separation", 6)
	_transfer_box.add_child(exp_row)

	_export_edit = LineEdit.new()
	_export_edit.editable = false
	_export_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_export_edit.custom_minimum_size = Vector2(120, 44)
	_export_edit.add_theme_font_size_override("font_size", 11)
	_export_edit.add_theme_stylebox_override("read_only", _make_sb(Color(0.04, 0.06, 0.12, 0.95), Color(0.24, 0.44, 0.68, 0.55), 8, 8, 4, 1))
	exp_row.add_child(_export_edit)

	var btn_copy := _make_cta_button("COPY", Color(0.16, 0.36, 0.62), Vector2(76, 44), 12)
	btn_copy.name = "BtnCopyTransferCode"
	btn_copy.pressed.connect(_on_copy_code_pressed)
	exp_row.add_child(btn_copy)

	var imp_row := HBoxContainer.new()
	imp_row.add_theme_constant_override("separation", 6)
	_transfer_box.add_child(imp_row)

	_import_edit = LineEdit.new()
	_import_edit.placeholder_text = "Paste GS1... code"
	_import_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_import_edit.custom_minimum_size = Vector2(120, 44)
	_import_edit.add_theme_font_size_override("font_size", 11)
	_import_edit.add_theme_stylebox_override("normal", _make_sb(Color(0.04, 0.06, 0.12, 0.95), Color(0.24, 0.44, 0.68, 0.55), 8, 8, 4, 1))
	imp_row.add_child(_import_edit)

	var btn_imp := _make_cta_button("MERGE", Color(0.14, 0.50, 0.36), Vector2(76, 44), 12)
	btn_imp.name = "BtnImportTransferCode"
	btn_imp.pressed.connect(_on_import_code_pressed)
	imp_row.add_child(btn_imp)

	# 7. Sign Out & Delete Data Footer Row (App Store 5.1.1(v) / Play Data Safety compliant)
	_footer_row = HBoxContainer.new()
	_footer_row.add_theme_constant_override("separation", 8)
	_footer_row.visible = false
	body.add_child(_footer_row)

	_btn_sign_out = _make_cta_button("SIGN OUT", Color(0.24, 0.28, 0.40), Vector2(100, 46), 12)
	_btn_sign_out.name = "BtnSignOut"
	_btn_sign_out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_sign_out.pressed.connect(_on_sign_out_pressed)
	_footer_row.add_child(_btn_sign_out)

	_btn_delete = _make_cta_button("DELETE DATA", Color(0.50, 0.14, 0.20), Vector2(100, 46), 12)
	_btn_delete.name = "BtnDeleteAccount"
	_btn_delete.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_delete.pressed.connect(_on_delete_pressed)
	_footer_row.add_child(_btn_delete)


func _build_provider_button(parent: Control, prov: String, label_text: String, bg: Color, fg: Color, border: Color) -> void:
	var btn := Button.new()
	btn.name = "BtnConnect_%s" % prov
	btn.text = ""
	btn.custom_minimum_size = Vector2(44, 50)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_stylebox_override("normal", _make_sb(bg, border, 12, 10, 6, 1))
	btn.add_theme_stylebox_override("hover", _make_sb(bg.lightened(0.08), border.lightened(0.18), 12, 10, 6, 1))
	btn.add_theme_stylebox_override("pressed", _make_sb(bg.darkened(0.10), border, 12, 10, 6, 1))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.pressed.connect(_on_provider_pressed.bind(prov))
	parent.add_child(btn)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_right = -10
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)

	var ic := AccountVectorIcon.new()
	var ic_col := Color(0.98, 0.99, 1.0)
	var ic_acc := Color(0.56, 0.84, 1.0)
	ic.setup(prov, ic_col, ic_acc, Vector2(22, 22))
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)

	var lbl := _make_label(label_text, 13, fg)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	row.add_child(lbl)

	var badge := PanelContainer.new()
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.visible = false
	badge.add_theme_stylebox_override("panel", _make_sb(Color(0.12, 0.56, 0.36, 0.95), Color(0.42, 0.96, 0.68, 0.90), 8, 6, 2, 1))
	row.add_child(badge)

	var badge_lbl := _make_label("REC", 10, Color(0.96, 1.0, 0.98))
	badge_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(badge_lbl)

	_provider_buttons[prov] = {
		"btn": btn,
		"lbl": lbl,
		"badge": badge,
		"badge_lbl": badge_lbl,
	}


# =============================================================================
# REFRESH & HANDLERS
# =============================================================================
func refresh() -> void:
	if _manager == null:
		return

	var signed: bool = bool(_manager.call("is_signed_in"))
	var rec_prov: String = str(_manager.call("get_recommended_provider"))
	var summary: Dictionary = _manager.call("get_local_summary")
	var sync_st: Dictionary = _manager.call("get_sync_status")

	var lvl_txt := str(summary.get("level_label", ""))
	var cur_txt := str(summary.get("currency_label", ""))
	if not lvl_txt.is_empty() and not cur_txt.is_empty():
		_lbl_progress_chip.text = "%s · %s" % [lvl_txt, cur_txt]
	elif not lvl_txt.is_empty():
		_lbl_progress_chip.text = lvl_txt
	else:
		_lbl_progress_chip.text = "Ready"

	_lbl_sync_status.text = str(sync_st.get("message", "Local Save"))

	if signed:
		var prof: Dictionary = _manager.call("get_active_profile")
		var prov := str(prof.get("primary_provider", "google"))
		var dname := str(prof.get("display_name", "Player"))
		var prov_label: String = str(_manager.call("get_provider_label", prov))
		var mode := "Native SDK" if str(prof.get("connection_mode", "")) == "native-sdk" else "Cloud Vault"
		_lbl_profile_name.text = dname
		_lbl_profile_sub.text = "%s · %s" % [prov_label, mode]
		_profile_icon.setup(prov, Color(0.98, 0.99, 1.0), Color(0.56, 0.84, 1.0), Vector2(22, 22))
		_name_row.visible = true
		if not _name_edit.has_focus():
			_name_edit.text = dname
		_footer_row.visible = true
		_btn_delete.text = "CONFIRM DELETE?" if _delete_armed else "DELETE DATA"
	else:
		_lbl_profile_name.text = "Guest Player"
		_lbl_profile_sub.text = "Sign in to protect your progress"
		_profile_icon.setup("user", Color(0.88, 0.96, 1.0), Color(0.24, 0.94, 1.0), Vector2(22, 22))
		_name_row.visible = false
		_footer_row.visible = false

	for prov in AccountManagerScript.PROVIDERS:
		var entry: Dictionary = _provider_buttons[prov]
		var lbl: Label = entry["lbl"]
		var badge: PanelContainer = entry["badge"]
		var badge_lbl: Label = entry["badge_lbl"]
		var prov_label: String = str(_manager.call("get_provider_label", prov))
		if signed:
			var linked: bool = bool(_manager.call("is_provider_linked", prov))
			if linked:
				lbl.text = "%s Connected" % prov_label
				badge.visible = true
				badge_lbl.text = "LINKED"
				badge.add_theme_stylebox_override("panel", _make_sb(Color(0.10, 0.56, 0.36, 0.95), Color(0.42, 0.96, 0.68, 0.90), 8, 6, 2, 1))
			else:
				lbl.text = "Link %s" % prov_label
				badge.visible = false
		else:
			lbl.text = "Continue with %s" % prov_label
			if prov == rec_prov:
				badge.visible = true
				badge_lbl.text = "REC"
				badge.add_theme_stylebox_override("panel", _make_sb(Color(0.16, 0.48, 0.82, 0.95), Color(0.52, 0.86, 1.0, 0.90), 8, 6, 2, 1))
			else:
				badge.visible = false

	if _transfer_expanded:
		_export_edit.text = str(_manager.call("export_sync_code"))

	if not _toast_message.is_empty():
		_lbl_toast.text = _toast_message
		_toast_panel.visible = true
	else:
		_toast_panel.visible = false


func _show_toast(msg: String, is_error: bool = false) -> void:
	_toast_message = msg
	if is_error:
		_toast_panel.add_theme_stylebox_override("panel", _make_sb(Color(0.38, 0.10, 0.14, 0.96), Color(0.98, 0.42, 0.48, 0.85), 10, 10, 6, 1))
		_lbl_toast.add_theme_color_override("font_color", Color(1.0, 0.90, 0.92))
	else:
		_toast_panel.add_theme_stylebox_override("panel", _make_sb(Color(0.06, 0.28, 0.20, 0.96), Color(0.28, 0.92, 0.60, 0.85), 10, 10, 6, 1))
		_lbl_toast.add_theme_color_override("font_color", Color(0.90, 1.0, 0.94))
	refresh()


func _on_provider_pressed(prov: String) -> void:
	if _manager == null:
		return
	_delete_armed = false
	var res: Dictionary
	if bool(_manager.call("is_signed_in")):
		if bool(_manager.call("is_provider_linked", prov)):
			res = _manager.call("sync_now")
		else:
			res = _manager.call("link_provider", prov)
	else:
		res = _manager.call("connect_provider", prov)
	if bool(res.get("ok", false)):
		_show_toast(str(res.get("message", "Connected!")), false)
		account_changed.emit()
	else:
		_show_toast(str(res.get("error", "Sign-in failed")), true)


func _on_save_name_pressed() -> void:
	if _manager == null:
		return
	if bool(_manager.call("update_display_name", _name_edit.text)):
		_show_toast("Display name updated", false)
		account_changed.emit()
	else:
		_show_toast("Enter a valid display name", true)


func _on_sync_now_pressed() -> void:
	if _manager == null:
		return
	_delete_armed = false
	var res: Dictionary = _manager.call("sync_now")
	_show_toast(str(res.get("message", "Synced!")), not bool(res.get("ok", false)))
	account_changed.emit()


func _on_toggle_transfer_pressed() -> void:
	_transfer_expanded = not _transfer_expanded
	_transfer_box.visible = _transfer_expanded
	if _transfer_expanded and _manager != null:
		_export_edit.text = str(_manager.call("export_sync_code"))


func _on_copy_code_pressed() -> void:
	if _manager == null:
		return
	var code: String = str(_manager.call("export_sync_code"))
	_export_edit.text = code
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(code)
	_show_toast("Transfer code copied!", false)


func _on_import_code_pressed() -> void:
	if _manager == null:
		return
	var res: Dictionary = _manager.call("import_sync_code", _import_edit.text)
	if bool(res.get("ok", false)):
		_import_edit.text = ""
		_show_toast(str(res.get("message", "Transfer imported!")), false)
		account_changed.emit()
	else:
		_show_toast(str(res.get("error", "Invalid transfer code")), true)


func _on_sign_out_pressed() -> void:
	if _manager == null:
		return
	_delete_armed = false
	_manager.call("sign_out", false)
	_show_toast("Signed out (progress saved to vault)", false)
	account_changed.emit()


func _on_delete_pressed() -> void:
	if _manager == null:
		return
	if not _delete_armed:
		_delete_armed = true
		_show_toast("Tap DELETE DATA again to confirm", true)
		return
	_delete_armed = false
	_manager.call("delete_account_data")
	_show_toast("Account data deleted", false)
	account_changed.emit()


# =============================================================================
# STYLE HELPERS
# =============================================================================
static func _make_label(txt: String, font_sz: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.add_theme_font_size_override("font_size", font_sz)
	lbl.add_theme_color_override("font_color", col)
	return lbl


static func _make_cta_button(txt: String, bg: Color, min_sz: Vector2, font_sz: int) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = Vector2(maxf(44.0, min_sz.x), maxf(44.0, min_sz.y))
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.add_theme_color_override("font_color", Color(0.96, 0.99, 1.0))
	btn.add_theme_stylebox_override("normal", _make_sb(bg, bg.lightened(0.32), 10, 8, 4, 1))
	btn.add_theme_stylebox_override("hover", _make_sb(bg.lightened(0.12), bg.lightened(0.42), 10, 8, 4, 1))
	btn.add_theme_stylebox_override("pressed", _make_sb(bg.darkened(0.14), bg.lightened(0.42), 10, 8, 4, 1))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn


static func _make_sb(bg: Color, border: Color, radius: int = 10, pad_x: int = 8, pad_y: int = 4, border_w: int = 1) -> StyleBoxFlat:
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
