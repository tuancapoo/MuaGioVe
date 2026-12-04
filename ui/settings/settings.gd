class_name SettingsMenu
extends Control
## Màn hình Cài đặt dùng chung cho Menu chính và Menu tạm dừng.
## Lưu cấu hình vào user://settings.cfg (không phụ thuộc GameState/save.json).

signal closed

const SETTINGS_PATH := "user://settings.cfg"
const FONT := preload("res://assets/fonts/vt323_regular.ttf")
const CONTROLS_POPUP := preload("res://ui/hud/controls_popup.gd")

const COL_BG_DIM := Color(0.0, 0.0, 0.0, 0.78)
const COL_PANEL_BG := Color(0.07, 0.06, 0.1, 0.96)
const COL_GOLD := Color(0.96, 0.78, 0.35)
const COL_BORDER := Color(0.78, 0.76, 0.88, 0.78)
const COL_TEXT := Color(1.0, 0.97, 0.88)
const COL_MUTED := Color(0.65, 0.63, 0.72)

var _sliders: Dictionary = {}        # key -> HSlider
var _value_labels: Dictionary = {}   # key -> Label
var _fullscreen_cb: CheckBox
var _gentle_cb: CheckBox
var _na_still_cb: CheckBox
var _controls_btn: Button
var _back_btn: Button
var _main_panel: PanelContainer
var _controls_panel: PanelContainer
var _controls_close_btn: Button
var _loading := false


## Đọc user://settings.cfg và áp dụng ngay khi khởi động game.
static func apply_saved_settings() -> void:
	var cfg := _load_config()
	_apply_bus_volume(&"Master", float(cfg.get_value("audio", "master", 1.0)))
	_apply_bus_volume(&"Music", float(cfg.get_value("audio", "music", 0.8)))
	_apply_bus_volume(&"SFX", float(cfg.get_value("audio", "sfx", 0.8)))
	_apply_bus_volume(&"Ambience", float(cfg.get_value("audio", "ambience", 0.8)))

	var fullscreen := bool(cfg.get_value("display", "fullscreen", false))
	_apply_fullscreen(fullscreen)

	var gentle := bool(cfg.get_value("gameplay", "gentle_mode", false))
	var na_still := bool(cfg.get_value("gameplay", "na_stay_still", false))
	if Engine.get_main_loop() is SceneTree:
		var gs := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("GameState")
		if gs:
			gs.set_flag("settings.gentle_mode", gentle)
			gs.set_flag("settings.na_stay_still", na_still)


static func _load_config() -> ConfigFile:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(SETTINGS_PATH):
		cfg.load(SETTINGS_PATH)
	return cfg


static func _apply_bus_volume(bus_name: StringName, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var clamped := clampf(linear, 0.0, 1.0)
	AudioServer.set_bus_mute(idx, clamped <= 0.001)
	if clamped > 0.001:
		AudioServer.set_bus_volume_db(idx, linear_to_db(clamped))


static func _apply_fullscreen(enabled: bool) -> void:
	if OS.has_feature("web"):
		return
	var target := DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != target:
		DisplayServer.window_set_mode(target)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_sync_from_config()


func open() -> void:
	_sync_from_config()
	if _controls_panel:
		_controls_panel.hide()
	if _main_panel:
		_main_panel.show()
	show()
	if _sliders.has("master"):
		(_sliders["master"] as Control).grab_focus()


func close() -> void:
	if _controls_panel:
		_controls_panel.hide()
	if _main_panel:
		_main_panel.show()
	hide()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"cancel") or event.is_action_pressed(&"pause"):
		if _controls_panel and _controls_panel.visible:
			_close_controls_guide()
		else:
			close()
		get_viewport().set_input_as_handled()


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = COL_BG_DIM
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_main_panel = PanelContainer.new()
	_main_panel.custom_minimum_size = Vector2(760, 0)
	_main_panel.add_theme_stylebox_override(&"panel", _make_box(COL_PANEL_BG, COL_GOLD, 4, 12, 36))
	center.add_child(_main_panel)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override(&"separation", 18)
	_main_panel.add_child(root_vb)

	var title := _make_label("CÀI ĐẶT", 60, COL_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root_vb.add_child(title)

	root_vb.add_child(_make_separator())

	# --- Âm thanh ---
	root_vb.add_child(_make_label("Âm thanh", 40, COL_GOLD))
	_add_slider_row(root_vb, "master", "Âm lượng tổng", &"Master")
	_add_slider_row(root_vb, "music", "Nhạc nền", &"Music")
	_add_slider_row(root_vb, "sfx", "Hiệu ứng (SFX)", &"SFX")
	_add_slider_row(root_vb, "ambience", "Môi trường", &"Ambience")

	root_vb.add_child(_make_separator())

	# --- Hiển thị & Trải nghiệm ---
	root_vb.add_child(_make_label("Hiển thị & Trải nghiệm", 40, COL_GOLD))
	_fullscreen_cb = _add_checkbox_row(root_vb, "Toàn màn hình (Fullscreen)", _on_fullscreen_toggled)
	_gentle_cb = _add_checkbox_row(root_vb, "Chế độ \"Nhẹ nhàng\" (giảm áp lực minigame)", _on_gameplay_toggled)
	_na_still_cb = _add_checkbox_row(root_vb, "Bé Na đứng yên (không tự đi theo)", _on_gameplay_toggled)

	root_vb.add_child(_make_separator())

	# --- Nút Hướng dẫn nút chơi & Quay lại ---
	var btn_box := HBoxContainer.new()
	btn_box.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_box.add_theme_constant_override(&"separation", 20)
	root_vb.add_child(btn_box)

	_controls_btn = _make_button("Hướng dẫn nút chơi")
	_controls_btn.custom_minimum_size = Vector2(320, 58)
	_controls_btn.pressed.connect(_open_controls_guide)
	btn_box.add_child(_controls_btn)

	_back_btn = _make_button("Quay lại")
	_back_btn.pressed.connect(close)
	btn_box.add_child(_back_btn)

	var hint := _make_label("↑/↓ Chọn  ·  ←/→ Điều chỉnh  ·  Esc Quay lại", 30, COL_MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root_vb.add_child(hint)

	# --- Bảng phụ: Hướng dẫn nút chơi ---
	_controls_panel = PanelContainer.new()
	_controls_panel.custom_minimum_size = Vector2(740, 0)
	_controls_panel.add_theme_stylebox_override(&"panel", _make_box(COL_PANEL_BG, COL_GOLD, 4, 12, 32))
	_controls_panel.hide()
	center.add_child(_controls_panel)

	var ctrl_vb := VBoxContainer.new()
	ctrl_vb.add_theme_constant_override(&"separation", 12)
	_controls_panel.add_child(ctrl_vb)

	var ctrl_title := _make_label("HƯỚNG DẪN NÚT CHƠI", 54, COL_GOLD)
	ctrl_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrl_vb.add_child(ctrl_title)

	ctrl_vb.add_child(_make_separator())
	CONTROLS_POPUP.build_controls_grid(ctrl_vb)
	ctrl_vb.add_child(_make_separator())

	var ctrl_btn_box := CenterContainer.new()
	ctrl_vb.add_child(ctrl_btn_box)

	_controls_close_btn = _make_button("Đóng")
	_controls_close_btn.pressed.connect(_close_controls_guide)
	ctrl_btn_box.add_child(_controls_close_btn)


func _open_controls_guide() -> void:
	if _main_panel:
		_main_panel.hide()
	if _controls_panel:
		_controls_panel.show()
	if _controls_close_btn:
		_controls_close_btn.grab_focus()


func _close_controls_guide() -> void:
	if _controls_panel:
		_controls_panel.hide()
	if _main_panel:
		_main_panel.show()
	if _controls_btn:
		_controls_btn.grab_focus()


func _add_slider_row(parent: VBoxContainer, key: String, label_text: String, bus_name: StringName) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 18)
	parent.add_child(row)

	var lbl := _make_label(label_text, 36, COL_TEXT)
	lbl.custom_minimum_size = Vector2(270, 0)
	row.add_child(lbl)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 5.0
	slider.value = 80.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(280, 32)
	slider.value_changed.connect(func(val: float) -> void:
		_on_volume_changed(key, bus_name, val)
	)
	row.add_child(slider)

	var val_lbl := _make_label("80%", 36, COL_GOLD)
	val_lbl.custom_minimum_size = Vector2(76, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val_lbl)

	_sliders[key] = slider
	_value_labels[key] = val_lbl


func _add_checkbox_row(parent: VBoxContainer, label_text: String, handler: Callable) -> CheckBox:
	var cb := CheckBox.new()
	cb.text = "  " + label_text
	cb.add_theme_font_override(&"font", FONT)
	cb.add_theme_font_size_override(&"font_size", 36)
	cb.add_theme_color_override(&"font_color", COL_TEXT)
	cb.add_theme_color_override(&"font_hover_color", COL_GOLD)
	cb.add_theme_color_override(&"font_focus_color", COL_GOLD)
	cb.add_theme_color_override(&"font_pressed_color", COL_GOLD)
	cb.toggled.connect(handler)
	parent.add_child(cb)
	return cb


func _sync_from_config() -> void:
	_loading = true
	var cfg := _load_config()

	var defaults := {
		"master": 1.0,
		"music": 0.8,
		"sfx": 0.8,
		"ambience": 0.8,
	}
	for key in defaults:
		var pct := roundf(float(cfg.get_value("audio", key, defaults[key])) * 100.0)
		(_sliders[key] as HSlider).value = pct
		(_value_labels[key] as Label).text = "%d%%" % int(pct)

	var is_fs := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	_fullscreen_cb.button_pressed = bool(cfg.get_value("display", "fullscreen", is_fs))
	_gentle_cb.button_pressed = bool(cfg.get_value("gameplay", "gentle_mode", false))
	_na_still_cb.button_pressed = bool(cfg.get_value("gameplay", "na_stay_still", false))
	_loading = false


func _on_volume_changed(key: String, bus_name: StringName, pct: float) -> void:
	(_value_labels[key] as Label).text = "%d%%" % int(roundf(pct))
	_apply_bus_volume(bus_name, pct / 100.0)
	if not _loading:
		_save_config()


func _on_fullscreen_toggled(enabled: bool) -> void:
	_apply_fullscreen(enabled)
	if not _loading:
		_save_config()


func _on_gameplay_toggled(_enabled: bool) -> void:
	if GameState:
		GameState.set_flag("settings.gentle_mode", _gentle_cb.button_pressed)
		GameState.set_flag("settings.na_stay_still", _na_still_cb.button_pressed)
	if not _loading:
		_save_config()


func _save_config() -> void:
	var cfg := _load_config()
	for key in _sliders:
		cfg.set_value("audio", key, (_sliders[key] as HSlider).value / 100.0)
	cfg.set_value("display", "fullscreen", _fullscreen_cb.button_pressed)
	cfg.set_value("gameplay", "gentle_mode", _gentle_cb.button_pressed)
	cfg.set_value("gameplay", "na_stay_still", _na_still_cb.button_pressed)
	cfg.save(SETTINGS_PATH)


func _make_label(text: String, size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_override(&"font", FONT)
	lbl.add_theme_font_size_override(&"font_size", size)
	lbl.add_theme_color_override(&"font_color", color)
	return lbl


func _make_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(260, 58)
	btn.add_theme_font_override(&"font", FONT)
	btn.add_theme_font_size_override(&"font_size", 42)
	btn.add_theme_color_override(&"font_color", COL_TEXT)
	btn.add_theme_color_override(&"font_hover_color", COL_GOLD)
	btn.add_theme_color_override(&"font_focus_color", COL_GOLD)
	btn.add_theme_color_override(&"font_pressed_color", COL_GOLD)
	btn.add_theme_stylebox_override(&"normal", _make_box(Color(0.11, 0.1, 0.16, 0.9), COL_BORDER, 2, 8, 10))
	btn.add_theme_stylebox_override(&"hover", _make_box(Color(0.16, 0.14, 0.22, 0.95), COL_GOLD, 3, 8, 10))
	btn.add_theme_stylebox_override(&"focus", _make_box(Color(0.16, 0.14, 0.22, 0.95), COL_GOLD, 3, 8, 10))
	btn.add_theme_stylebox_override(&"pressed", _make_box(Color(0.2, 0.17, 0.28, 1.0), COL_GOLD, 3, 8, 10))
	btn.mouse_entered.connect(func() -> void: btn.grab_focus())
	return btn


func _make_separator() -> ColorRect:
	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 2)
	sep.color = Color(0.78, 0.76, 0.88, 0.22)
	return sep


func _make_box(bg: Color, border: Color, bw: int, radius: int, pad: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(pad)
	sb.anti_aliasing = false
	return sb
