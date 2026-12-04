extends CanvasLayer
## Menu tạm dừng trong khi chơi (bấm Esc để bật/tắt).
## Cho phép: Tiếp tục · Lưu tiến trình · Cài đặt & Âm thanh · Về Menu chính · Thoát game.

const FONT := preload("res://assets/fonts/vt323_regular.ttf")
const SETTINGS_SCENE := preload("res://ui/settings/settings.tscn")
const MAIN_MENU_PATH := "res://ui/menu/main_menu.tscn"

const COL_BG := Color(0.08, 0.08, 0.11, 0.96)
const COL_BORDER := Color(0.78, 0.76, 0.88, 0.72)
const COL_GOLD := Color(0.96, 0.78, 0.35)
const COL_TEXT := Color(0.96, 0.94, 0.88)
const COL_MUTED := Color(0.68, 0.66, 0.74)
const COL_SUCCESS := Color(0.55, 0.90, 0.58)
const COL_WARN := Color(0.95, 0.65, 0.45)
const COL_BTN_NORMAL := Color(0.11, 0.11, 0.16, 0.88)
const COL_BTN_FOCUS := Color(0.20, 0.17, 0.28, 0.98)

var _root: Control
var _panel: PanelContainer
var _status_label: Label
var _settings_menu: Control
var _buttons: Array[Button] = []
var _is_open := false
var _transitioning := false
var _dialogue_open := false


func _ready() -> void:
	name = "PauseMenu"
	layer = 85
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_root.hide()

	if DialogueManager:
		DialogueManager.dialogue_started.connect(func(_res: Variant) -> void:
			_dialogue_open = true
		)
		DialogueManager.dialogue_ended.connect(func(_res: Variant) -> void:
			_dialogue_open = false
		)


func _exit_tree() -> void:
	if _is_open and is_inside_tree():
		get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if _transitioning:
		return

	if _settings_menu and _settings_menu.visible:
		return

	if _is_open:
		if event.is_action_pressed(&"pause") or event.is_action_pressed(&"ui_cancel"):
			close()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"move_up"):
			_move_focus(-1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"move_down"):
			_move_focus(1)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"interact"):
			var focused := get_viewport().gui_get_focus_owner()
			if focused is Button and _buttons.has(focused):
				(focused as Button).pressed.emit()
				get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"pause"):
		if _has_blocking_ui():
			return
		open()
		get_viewport().set_input_as_handled()


func open() -> void:
	if _is_open or _transitioning:
		return
	_is_open = true
	get_tree().paused = true
	_status_label.text = ""
	_panel.show()
	_root.show()
	if not _buttons.is_empty():
		_buttons[0].grab_focus()


func close() -> void:
	if not _is_open:
		return
	if _settings_menu and _settings_menu.visible and _settings_menu.has_method(&"close"):
		_settings_menu.call(&"close")
	_is_open = false
	_root.hide()
	get_tree().paused = false


func is_open() -> bool:
	return _is_open


func _has_blocking_ui() -> bool:
	if _dialogue_open:
		return true
	if MinigameManager and MinigameManager.is_running():
		return true
	if SceneManager and SceneManager.is_busy():
		return true
	var parent := get_parent()
	if parent:
		for child in parent.get_children():
			if child == self:
				continue
			if child is CanvasLayer and child.visible:
				var cname := String(child.name)
				if cname in ["ActionWheel", "InventoryPanel", "MashBar"]:
					return true
				# Fallback cho các UI động chưa đặt tên cố định
				for sub in child.get_children():
					if sub is Control and sub.visible and child.layer >= 70 and child.layer <= 80:
						return true
	return false


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.02, 0.05, 0.68)
	_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(520, 0)
	_panel.add_theme_stylebox_override(&"panel", _make_box(COL_BG, COL_BORDER, 2, 12))
	center.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", 40)
	margin.add_theme_constant_override(&"margin_right", 40)
	margin.add_theme_constant_override(&"margin_top", 32)
	margin.add_theme_constant_override(&"margin_bottom", 28)
	_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 14)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "TẠM DỪNG"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override(&"font", FONT)
	title.add_theme_font_size_override(&"font_size", 64)
	title.add_theme_color_override(&"font_color", COL_GOLD)
	vbox.add_child(title)

	_status_label = Label.new()
	_status_label.text = ""
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.custom_minimum_size = Vector2(0, 30)
	_status_label.add_theme_font_override(&"font", FONT)
	_status_label.add_theme_font_size_override(&"font_size", 28)
	_status_label.add_theme_color_override(&"font_color", COL_SUCCESS)
	vbox.add_child(_status_label)

	var entries := [
		["Tiếp tục", _on_resume_pressed],
		["Lưu tiến trình", _on_save_pressed],
		["Cài đặt & Âm thanh", _on_settings_pressed],
		["Về Menu chính", _on_main_menu_pressed],
		["Thoát game", _on_quit_pressed],
	]

	for entry: Array in entries:
		var btn := _create_button(String(entry[0]))
		btn.pressed.connect(entry[1] as Callable)
		vbox.add_child(btn)
		_buttons.append(btn)

	var count := _buttons.size()
	for i in range(count):
		var curr := _buttons[i]
		var prev := _buttons[(i - 1 + count) % count]
		var next := _buttons[(i + 1) % count]
		curr.focus_neighbor_top = curr.get_path_to(prev)
		curr.focus_neighbor_bottom = curr.get_path_to(next)

	var hint := Label.new()
	hint.text = "↑/↓ hoặc W/S chọn  ·  Enter / E xác nhận  ·  Esc tiếp tục"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_override(&"font", FONT)
	hint.add_theme_font_size_override(&"font_size", 26)
	hint.add_theme_color_override(&"font_color", COL_MUTED)
	vbox.add_child(hint)

	_settings_menu = SETTINGS_SCENE.instantiate() as Control
	_settings_menu.hide()
	_settings_menu.connect(&"closed", _on_settings_closed)
	_root.add_child(_settings_menu)


func _create_button(label: String) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size = Vector2(400, 58)
	btn.focus_mode = Control.FOCUS_ALL
	btn.add_theme_font_override(&"font", FONT)
	btn.add_theme_font_size_override(&"font_size", 40)
	btn.add_theme_color_override(&"font_color", COL_TEXT)
	btn.add_theme_color_override(&"font_hover_color", COL_GOLD)
	btn.add_theme_color_override(&"font_focus_color", COL_GOLD)
	btn.add_theme_color_override(&"font_pressed_color", COL_GOLD)
	btn.add_theme_stylebox_override(&"normal", _make_box(COL_BTN_NORMAL, COL_BORDER, 2, 8))
	btn.add_theme_stylebox_override(&"hover", _make_box(COL_BTN_FOCUS, COL_GOLD, 3, 8))
	btn.add_theme_stylebox_override(&"focus", _make_box(COL_BTN_FOCUS, COL_GOLD, 3, 8))
	btn.add_theme_stylebox_override(&"pressed", _make_box(Color(0.24, 0.20, 0.34, 1.0), COL_GOLD, 3, 8))
	btn.set_meta(&"base_text", label)
	btn.focus_entered.connect(func() -> void:
		btn.text = "▸  %s  ◂" % String(btn.get_meta(&"base_text"))
	)
	btn.focus_exited.connect(func() -> void:
		btn.text = String(btn.get_meta(&"base_text"))
	)
	btn.mouse_entered.connect(func() -> void:
		if _is_open and not _transitioning and not _settings_menu.visible:
			btn.grab_focus()
	)
	return btn


func _move_focus(delta: int) -> void:
	if _buttons.is_empty():
		return
	var focused := get_viewport().gui_get_focus_owner()
	var idx := _buttons.find(focused)
	if idx == -1:
		_buttons[0].grab_focus()
		return
	_buttons[(idx + delta + _buttons.size()) % _buttons.size()].grab_focus()


func _on_resume_pressed() -> void:
	close()


func _on_save_pressed() -> void:
	var ok := SaveManager.save_game(true)
	if ok:
		var t := Time.get_time_dict_from_system()
		_status_label.add_theme_color_override(&"font_color", COL_SUCCESS)
		_status_label.text = "Đã lưu tiến trình (%02d:%02d:%02d)" % [t["hour"], t["minute"], t["second"]]
	else:
		_status_label.add_theme_color_override(&"font_color", COL_WARN)
		_status_label.text = "Chưa thể lưu ngay lúc này"


func _on_settings_pressed() -> void:
	_panel.hide()
	_settings_menu.call(&"open")


func _on_settings_closed() -> void:
	_panel.show()
	if _buttons.size() >= 3:
		_buttons[2].grab_focus()


func _on_main_menu_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	if SaveManager._can_save_now():
		SaveManager.save_game(false)
	_is_open = false
	get_tree().paused = false
	get_tree().change_scene_to_file(MAIN_MENU_PATH)


func _on_quit_pressed() -> void:
	if _transitioning:
		return
	_transitioning = true
	if SaveManager._can_save_now():
		SaveManager.save_game(false)
	_is_open = false
	get_tree().paused = false
	get_tree().quit()


func _make_box(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.anti_aliasing = false
	return sb
