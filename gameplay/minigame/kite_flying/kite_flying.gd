class_name KiteFlyingMinigame
extends MinigameBase
## Mini-game Thả diều bên bờ đê (kết nối từ GDD Bảng 25, 36, 37, 52, 53, 56, 59, 61, 62, 68; GP-TC-15, BAL-TC-09).
##
## Công thức độ căng dây theo gió (Mục 5.5.6):
##   T = c_T * v^2 * (1 - k_tha * r), với c_T = 0.42 N*s^2/m^2, k_tha = 0.6, r in [0, 1]
##   - Gió nền v = 5.0 m/s (T_nền = 10.5 N).
##   - Gió giật 3 giai đoạn: 6.5 m/s (17.7 N) → 8.0 m/s (26.9 N, cần r >= 0.12) → 9.0 m/s (34.0 N, cần r >= 0.44).
##   - Đứt dây khi T > T_max (25 N chuẩn / 22 N thử thách, nới theo F) liên tục > 0.5 s → tái lập <= 2 s (GIỮ thời gian tích lũy).
##   - Chạm đất → tái lập nhẹ, KHÔNG mất thời gian tích lũy.
##   - "Nhờ Na" (Space / X): An báo hướng đợt gió sắp tới 2 s (hồi 15 s).

enum State {
	FLYING,
	SNAP_FEEDBACK,
	GROUND_FEEDBACK,
	WON,
}

const LOGICAL_SIZE := Vector2(640.0, 360.0)
const FONT := preload("res://assets/fonts/vt323_regular.ttf")

## Hằng số vật lý GDD Mục 5.5.6 & Bảng 52–53
const C_T := 0.42
const K_THA := 0.60
const BASE_WIND_SPEED := 5.0
const DEFAULT_TARGET_ALT := 15.0
const DEFAULT_TARGET_TIME := 30.0
const DEFAULT_T_MAX := 25.0
const SNAP_OVER_DURATION := 0.50
const PROGRESS_STEP_TIME := 5.0    # Bảng 59: OnProgress mỗi 5 s tích lũy ở độ cao yêu cầu

## Tham số chế độ Thử thách của Bé Tám (Bảng 68)
const CHALLENGE_TARGET_ALT := 18.0
const CHALLENGE_TARGET_TIME := 40.0
const CHALLENGE_T_MAX := 22.0

const GROUND_Y := 312.0
const MIN_MINH_X := 76.0
const MAX_MINH_X := 530.0
const ALT_TO_PX := 11.2            # 15 unit ~ 168 px trên trời

var state: State = State.FLYING
var is_challenge_mode: bool = false
var target_altitude: float = DEFAULT_TARGET_ALT
var target_hold_time: float = DEFAULT_TARGET_TIME
var base_t_max: float = DEFAULT_T_MAX

var minh_x: float = 200.0
var minh_vx: float = 0.0
var kite_x: float = 290.0
var kite_vx: float = 0.0
var altitude: float = 8.0          # unit (0 = mặt đất, >= 15 = vùng gió ổn định)
var alt_vel: float = 0.0
var kite_tilt: float = 0.15

var release_ratio: float = 0.10    # r in [0, 1]: 0 = cuộn chặt, 1 = thả dài
var wind_speed: float = BASE_WIND_SPEED
var wind_dir: float = 1.0          # +1 = thổi sang phải, -1 = thổi sang trái
var gust_timer: float = 0.0
var gust_active: bool = false
var gust_countdown: float = 4.2
var next_gust_speed: float = 6.5
var next_gust_dir: float = 1.0

var string_tension: float = 10.5
var over_tension_time: float = 0.0
var accumulated_time: float = 0.0
var _progress_bucket: float = 0.0
var used_adaptive_margin: bool = false
var _launched_once: bool = false
var _mouse_release_held: bool = false
var _state_timer: float = 0.0
var _visual_t: float = 0.0
var _wind_streaks: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()

@onready var world_viewport: Node2D = $WorldViewport
@onready var minh_sprite: AnimatedSprite2D = $WorldViewport/MinhSprite
@onready var an_sprite: AnimatedSprite2D = $WorldViewport/AnSprite
@onready var kite_canvas: Node2D = $WorldViewport/KiteCanvas

@onready var time_label: Label = %TimeLabel
@onready var alt_label: Label = %AltLabel
@onready var tension_label: Label = %TensionLabel
@onready var stage_label: Label = %StageLabel
@onready var na_button: Button = %NaButton
@onready var guide_button: Button = %GuideButton
@onready var restart_button: Button = %RestartButton
@onready var pause_button: Button = %PauseButton
@onready var restart_bar: ProgressBar = %RestartBar
@onready var feedback_label: Label = %FeedbackLabel

@onready var guide_overlay: PanelContainer = %GuideOverlay
@onready var guide_start_button: Button = %GuideStartButton
@onready var pause_overlay: PanelContainer = %PauseOverlay
@onready var resume_button: Button = %ResumeButton
@onready var pause_guide_button: Button = %PauseGuideButton
@onready var pause_restart_button: Button = %PauseRestartButton
@onready var pause_exit_button: Button = %PauseExitButton
@onready var win_overlay: PanelContainer = %WinOverlay
@onready var win_summary_label: Label = %WinSummaryLabel
@onready var win_finish_button: Button = %WinFinishButton
@onready var win_replay_button: Button = %WinReplayButton
@onready var restart_fade: ColorRect = %RestartFade

@onready var ambience_player: AudioStreamPlayer = $Audio/AmbiencePlayer
@onready var sfx_na: AudioStreamPlayer = $Audio/SfxNa
@onready var sfx_snap: AudioStreamPlayer = $Audio/SfxSnap
@onready var sfx_win: AudioStreamPlayer = $Audio/SfxWin


func _on_setup(p: Dictionary) -> void:
	minigame_id = "kite_flying"
	minigame_title = "Thả diều bên bờ đê"
	can_call_na = true
	na_duration = 2.0 # Bảng 62: d_Na = 2 s
	na_cooldown = 15.0
	hint_lines = PackedStringArray([
		"Bé Na: Khi gió giật mạnh nhớ GIỮ [Click trái / E / W] để thả dây giảm lực căng nha Minh!",
		"Ông Nội: 'Gặp cơn gió lớn thì nương theo gió mà nhả dây; hết gió lại thu vào cho diều lên cao con ơi.'",
		"Gợi ý trực quan: Đã bật cảnh báo gió giật sớm và vùng giữ dây tối ưu!"
	])

	_rng.randomize()
	is_challenge_mode = bool(p.get("challenge_mode", false))
	if is_challenge_mode:
		target_altitude = float(p.get("target_altitude", CHALLENGE_TARGET_ALT))
		target_hold_time = float(p.get("target_time", CHALLENGE_TARGET_TIME))
		base_t_max = float(p.get("t_max", CHALLENGE_T_MAX))
	else:
		target_altitude = float(p.get("target_altitude", DEFAULT_TARGET_ALT))
		target_hold_time = float(p.get("target_time", DEFAULT_TARGET_TIME))
		base_t_max = float(p.get("t_max", DEFAULT_T_MAX))

	_configure_audio()
	_connect_ui_once()
	accumulated_time = 0.0
	_progress_bucket = 0.0
	used_adaptive_margin = false
	_reset_flight_position(true)

	var show_intro := not bool(p.get("skip_intro", false)) and not GameState.has_flag("minigame.kite_flying.seen_guide")
	if show_intro:
		GameState.set_flag("minigame.kite_flying.seen_guide", true)
		_set_guide_visible(true)
	else:
		_set_guide_visible(false)

	pause_overlay.hide()
	win_overlay.hide()
	restart_fade.color.a = 0.0
	_update_hud()


func _configure_audio() -> void:
	var sfx_bus := &"SFX" if AudioServer.get_bus_index(&"SFX") != -1 else &"Master"
	for player in [sfx_na, sfx_snap, sfx_win]:
		if player:
			player.bus = sfx_bus
	if ambience_player:
		ambience_player.bus = &"Ambience" if AudioServer.get_bus_index(&"Ambience") != -1 else &"Master"
		if ambience_player.stream and "loop" in ambience_player.stream:
			ambience_player.stream.loop = true
		if not ambience_player.playing and not DisplayServer.get_name().begins_with("headless"):
			ambience_player.play()


func _connect_ui_once() -> void:
	if not kite_canvas.draw.is_connected(_draw_scene):
		kite_canvas.draw.connect(_draw_scene)
	if na_button.pressed.is_connected(_on_na_button_pressed):
		return
	na_button.pressed.connect(_on_na_button_pressed)
	guide_button.pressed.connect(request_hint)
	restart_button.pressed.connect(restart)
	pause_button.pressed.connect(_toggle_pause)
	guide_start_button.pressed.connect(func(): _set_guide_visible(false))
	resume_button.pressed.connect(func(): _set_pause_visible(false))
	pause_guide_button.pressed.connect(func():
		_set_pause_visible(false)
		_set_guide_visible(true)
	)
	pause_restart_button.pressed.connect(func():
		_set_pause_visible(false)
		restart()
	)
	pause_exit_button.pressed.connect(_abort_to_map)
	win_finish_button.pressed.connect(_emit_win_result)
	win_replay_button.pressed.connect(func():
		win_overlay.hide()
		restart()
	)


func _reset_flight_position(reset_feedback: bool) -> void:
	state = State.FLYING
	minh_x = 220.0
	minh_vx = 0.0
	kite_x = 300.0
	kite_vx = 0.0
	altitude = 9.0
	alt_vel = 0.8
	kite_tilt = 0.18
	release_ratio = 0.15
	wind_speed = BASE_WIND_SPEED
	wind_dir = 1.0
	gust_active = false
	gust_timer = 0.0
	gust_countdown = 3.8
	_schedule_next_gust()
	over_tension_time = 0.0
	_launched_once = false
	_mouse_release_held = false
	string_tension = compute_tension(wind_speed, release_ratio)
	if reset_feedback:
		_set_feedback("Bé Na: Chạy lấy đà [A/D] cho diều lên trên %.0fm, thấy gió giật thì GIỮ [Click/E/W] thả dây nha!" % target_altitude)


# --- Công thức vật lý & độ căng dây (GDD Mục 5.5.6 & Bảng 52–53) ------------

func get_current_stage() -> int:
	if accumulated_time < target_hold_time * (1.0 / 3.0):
		return 1
	if accumulated_time < target_hold_time * (2.0 / 3.0):
		return 2
	return 3


static func compute_tension(v: float, r: float) -> float:
	return C_T * v * v * (1.0 - K_THA * clampf(r, 0.0, 1.0))


func get_effective_t_max() -> float:
	var eff := get_effective_tolerance(base_t_max)
	# GDD Mục 5.7.3: Chế độ Thử thách không giảm quá ngưỡng an toàn
	if is_challenge_mode:
		eff = maxf(eff, 21.0)
	return eff


func _schedule_next_gust() -> void:
	var stage := get_current_stage()
	next_gust_speed = 6.5 if stage == 1 else (8.0 if stage == 2 else 9.0)
	next_gust_dir = 1.0 if _rng.randf() < 0.72 else -1.0


func step_kite_simulation(delta: float, move_axis: float, releasing_string: bool) -> String:
	if state != State.FLYING:
		return "busy"

	# 1. Điều chỉnh tỉ lệ thả dây r in [0, 1]
	if releasing_string:
		release_ratio = minf(1.0, release_ratio + 0.95 * delta)
	else:
		release_ratio = maxf(0.0, release_ratio - 0.75 * delta)

	# 2. Di chuyển Minh chạy lấy đà dọc bờ đê
	var run_speed := 155.0
	minh_vx = move_toward(minh_vx, move_axis * run_speed, 700.0 * delta)
	minh_x = clampf(minh_x + minh_vx * delta, MIN_MINH_X, MAX_MINH_X)

	# 3. Cập nhật gió nền & đợt gió giật theo 3 giai đoạn (Bảng 52)
	if gust_active:
		gust_timer -= delta
		if gust_timer <= 0.0:
			gust_active = false
			wind_speed = BASE_WIND_SPEED
			gust_countdown = _rng.randf_range(3.2, 4.8)
			_schedule_next_gust()
	else:
		gust_countdown -= delta
		wind_speed = BASE_WIND_SPEED + sin(_visual_t * 2.1) * 0.35
		if gust_countdown <= 0.0:
			gust_active = true
			gust_timer = _rng.randf_range(2.6, 3.6)
			wind_speed = next_gust_speed
			wind_dir = next_gust_dir
			_set_feedback("Bé Na: Gió giật %.1f m/s! Thả bớt dây [Giữ Click/E/W] kẻo căng đứt dây!" % wind_speed)

	# 4. Độ căng dây T = c_T * v^2 * (1 - k_tha * r)
	string_tension = compute_tension(wind_speed, release_ratio)
	var t_max_eff := get_effective_t_max()
	if string_tension > t_max_eff:
		if string_tension > base_t_max and string_tension <= t_max_eff:
			used_adaptive_margin = true
		over_tension_time += delta
		if over_tension_time > SNAP_OVER_DURATION:
			_trigger_snap_fail()
			return "snapped"
	else:
		if string_tension > base_t_max and string_tension <= t_max_eff:
			used_adaptive_margin = true
		over_tension_time = maxf(0.0, over_tension_time - delta * 2.0)

	# 5. Khí động học diều (độ cao & vị trí ngang tắt dần kiểu Box2D Bảng 37)
	var run_lift := absf(minh_vx) * 0.028
	var wind_lift := (wind_speed - 3.6) * 0.62 * (1.0 - release_ratio * 0.35)
	var reel_climb := (0.35 - release_ratio) * 3.0 # Cuộn nhẹ kéo lên, thả quá nhiều (>0.65) làm giảm nâng
	var na_stabilize := 1.4 if na_active_remaining > 0.0 else 0.0
	var gravity_pull := -1.85
	var alt_acc := gravity_pull + run_lift + wind_lift + reel_climb + na_stabilize
	alt_vel = clampf(alt_vel + alt_acc * delta, -4.5, 4.8)
	alt_vel *= exp(-0.30 * delta)
	altitude = clampf(altitude + alt_vel * delta, 0.0, 24.0)

	if altitude >= 6.0:
		_launched_once = true

	var desired_kite_x := clampf(minh_x + wind_dir * (55.0 + release_ratio * 58.0), 80.0, 560.0)
	kite_vx += (desired_kite_x - kite_x) * 4.5 * delta
	kite_vx *= exp(-2.2 * delta)
	kite_x = clampf(kite_x + kite_vx * delta, 50.0, 590.0)
	kite_tilt = lerpf(kite_tilt, wind_dir * 0.25 + sin(_visual_t * 4.0) * 0.08, clampf(delta * 5.0, 0.0, 1.0))

	if _launched_once and altitude <= 0.15:
		_trigger_ground_fail()
		return "grounded"

	# 6. Tích lũy thời gian khi đạt độ cao yêu cầu >= 15 unit (hoặc 18 unit)
	if altitude >= target_altitude:
		accumulated_time += delta
		_progress_bucket += delta
		if _progress_bucket >= PROGRESS_STEP_TIME:
			_progress_bucket -= PROGRESS_STEP_TIME
			report_progress() # Bảng 59: OnProgress mỗi 5 s ở độ cao yêu cầu
		if accumulated_time >= target_hold_time:
			_enter_won_state()
			return "won"

	return "flying"


func _trigger_snap_fail() -> void:
	state = State.SNAP_FEEDBACK
	_state_timer = 0.0
	report_fail()
	_play_sfx(sfx_snap, 0.90)
	if highest_hint_tier == 0 or (fail_count != 3 and fail_count != 6 and fail_count != 9):
		_set_feedback("Phựt! Dây căng vượt %.0f N quá 0,5 s nên đứt mất rồi! (Giữ nguyên %.0fs đã tích lũy)" % [base_t_max, accumulated_time])


func _trigger_ground_fail() -> void:
	state = State.GROUND_FEEDBACK
	_state_timer = 0.0
	report_fail()
	_play_sfx(sfx_snap, 1.15)
	if highest_hint_tier == 0 or (fail_count != 3 and fail_count != 6 and fail_count != 9):
		_set_feedback("Diều chạm đất mất rồi! Chạy lấy đà hoặc thu nhẹ dây lên nha! (Giữ nguyên %.0fs)" % accumulated_time)


func _soft_retry_flight() -> void:
	# Tái lập <= 2 giây, GIỮ NGUYÊN accumulated_time (Luật R2 & GP-TC-15)
	var tw := create_tween()
	tw.tween_property(restart_fade, "color:a", 0.80, 0.18)
	await tw.finished
	if not is_inside_tree():
		return
	_reset_flight_position(false)
	var tw_in := create_tween()
	tw_in.tween_property(restart_fade, "color:a", 0.0, 0.22)
	await tw_in.finished


func _enter_won_state() -> void:
	state = State.WON
	_play_sfx(sfx_win, 1.0)
	var tinh_te := fail_count == 0 and not used_adaptive_margin
	var extra_note := "Mở khóa thành tích: Bậc thầy gió!" if is_challenge_mode else ("Thành tích 'Tinh tế': Đạt (+1 Hạt Gió!)" if tinh_te else "Số lần đứt/rơi: %d (0 lần để đạt Tinh tế)" % fail_count)
	win_summary_label.text = "Cánh diều đã bay cao rực rỡ trên bầu trời hoàng hôn!\nGiữ vững %.0f giây ở độ cao ≥ %.0fm · %s" % [target_hold_time, target_altitude, extra_note]
	win_replay_button.visible = _standalone_mode
	win_finish_button.text = "Thoát [E / A]" if _standalone_mode else "Hoàn thành [E / A]"
	win_overlay.show()
	win_finish_button.grab_focus()


func _emit_win_result() -> void:
	var tinh_te := fail_count == 0 and not used_adaptive_margin
	finish({
		"success": true,
		"score": maxi(60, 100 - fail_count * 10),
		"wind_seeds": 0 if is_challenge_mode else 1,
		"flawless": tinh_te and not is_challenge_mode,
		"challenge_mode": is_challenge_mode,
		"achievement": "Bậc thầy gió" if is_challenge_mode else "",
		"fail_count": fail_count,
	})
	if _standalone_mode:
		get_tree().quit()


func _abort_to_map() -> void:
	_set_pause_visible(false)
	if _standalone_mode:
		restart()
	else:
		finish({"success": false, "aborted": true, "fail_count": fail_count})


# --- Vòng lặp & Điều khiển song song (Chuột/Phím + Tay cầm) ----------------

func _should_accumulate_stuck_time() -> bool:
	return not pause_overlay.visible and state == State.FLYING


func _on_minigame_process(delta: float) -> void:
	_visual_t += delta
	_fit_world_viewport()
	_update_wind_streaks(delta)

	if pause_overlay.visible or is_paused_for_guide:
		kite_canvas.queue_redraw()
		return

	restart_bar.visible = restart_hold_progress > 0.02
	restart_bar.value = (restart_hold_progress / RESTART_HOLD_TIME) * 100.0

	if state == State.FLYING:
		var move_axis := Input.get_axis(&"move_left", &"move_right")
		var releasing := _mouse_release_held or Input.is_action_pressed(&"interact") or Input.is_action_pressed(&"move_up") or Input.is_action_pressed(&"ui_accept")
		if Input.is_action_pressed(&"move_down"):
			releasing = false
			release_ratio = maxf(0.0, release_ratio - 0.65 * delta)
		step_kite_simulation(delta, move_axis, releasing)
		_update_character_sprites(delta)
	elif state == State.SNAP_FEEDBACK or state == State.GROUND_FEEDBACK:
		_state_timer += delta
		if _state_timer >= 0.85:
			state = State.WON
			_soft_retry_flight()

	_update_hud()
	kite_canvas.queue_redraw()


func _update_character_sprites(delta: float) -> void:
	if minh_sprite:
		minh_sprite.position = Vector2(minh_x, GROUND_Y - 58.0)
		if absf(minh_vx) > 12.0:
			minh_sprite.flip_h = minh_vx < 0.0
			if minh_sprite.animation != &"Run":
				minh_sprite.play(&"Run")
		else:
			minh_sprite.flip_h = kite_x < minh_x
			if minh_sprite.animation != &"Idle":
				minh_sprite.play(&"Idle")
	if an_sprite:
		var target_an_x := clampf(minh_x - 38.0, 46.0, 560.0)
		var dx := target_an_x - an_sprite.position.x
		an_sprite.position.x = move_toward(an_sprite.position.x, target_an_x, 145.0 * delta)
		an_sprite.position.y = GROUND_Y - 57.0
		if absf(dx) > 6.0:
			an_sprite.flip_h = dx < 0.0
			if an_sprite.animation != &"Walk":
				an_sprite.play(&"Walk")
		else:
			an_sprite.flip_h = kite_x < an_sprite.position.x
			if an_sprite.animation != &"Idle":
				an_sprite.play(&"Idle")


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			_mouse_release_held = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		if win_overlay.visible:
			return
		if is_paused_for_guide:
			_set_guide_visible(false)
		else:
			_toggle_pause()
		return

	if is_paused_for_guide:
		var clicked_guide := event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
		if clicked_guide or event.is_action_pressed(&"interact") or event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"show_hint") or event.is_action_pressed(&"cancel"):
			get_viewport().set_input_as_handled()
			_set_guide_visible(false)
		return

	if pause_overlay.visible:
		if event.is_action_pressed(&"cancel"):
			get_viewport().set_input_as_handled()
			_set_pause_visible(false)
		return

	if state == State.WON and win_overlay.visible:
		if event.is_action_pressed(&"interact") or event.is_action_pressed(&"ui_accept"):
			get_viewport().set_input_as_handled()
			_emit_win_result()
		return

	super._unhandled_input(event)
	if get_viewport().is_input_handled():
		return

	if state == State.FLYING and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_mouse_release_held = mb.pressed
			get_viewport().set_input_as_handled()


func _fit_world_viewport() -> void:
	var s: float = minf(size.x / LOGICAL_SIZE.x, size.y / LOGICAL_SIZE.y)
	world_viewport.scale = Vector2(s, s)
	world_viewport.position = (size - LOGICAL_SIZE * s) * 0.5


func _on_na_help() -> void:
	_play_sfx(sfx_na, 1.05)
	var dir_txt := "sang PHẢI" if next_gust_dir > 0.0 else "sang TRÁI"
	_set_feedback("Bé Na: Cẩn thận! Sắp có đợt gió %.1f m/s thổi %s tới rồi đó Minh!" % [next_gust_speed, dir_txt])
	_update_hud()


func _on_na_help_ended() -> void:
	_update_hud()


func _on_na_button_pressed() -> void:
	if not is_paused_for_guide and not pause_overlay.visible and not win_overlay.visible:
		call_na()


func _on_hint_triggered(tier: int, _speaker: String, text: String) -> void:
	_set_feedback(text)
	if tier >= 3:
		_update_hud()


func _on_request_hint() -> void:
	if win_overlay.visible or pause_overlay.visible:
		return
	_set_guide_visible(not guide_overlay.visible)


func _on_restart() -> void:
	var tw := create_tween()
	tw.tween_property(restart_fade, "color:a", 1.0, 0.15)
	await tw.finished
	fail_count = 0
	stuck_seconds = 0.0
	_f_reduction = 0.0
	highest_hint_tier = 0
	visual_aid_enabled = false
	na_active_remaining = 0.0
	na_cooldown_remaining = 0.0
	accumulated_time = 0.0
	_progress_bucket = 0.0
	used_adaptive_margin = false
	win_overlay.hide()
	_reset_flight_position(true)
	var tw_in := create_tween()
	tw_in.tween_property(restart_fade, "color:a", 0.0, 0.15)
	await tw_in.finished


func _set_guide_visible(show_guide: bool) -> void:
	is_paused_for_guide = show_guide
	guide_overlay.visible = show_guide
	if show_guide:
		guide_start_button.grab_focus()


func _set_pause_visible(show_pause: bool) -> void:
	pause_overlay.visible = show_pause
	if show_pause:
		resume_button.grab_focus()


func _toggle_pause() -> void:
	_set_pause_visible(not pause_overlay.visible)


func _set_feedback(msg: String) -> void:
	feedback_label.text = msg


func _update_hud() -> void:
	time_label.text = "Giữ ổn định: %.1f / %.0fs" % [accumulated_time, target_hold_time]
	var alt_ok := altitude >= target_altitude
	alt_label.text = "Độ cao: %.1fm / %.0fm %s" % [altitude, target_altitude, "(Đạt!)" if alt_ok else "(Bay lên!)"]
	alt_label.add_theme_color_override(&"font_color", Color(0.56, 0.96, 0.58) if alt_ok else Color(1.0, 0.88, 0.46))

	var t_eff := get_effective_t_max()
	tension_label.text = "Căng dây: %.1f N / %.0f N · Thả dây: %d%%" % [string_tension, t_eff, int(roundf(release_ratio * 100.0))]
	if string_tension > t_eff:
		tension_label.add_theme_color_override(&"font_color", Color(1.0, 0.42, 0.36))
	elif string_tension > t_eff * 0.82:
		tension_label.add_theme_color_override(&"font_color", Color(1.0, 0.78, 0.36))
	else:
		tension_label.add_theme_color_override(&"font_color", Color(0.76, 0.94, 1.0))

	var st := get_current_stage()
	var mode_tag := " [Thử thách]" if is_challenge_mode else ""
	stage_label.text = "Giai đoạn %d/3%s · Gió: %.1f m/s" % [st, mode_tag, wind_speed]

	if na_active_remaining > 0.0:
		na_button.text = "Na đang báo gió (%.0fs)" % ceilf(na_active_remaining)
		na_button.disabled = true
	elif na_cooldown_remaining > 0.0:
		na_button.text = "Nhờ Na (%.0fs)" % ceilf(na_cooldown_remaining)
		na_button.disabled = true
	else:
		na_button.text = "[Space / X] Nhờ Na"
		na_button.disabled = false


func _play_sfx(player: AudioStreamPlayer, pitch: float = 1.0) -> void:
	if player and player.stream and not DisplayServer.get_name().begins_with("headless"):
		player.pitch_scale = pitch
		player.play()


func _update_wind_streaks(delta: float) -> void:
	if _rng.randf() < delta * (2.5 + wind_speed * 1.1):
		_wind_streaks.append({
			"pos": Vector2(0.0 if wind_dir > 0.0 else 640.0, _rng.randf_range(38.0, 260.0)),
			"vx": wind_dir * (80.0 + wind_speed * 24.0),
			"life": 0.0,
			"max": 0.9,
		})
	for ws in _wind_streaks:
		ws["life"] = float(ws["life"]) + delta
		var p: Vector2 = ws["pos"]
		p.x += float(ws["vx"]) * delta
		ws["pos"] = p
	_wind_streaks = _wind_streaks.filter(func(ws: Dictionary) -> bool: return float(ws["life"]) < float(ws["max"]))


# --- Vẽ dây diều, cánh diều, thước độ cao & mũi tên gió (640x360) -----------

func _draw_scene() -> void:
	var c := kite_canvas

	# Vệt gió trên bầu trời hoàng hôn
	for ws in _wind_streaks:
		var al := (0.35 + (wind_speed - 5.0) * 0.08) * (1.0 - float(ws["life"]) / float(ws["max"]))
		var p: Vector2 = ws["pos"]
		c.draw_line(p, p + Vector2(wind_dir * 26.0, 0.0), Color(1.0, 0.96, 0.86, clampf(al, 0.1, 0.75)), 2.0)

	# Đường vạch độ cao mục tiêu (15 m / 18 m)
	var target_y := GROUND_Y - target_altitude * ALT_TO_PX
	for dx in range(60, 560, 18):
		c.draw_line(Vector2(dx, target_y), Vector2(dx + 10, target_y), Color(0.58, 0.98, 0.68, 0.55), 1.5)
	c.draw_string(FONT, Vector2(64, target_y - 4), "Độ cao mục tiêu %.0fm" % target_altitude, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.75, 1.0, 0.80))

	# Dây diều cong theo độ chùng (release_ratio) & căng (string_tension)
	var hand_pos := Vector2(minh_x + (8.0 if kite_x >= minh_x else -8.0), GROUND_Y - 46.0)
	var kite_y := clampf(GROUND_Y - altitude * ALT_TO_PX, 34.0, GROUND_Y - 12.0)
	var kite_p := Vector2(kite_x, kite_y)
	var sag := (1.0 - clampf(string_tension / get_effective_t_max(), 0.0, 1.0)) * 28.0 + release_ratio * 18.0
	var string_col := Color(1.0, 0.34, 0.28) if string_tension > get_effective_t_max() else (Color(1.0, 0.82, 0.36) if string_tension > get_effective_t_max() * 0.80 else Color(0.98, 0.96, 0.88))

	var prev := hand_pos
	for si in range(1, 9):
		var t := float(si) / 8.0
		var pt := hand_pos.lerp(kite_p, t)
		pt.y += sin(t * PI) * sag
		c.draw_line(prev, pt, string_col, 2.0)
		prev = pt

	# Vẽ cánh diều rực rỡ
	_draw_kite_at(c, kite_p, kite_tilt)

	# Mũi tên báo hướng đợt gió sắp tới (khi Nhờ Na đang bật hoặc gợi ý Cấp 3)
	if na_active_remaining > 0.0 or visual_aid_enabled or gust_active:
		var arrow_col := Color(0.45, 0.98, 0.72) if na_active_remaining > 0.0 else (Color(1.0, 0.65, 0.28) if gust_active else Color(0.75, 0.92, 1.0))
		var ac := Vector2(548, 86)
		c.draw_circle(ac, 24.0, Color(0.08, 0.08, 0.14, 0.76))
		var dx := next_gust_dir * 16.0 if na_active_remaining > 0.0 else wind_dir * 16.0
		c.draw_line(ac - Vector2(dx, 0), ac + Vector2(dx, 0), arrow_col, 3.5)
		c.draw_circle(ac + Vector2(dx, 0), 4.5, arrow_col)
		var lbl := "Gió sắp tới!" if na_active_remaining > 0.0 else ("GIÓ GIẬT!" if gust_active else "Hướng gió")
		c.draw_string(FONT, Vector2(514, 124), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, arrow_col)

	# Thước độ căng dây ở mép phải
	_draw_tension_bar(c)


func _draw_kite_at(c: CanvasItem, center: Vector2, rot: float) -> void:
	var r := 15.0
	var top := center + Vector2(0, -r).rotated(rot)
	var right := center + Vector2(r * 0.85, 0).rotated(rot)
	var bottom := center + Vector2(0, r * 1.15).rotated(rot)
	var left := center + Vector2(-r * 0.85, 0).rotated(rot)
	c.draw_colored_polygon(PackedVector2Array([top, right, bottom, left]), Color(0.96, 0.34, 0.26))
	c.draw_colored_polygon(PackedVector2Array([top, right, center]), Color(0.98, 0.82, 0.28))
	c.draw_colored_polygon(PackedVector2Array([bottom, left, center]), Color(0.98, 0.82, 0.28))
	c.draw_line(top, bottom, Color(0.38, 0.24, 0.14), 1.8)
	c.draw_line(left, right, Color(0.38, 0.24, 0.14), 1.8)
	var tp_prev := bottom
	for ti in range(1, 6):
		var tp := bottom + Vector2(-wind_dir * ti * 5.0, ti * 6.5 + sin(_visual_t * 7.0 + ti) * 3.0)
		c.draw_line(tp_prev, tp, Color(0.98, 0.60, 0.42), 2.0)
		tp_prev = tp


func _draw_tension_bar(c: CanvasItem) -> void:
	var gx := 586.0
	var gy := 142.0
	var gw := 22.0
	var gh := 142.0
	var max_disp := 36.0
	var t_eff := get_effective_t_max()
	c.draw_rect(Rect2(gx - 4, gy - 4, gw + 8, gh + 8), Color(0.08, 0.08, 0.12, 0.86))
	var y_from_t := func(tv: float) -> float:
		return gy + gh * (1.0 - clampf(tv / max_disp, 0.0, 1.0))

	var y_max: float = y_from_t.call(t_eff)
	c.draw_rect(Rect2(gx, gy, gw, y_max - gy), Color(0.86, 0.22, 0.20, 0.85))
	c.draw_rect(Rect2(gx, y_max, gw, (gy + gh) - y_max), Color(0.28, 0.78, 0.42, 0.82))
	var cur_y: float = y_from_t.call(string_tension)
	c.draw_rect(Rect2(gx - 4, cur_y - 2.5, gw + 8, 5), Color(1, 1, 1))
	c.draw_string(FONT, Vector2(gx - 30, y_max + 4), "%.0fN" % t_eff, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.8, 0.8))
