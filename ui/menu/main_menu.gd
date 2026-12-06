extends Control
## Menu chính của Mùa Gió Về (scene khởi chạy).
## Nền cảnh hoàng hôn Bờ Đê Hoàng Hôn động (nước chảy, cỏ lay, mây trôi) kèm nhạc nền & tiếng gió nhẹ.
## 4 lựa chọn: Tiếp tục (chỉ hiện khi có save) · Chơi mới · Cài đặt · Thoát.

const FONT := preload("res://assets/fonts/vt323_regular.ttf")
const SETTINGS_SCENE := preload("res://ui/settings/settings.tscn")
const SETTINGS_SCRIPT := preload("res://ui/settings/settings.gd")

const BGM_PATH := "res://assets/audio/bgm/main_menu_theme.wav"
const AMBIENCE_PATH := "res://assets/audio/ambience/soft_wind.mp3"
const SCENERY_DIR := "res://assets/maps/bo_de_hoang_hon/"
const WATER_SHADER := preload("res://world/effects/water.gdshader")
const GRASS_SHADER := preload("res://world/effects/grass_wind.gdshader")
const SCENERY_SIZE := Vector2(1152.0, 384.0)

const COL_GOLD := Color(0.96, 0.78, 0.35)
const COL_TEXT := Color(0.96, 0.94, 0.88)
const COL_MUTED := Color(0.76, 0.74, 0.80)
const COL_BTN_NORMAL_BG := Color(0.08, 0.08, 0.11, 0.78)
const COL_BTN_FOCUS_BG := Color(0.15, 0.13, 0.2, 0.94)
const COL_BTN_BORDER := Color(0.78, 0.76, 0.88, 0.5)

var _scenery_root: Node2D
var _clouds_sprite: Sprite2D
var _cloud_time := 0.0
var _music_player: AudioStreamPlayer
var _ambience_player: AudioStreamPlayer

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
	_build_scenery()
	_build_ui()
	_setup_audio()
	_refresh_save_button()
	_setup_focus_chain()
	_focus_first_button()
	_fade_in()
	resized.connect(_layout_scenery)
	_layout_scenery()


func _process(delta: float) -> void:
	if _clouds_sprite:
		_cloud_time += delta
		# Mây trôi nhẹ nhàng qua bầu trời hoàng hôn
		_clouds_sprite.position.x = sin(_cloud_time * 0.12) * 18.0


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
	title.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.7))
	title.add_theme_constant_override(&"shadow_offset_x", 4)
	title.add_theme_constant_override(&"shadow_offset_y", 4)
	title_box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Làng Cỏ"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_override(&"font", FONT)
	subtitle.add_theme_font_size_override(&"font_size", 40)
	subtitle.add_theme_color_override(&"font_color", COL_MUTED)
	subtitle.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.65))
	subtitle.add_theme_constant_override(&"shadow_offset_x", 2)
	subtitle.add_theme_constant_override(&"shadow_offset_y", 2)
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
	tw.set_parallel(true)
	tw.tween_property(_fade, "color:a", 1.0, 0.25)
	if _music_player and _music_player.playing:
		tw.tween_property(_music_player, "volume_db", -40.0, 0.25)
	if _ambience_player and _ambience_player.playing:
		tw.tween_property(_ambience_player, "volume_db", -40.0, 0.25)
	await tw.finished


func _build_scenery() -> void:
	var scenery_layer := Control.new()
	scenery_layer.name = "SceneryLayer"
	scenery_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	scenery_layer.clip_contents = true
	scenery_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scenery_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(scenery_layer)

	_scenery_root = Node2D.new()
	_scenery_root.name = "SceneryRoot"
	scenery_layer.add_child(_scenery_root)

	var water_lake := ShaderMaterial.new()
	water_lake.shader = WATER_SHADER
	water_lake.set_shader_parameter(&"fps", 7.0)
	water_lake.set_shader_parameter(&"water_top", 215.0)
	water_lake.set_shader_parameter(&"flow_speed", -3.0)
	water_lake.set_shader_parameter(&"row_wave", 0.7)
	water_lake.set_shader_parameter(&"col_wave", 0.5)
	water_lake.set_shader_parameter(&"wave_length", 18.0)
	water_lake.set_shader_parameter(&"wave_speed", 2.0)

	var water_reflect := ShaderMaterial.new()
	water_reflect.shader = WATER_SHADER
	water_reflect.set_shader_parameter(&"fps", 7.0)
	water_reflect.set_shader_parameter(&"water_top", 215.0)
	water_reflect.set_shader_parameter(&"flow_speed", -2.0)
	water_reflect.set_shader_parameter(&"row_wave", 1.0)
	water_reflect.set_shader_parameter(&"wave_length", 12.0)
	water_reflect.set_shader_parameter(&"wave_speed", 2.4)
	water_reflect.set_shader_parameter(&"sparkle", 0.32)
	water_reflect.set_shader_parameter(&"sparkle_block", 7.0)
	water_reflect.set_shader_parameter(&"sparkle_rate", 3.0)

	var grass_dyke := ShaderMaterial.new()
	grass_dyke.shader = GRASS_SHADER
	grass_dyke.set_shader_parameter(&"fps", 7.0)
	grass_dyke.set_shader_parameter(&"grass_top", 260.0)
	grass_dyke.set_shader_parameter(&"sway", 0.8)
	grass_dyke.set_shader_parameter(&"sway_length", 48.0)
	grass_dyke.set_shader_parameter(&"sway_speed", 1.4)
	grass_dyke.set_shader_parameter(&"gust", 1.5)
	grass_dyke.set_shader_parameter(&"gust_width", 280.0)
	grass_dyke.set_shader_parameter(&"gust_speed", 65.0)

	var grass_front := ShaderMaterial.new()
	grass_front.shader = GRASS_SHADER
	grass_front.set_shader_parameter(&"fps", 8.0)
	grass_front.set_shader_parameter(&"grass_top", 310.0)
	grass_front.set_shader_parameter(&"sway", 1.4)
	grass_front.set_shader_parameter(&"sway_length", 34.0)
	grass_front.set_shader_parameter(&"sway_speed", 2.0)
	grass_front.set_shader_parameter(&"gust", 2.5)
	grass_front.set_shader_parameter(&"gust_width", 240.0)
	grass_front.set_shader_parameter(&"gust_speed", 75.0)

	var layers := [
		["01_Bau_troi.png", null],
		["02_May.png", null],
		["03_Mat_troi.png", null],
		["04_Mat_nuoc.png", water_lake],
		["05_Bo_xa.png", null],
		["06_Anh_phan_chieu.png", water_reflect],
		["07_Bo_de_co.png", grass_dyke],
		["08_Duong_mon.png", null],
		["09_Co_tien_canh.png", grass_front],
	]

	for entry: Array in layers:
		var tex_path: String = SCENERY_DIR + String(entry[0])
		if not ResourceLoader.exists(tex_path):
			continue
		var spr := Sprite2D.new()
		spr.centered = false
		spr.texture = load(tex_path)
		spr.material = entry[1]
		_scenery_root.add_child(spr)
		if entry[0] == "02_May.png":
			_clouds_sprite = spr

	# Lớp phủ tối nhẹ giúp chữ tiêu đề và nút nổi bật trên nền hoàng hôn
	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.04, 0.03, 0.08, 0.36)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)


func _layout_scenery() -> void:
	if _scenery_root == null:
		return
	var view_size := size
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		view_size = get_viewport_rect().size
	var scale_factor := maxf(view_size.x / SCENERY_SIZE.x, view_size.y / SCENERY_SIZE.y)
	_scenery_root.scale = Vector2(scale_factor, scale_factor)
	_scenery_root.position = (view_size - SCENERY_SIZE * scale_factor) * 0.5


func _setup_audio() -> void:
	if ResourceLoader.exists(BGM_PATH):
		_music_player = AudioStreamPlayer.new()
		_music_player.name = "MusicPlayer"
		if AudioServer.get_bus_index(&"Music") != -1:
			_music_player.bus = &"Music"
		var bgm := load(BGM_PATH)
		if bgm is AudioStreamWAV:
			var wav := bgm as AudioStreamWAV
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			if wav.loop_end <= 0 and not wav.data.is_empty():
				wav.loop_end = wav.data.size() / 4
		_music_player.stream = bgm
		_music_player.volume_db = -24.0
		_music_player.finished.connect(func() -> void:
			if not _transitioning and is_inside_tree():
				_music_player.play()
		)
		add_child(_music_player)
		_music_player.play()
		create_tween().tween_property(_music_player, "volume_db", -4.0, 0.8)

	if ResourceLoader.exists(AMBIENCE_PATH):
		_ambience_player = AudioStreamPlayer.new()
		_ambience_player.name = "AmbiencePlayer"
		if AudioServer.get_bus_index(&"Ambience") != -1:
			_ambience_player.bus = &"Ambience"
		var amb := load(AMBIENCE_PATH)
		if amb is AudioStreamMP3:
			(amb as AudioStreamMP3).loop = true
		_ambience_player.stream = amb
		_ambience_player.volume_db = -30.0
		add_child(_ambience_player)
		_ambience_player.play()
		create_tween().tween_property(_ambience_player, "volume_db", -14.0, 1.0)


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
