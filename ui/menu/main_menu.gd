extends Control
## Menu chính của Mùa Gió Về (scene khởi chạy).
## Tạm thời dùng nền đen (node Background trong main_menu.tscn — có thể thay bằng ảnh/cảnh sau).
## 4 lựa chọn: Tiếp tục (chỉ hiện khi có save) · Chơi mới · Cài đặt · Thoát.

const FONT := preload("res://assets/fonts/vt323_regular.ttf")
const SETTINGS_SCENE := preload("res://ui/settings/settings.tscn")
const SETTINGS_SCRIPT := preload("res://ui/settings/settings.gd")

const COL_GOLD := Color(0.96, 0.78, 0.35)
const COL_TEXT := Color(0.96, 0.94, 0.88)
const COL_MUTED := Color(0.58, 0.56, 0.64)
const COL_BTN_NORMAL_BG := Color(0.08, 0.08, 0.11, 0.72)
const COL_BTN_FOCUS_BG := Color(0.15, 0.13, 0.2, 0.94)
const COL_BTN_BORDER := Color(0.78, 0.76, 0.88, 0.45)

var _menu_box: VBoxContainer
var _continue_btn: Button
var _new_game_btn: Button
var _settings_btn: Button
var _quit_btn: Button
var _visible_buttons: Array[Button] = []
var _settings_menu: Control
var _fade: ColorRect
var _transitioning := false


func _ready() -> void:
	SETTINGS_SCRIPT.apply_saved_settings()
	_build_ui()
	_refresh_save_button()
	_setup_focus_chain()
	_focus_first_button()
	_fade_in()


func _build_ui() -> void:
	# Lớp căn giữa nội dung chính
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override(&"margin_left", 80)
	margin.add_theme_constant_override(&"margin_right", 80)
	margin.add_theme_constant_override(&"margin_top", 80)
	margin.add_theme_constant_override(&"margin_bottom", 48)
	add_child(margin)

	var layout := VBoxContainer.new()
	layout.alignment = BoxContainer.ALIGNMENT_CENTER
	layout.add_theme_constant_override(&"separation", 56)
	margin.add_child(layout)

	# --- Tiêu đề game ---
	var title_box := VBoxContainer.new()
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	title_box.add_theme_constant_override(&"separation", 8)
	layout.add_child(title_box)

	var title := Label.new()
	title.text = "MÙA GIÓ VỀ"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override(&"font", FONT)
	title.add_theme_font_size_override(&"font_size", 132)
	title.add_theme_color_override(&"font_color", COL_GOLD)
	title_box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Làng Cỏ"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_override(&"font", FONT)
	subtitle.add_theme_font_size_override(&"font_size", 40)
	subtitle.add_theme_color_override(&"font_color", COL_MUTED)
	title_box.add_child(subtitle)

	# --- Danh sách nút ---
	var btn_center := CenterContainer.new()
	layout.add_child(btn_center)

	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override(&"separation", 18)
	btn_center.add_child(_menu_box)

	_continue_btn = _create_menu_button("Tiếp tục")
	_continue_btn.pressed.connect(_on_continue_pressed)
	_menu_box.add_child(_continue_btn)

	_new_game_btn = _create_menu_button("Chơi mới")
	_new_game_btn.pressed.connect(_on_new_game_pressed)
	_menu_box.add_child(_new_game_btn)

	_settings_btn = _create_menu_button("Cài đặt")
	_settings_btn.pressed.connect(_on_settings_pressed)
	_menu_box.add_child(_settings_btn)

	_quit_btn = _create_menu_button("Thoát")
	_quit_btn.pressed.connect(_on_quit_pressed)
	_menu_box.add_child(_quit_btn)

	# --- Gợi ý phím ở cạnh dưới ---
	var hint := Label.new()
	hint.text = "↑/↓ hoặc W/S chọn  ·  Enter / E xác nhận  ·  Chuột bấm trực tiếp"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -64
	hint.offset_bottom = -20
	hint.add_theme_font_override(&"font", FONT)
	hint.add_theme_font_size_override(&"font_size", 32)
	hint.add_theme_color_override(&"font_color", COL_MUTED)
	add_child(hint)

	# --- Màn hình Cài đặt (overlay, ẩn mặc định) ---
	_settings_menu = SETTINGS_SCENE.instantiate() as Control
	_settings_menu.hide()
	_settings_menu.connect(&"closed", _on_settings_closed)
	add_child(_settings_menu)

	# --- Lớp fade chuyển cảnh ---
	_fade = ColorRect.new()
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color(0, 0, 0, 1)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)


func _create_menu_button(label: String) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(360, 68)
	btn.focus_mode = Control.FOCUS_ALL
	btn.add_theme_font_override(&"font", FONT)
	btn.add_theme_font_size_override(&"font_size", 46)
	btn.add_theme_color_override(&"font_color", COL_TEXT)
	btn.add_theme_color_override(&"font_hover_color", COL_GOLD)
	btn.add_theme_color_override(&"font_focus_color", COL_GOLD)
	btn.add_theme_color_override(&"font_pressed_color", COL_GOLD)
	btn.add_theme_stylebox_override(&"normal", _make_box(COL_BTN_NORMAL_BG, COL_BTN_BORDER, 2, 8))
	btn.add_theme_stylebox_override(&"hover", _make_box(COL_BTN_FOCUS_BG, COL_GOLD, 3, 8))
	btn.add_theme_stylebox_override(&"focus", _make_box(COL_BTN_FOCUS_BG, COL_GOLD, 3, 8))
	btn.add_theme_stylebox_override(&"pressed", _make_box(Color(0.22, 0.19, 0.3, 1.0), COL_GOLD, 3, 8))

	btn.set_meta(&"base_text", label)
	btn.focus_entered.connect(func() -> void:
		btn.text = "▸  %s  ◂" % String(btn.get_meta(&"base_text"))
	)
	btn.focus_exited.connect(func() -> void:
		btn.text = String(btn.get_meta(&"base_text"))
	)
	btn.mouse_entered.connect(func() -> void:
		if not _transitioning and not _settings_menu.visible:
			btn.grab_focus()
	)
	return btn


func _refresh_save_button() -> void:
	_continue_btn.visible = SaveManager.has_save()


func _setup_focus_chain() -> void:
	_visible_buttons.clear()
	for btn: Button in [_continue_btn, _new_game_btn, _settings_btn, _quit_btn]:
		if btn.visible:
			_visible_buttons.append(btn)

	var count := _visible_buttons.size()
	for i in range(count):
		var curr := _visible_buttons[i]
		var prev := _visible_buttons[(i - 1 + count) % count]
		var next := _visible_buttons[(i + 1) % count]
		curr.focus_neighbor_top = curr.get_path_to(prev)
		curr.focus_neighbor_bottom = curr.get_path_to(next)


func _focus_first_button() -> void:
	if not _visible_buttons.is_empty():
		_visible_buttons[0].grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if _transitioning or _settings_menu.visible:
		return

	# Hỗ trợ thêm W/S và E (theo điều khiển game trong project.godot)
	if event.is_action_pressed(&"move_up"):
		_move_focus(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"move_down"):
		_move_focus(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"interact"):
		var focused := get_viewport().gui_get_focus_owner()
		if focused is Button and _visible_buttons.has(focused):
			(focused as Button).pressed.emit()
			get_viewport().set_input_as_handled()


func _move_focus(delta: int) -> void:
	if _visible_buttons.is_empty():
		return
	var focused := get_viewport().gui_get_focus_owner()
	var idx := _visible_buttons.find(focused)
	if idx == -1:
		_visible_buttons[0].grab_focus()
		return
	var next_idx := (idx + delta + _visible_buttons.size()) % _visible_buttons.size()
	_visible_buttons[next_idx].grab_focus()


# --- Xử lý 4 nút --------------------------------------------------------------

func _on_continue_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	await _fade_out()

	if SaveManager.load_game():
		return

	# Nếu file save lỗi / không tải được thì hiện lại menu thay vì kẹt màn đen
	_transitioning = false
	_refresh_save_button()
	_setup_focus_chain()
	_focus_first_button()
	_fade_in()


func _on_new_game_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	await _fade_out()
	SaveManager.new_game()


func _on_settings_pressed() -> void:
	if _transitioning:
		return
	_settings_menu.call(&"open")


func _on_settings_closed() -> void:
	_refresh_save_button()
	_setup_focus_chain()
	_settings_btn.grab_focus()


func _on_quit_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	await _fade_out()
	get_tree().quit()


# --- Hiệu ứng chuyển cảnh -----------------------------------------------------

func _fade_in() -> void:
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 0.0, 0.35)


func _fade_out() -> void:
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.25)
	await tw.finished


func _make_box(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.anti_aliasing = false
	return sb
