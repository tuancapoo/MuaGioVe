class_name ControlsPopup
extends CanvasLayer
## Popup hướng dẫn nút chơi trong quá trình chơi game.
## Nhấn phím H (show_hint) hoặc bấm nút "[H] Nút chơi" ở góc dưới phải để bật/tắt.

const FONT := preload("res://assets/fonts/vt323_regular.ttf")

const COL_BG := Color(0.07, 0.06, 0.10, 0.94)
const COL_BADGE_BG := Color(0.08, 0.08, 0.12, 0.78)
const COL_BORDER := Color(0.78, 0.76, 0.88, 0.75)
const COL_GOLD := Color(0.96, 0.78, 0.35)
const COL_TEXT := Color(0.96, 0.94, 0.88)
const COL_MUTED := Color(0.68, 0.66, 0.74)
const COL_KEY_BG := Color(0.16, 0.14, 0.23, 0.96)

var _badge_btn: Button
var _popup_root: Control
var _close_btn: Button
var _is_open := false
var _dialogue_open := false


## Danh sách nút chơi dùng chung cho cả Popup trong game và màn hình Cài đặt.
static func get_controls_data() -> Array[Array]:
	return [
		["W A S D / ↑ ↓ ← →", "Di chuyển nhân vật"],
		["Shift", "Chạy nhanh"],
		["E", "Tương tác / Nói chuyện / Nhặt đồ"],
		["Tab", "Mở Túi đồ & Sổ tay"],
		["Space", "Gọi Bé Na / Giữ kéo cần (Câu cá)"],
		["H", "Bật / tắt bảng hướng dẫn nút chơi"],
		["Esc", "Tạm dừng / Lưu tiến trình / Cài đặt"],
	]


## Tạo lưới hiển thị danh sách nút chơi (dùng chung cho ControlsPopup và SettingsMenu).
static func build_controls_grid(parent: VBoxContainer) -> void:
	for entry: Array in get_controls_data():
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 18)
		parent.add_child(row)

		var key_panel := PanelContainer.new()
		key_panel.custom_minimum_size = Vector2(260, 0)
		key_panel.add_theme_stylebox_override(&"panel", _make_style(COL_KEY_BG, COL_GOLD, 2, 6, 6))
		row.add_child(key_panel)

		var key_lbl := Label.new()
		key_lbl.text = String(entry[0])
		key_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		key_lbl.add_theme_font_override(&"font", FONT)
		key_lbl.add_theme_font_size_override(&"font_size", 32)
		key_lbl.add_theme_color_override(&"font_color", COL_GOLD)
		key_panel.add_child(key_lbl)

		var desc_lbl := Label.new()
		desc_lbl.text = String(entry[1])
		desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		desc_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		desc_lbl.add_theme_font_override(&"font", FONT)
		desc_lbl.add_theme_font_size_override(&"font_size", 34)
		desc_lbl.add_theme_color_override(&"font_color", COL_TEXT)
		row.add_child(desc_lbl)


static func _make_style(bg: Color, border: Color, bw: int, radius: int, pad: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(pad)
	sb.anti_aliasing = false
	return sb


func _ready() -> void:
	name = "ControlsPopup"
	layer = 55
	_build_ui()
	_popup_root.hide()

	if DialogueManager:
		DialogueManager.dialogue_started.connect(func(_res: Variant) -> void:
			_dialogue_open = true
			if _is_open:
				close()
			_update_badge_visibility()
		)
		DialogueManager.dialogue_ended.connect(func(_res: Variant) -> void:
			_dialogue_open = false
			_update_badge_visibility()
		)


func _process(_delta: float) -> void:
	_update_badge_visibility()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"show_hint"):
		if _is_open:
			close()
			get_viewport().set_input_as_handled()
		elif not _is_blocked():
			open()
			get_viewport().set_input_as_handled()
		return

	if _is_open and (event.is_action_pressed(&"pause") or event.is_action_pressed(&"ui_cancel")):
		close()
		get_viewport().set_input_as_handled()


func open() -> void:
	if _is_open or _is_blocked():
		return
	_is_open = true
	_popup_root.show()
	_badge_btn.hide()
	if _close_btn:
		_close_btn.grab_focus()


func close() -> void:
	if not _is_open:
		return
	_is_open = false
	_popup_root.hide()
	_update_badge_visibility()


func is_open() -> bool:
	return _is_open


func _is_blocked() -> bool:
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
			if child is CanvasLayer:
				if child.has_method(&"is_open"):
					if child.call(&"is_open"):
						return true
					continue
				if child.visible and String(child.name) in ["ActionWheel", "InventoryPanel", "MashBar"]:
					return true
	return false


func _update_badge_visibility() -> void:
	if not _badge_btn:
		return
	_badge_btn.visible = not _is_open and not _is_blocked()


func _build_ui() -> void:
	# Nút nhỏ góc dưới phải để người chơi bấm trực tiếp hoặc nhớ phím H
	var anchor := Control.new()
	anchor.set_anchors_preset(Control.PRESET_FULL_RECT)
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(anchor)

	_badge_btn = Button.new()
	_badge_btn.name = "HintBadge"
	_badge_btn.text = "[H] Nút chơi"
	_badge_btn.focus_mode = Control.FOCUS_NONE
	_badge_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_badge_btn.offset_left = -220
	_badge_btn.offset_top = -62
	_badge_btn.offset_right = -24
	_badge_btn.offset_bottom = -20
	_badge_btn.add_theme_font_override(&"font", FONT)
	_badge_btn.add_theme_font_size_override(&"font_size", 30)
	_badge_btn.add_theme_color_override(&"font_color", COL_GOLD)
	_badge_btn.add_theme_color_override(&"font_hover_color", COL_TEXT)
	_badge_btn.add_theme_stylebox_override(&"normal", _make_style(COL_BADGE_BG, COL_BORDER, 2, 8, 6))
	_badge_btn.add_theme_stylebox_override(&"hover", _make_style(COL_KEY_BG, COL_GOLD, 2, 8, 6))
	_badge_btn.add_theme_stylebox_override(&"pressed", _make_style(COL_KEY_BG, COL_GOLD, 2, 8, 6))
	_badge_btn.pressed.connect(open)
	anchor.add_child(_badge_btn)

	# Popup hướng dẫn chi tiết ở giữa màn hình
	_popup_root = Control.new()
	_popup_root.name = "PopupRoot"
	_popup_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_popup_root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.02, 0.05, 0.56)
	_popup_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_popup_root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(740, 0)
	panel.add_theme_stylebox_override(&"panel", _make_style(COL_BG, COL_GOLD, 3, 12, 28))
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 12)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "HƯỚNG DẪN NÚT CHƠI"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override(&"font", FONT)
	title.add_theme_font_size_override(&"font_size", 52)
	title.add_theme_color_override(&"font_color", COL_GOLD)
	vbox.add_child(title)

	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 2)
	sep.color = Color(0.78, 0.76, 0.88, 0.25)
	vbox.add_child(sep)

	build_controls_grid(vbox)

	var btn_box := CenterContainer.new()
	vbox.add_child(btn_box)

	_close_btn = Button.new()
	_close_btn.text = "Đóng (H / Esc)"
	_close_btn.custom_minimum_size = Vector2(260, 52)
	_close_btn.add_theme_font_override(&"font", FONT)
	_close_btn.add_theme_font_size_override(&"font_size", 36)
	_close_btn.add_theme_color_override(&"font_color", COL_TEXT)
	_close_btn.add_theme_color_override(&"font_hover_color", COL_GOLD)
	_close_btn.add_theme_color_override(&"font_focus_color", COL_GOLD)
	_close_btn.add_theme_stylebox_override(&"normal", _make_style(COL_KEY_BG, COL_BORDER, 2, 8, 8))
	_close_btn.add_theme_stylebox_override(&"hover", _make_style(COL_KEY_BG, COL_GOLD, 3, 8, 8))
	_close_btn.add_theme_stylebox_override(&"focus", _make_style(COL_KEY_BG, COL_GOLD, 3, 8, 8))
	_close_btn.pressed.connect(close)
	btn_box.add_child(_close_btn)
