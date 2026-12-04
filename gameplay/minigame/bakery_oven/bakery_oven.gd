class_name BakeryOvenMinigame
extends MinigameBase
## Mini-game 2.2: Trông lò bánh của bà Sáu (GDD Bảng 16, 36, 43, 56, 59, 61, 63; GP-TC-07, BAL-TC-08).
##
## Phương trình nhiệt độ lò (Mục 5.5.4):
##   dT/dt = k_cui * u_cui(t - tau1) - k_gio * u_gio(t - tau2) - lambda * (T - T_env) + d_gio(t)
##   - T_0 = 180°C, T_env = 30°C, lambda = 0.02 s^-1
##   - Trễ thêm củi tau1 = 1.5 s; mỗi khúc củi +30°C trải trong 4.0 s (+7.5°C/s)
##   - Trễ cửa gió tau2 = 1.0 s; mở cửa gió tối đa làm lạnh -4.0°C/s
##   - Nhiễu gió d_gio(t) chu kỳ 10 s: Giai đoạn 1 (0°C/s), Giai đoạn 2 (1.0°C/s), Giai đoạn 3 (2.0°C/s)
##   - Vùng tối ưu [160; 200]°C · Vùng cho phép [140; 220]°C · Quá ngưỡng liên tục > 8.0 s (nới theo F) → làm lại <= 2 s.

enum State {
	PLAYING,
	FAIL_FEEDBACK,
	WON,
}

const LOGICAL_SIZE := Vector2(640.0, 360.0)
const FONT := preload("res://assets/fonts/vt323_regular.ttf")
const BANH_ICON := preload("res://assets/items/banh_tet.png")

## Hằng số vật lý theo GDD Mục 5.5.4 & Bảng 43
const DEFAULT_BAKE_DURATION := 120.0
const INIT_TEMP := 180.0
const ENV_TEMP := 30.0
const COOL_LAMBDA := 0.02
const WOOD_DELAY := 1.5
const WOOD_BURN_DURATION := 4.0
const WOOD_HEAT_RATE := 7.5        # +30°C trải trong 4 s
const VENT_DELAY := 1.0
const VENT_MAX_COOL := 4.0         # -4.0°C/s khi mở 100%
const OPTIMAL_MIN := 160.0
const OPTIMAL_MAX := 200.0
const ALLOWED_MIN := 140.0
const ALLOWED_MAX := 220.0
const BASE_OUT_TOLERANCE := 8.0    # tau_0 = 8 s
const WIND_PERIOD := 10.0
const PROGRESS_INTERVAL := 20.0    # Bảng 59: OnProgress mỗi 20 s trong vùng tối ưu
const MAX_QUEUED_LOGS := 4
const WOOD_COOLDOWN := 0.45

## Vùng tương tác trong tọa độ logic 640x360
const WOOD_PILE_RECT := Rect2(56.0, 232.0, 118.0, 86.0)
const VENT_CONTROL_RECT := Rect2(382.0, 224.0, 96.0, 62.0)
const THERMO_BAR_RECT := Rect2(552.0, 72.0, 32.0, 206.0)
const THERMO_MIN := 80.0
const THERMO_MAX := 260.0

var state: State = State.PLAYING
var bake_duration: float = DEFAULT_BAKE_DURATION
var elapsed_bake: float = 0.0
var sim_time: float = 0.0
var temperature: float = INIT_TEMP

var vent_target: float = 0.0       # [0.0 .. 1.0] người chơi chỉnh
var vent_effective: float = 0.0    # [0.0 .. 1.0] sau trễ tau2 = 1.0 s
var _vent_history: Array[Dictionary] = []
var _wood_pulses: Array[Dictionary] = []  # {start_t, end_t}
var _wood_cooldown_timer: float = 0.0

var out_of_bounds_time: float = 0.0
var optimal_time: float = 0.0
var _progress_bucket_time: float = 0.0
var current_wind: float = 0.0
var used_adaptive_margin: bool = false
var _fail_reason: String = ""
var _state_timer: float = 0.0
var _visual_t: float = 0.0
var _dragging_vent: bool = false

## Hiệu ứng pixel trong bếp
var _flying_logs: Array[Dictionary] = []
var _steam_puffs: Array[Dictionary] = []
var _sparks: Array[Dictionary] = []
var _wind_streaks: Array[Dictionary] = []
var _steam_timer: float = 0.0
var _spark_timer: float = 0.0
var _wind_streak_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

@onready var world_viewport: Node2D = $WorldViewport
@onready var scene_canvas: Node2D = $WorldViewport/SceneCanvas

@onready var timer_label: Label = %TimerLabel
@onready var temp_label: Label = %TempLabel
@onready var stage_label: Label = %StageLabel
@onready var optimal_label: Label = %OptimalLabel
@onready var add_wood_button: Button = %AddWoodButton
@onready var vent_slider: HSlider = %VentSlider
@onready var vent_value_label: Label = %VentValueLabel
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

@onready var sfx_wood: AudioStreamPlayer = $Audio/SfxWood
@onready var sfx_vent: AudioStreamPlayer = $Audio/SfxVent
@onready var sfx_warn: AudioStreamPlayer = $Audio/SfxWarn
@onready var sfx_win: AudioStreamPlayer = $Audio/SfxWin
@onready var ambience_player: AudioStreamPlayer = $Audio/AmbiencePlayer


func _on_setup(p: Dictionary) -> void:
	minigame_id = "bakery_oven"
	minigame_title = "Trông lò bánh của bà Sáu"
	can_call_na = false # GDD Bảng 16 & Luật R5
	hint_lines = PackedStringArray([
		"Bé Na: Củi bỏ vào phải mất 1,5 giây mới bốc lửa, đừng bỏ dồn dập quá kẻo quá nhiệt nha!",
		"Ông Nội: 'Lửa riu riu bánh mới dẻo thơm; hễ thấy gió ngoài cửa thổi mạnh thì chỉnh cửa gió sớm một nhịp con ơi.'",
		"Gợi ý trực quan: Đã bật vạch dự báo xu hướng nhiệt độ 3 giây tới trên cột nhiệt kế!"
	])

	_rng.randomize()
	bake_duration = maxf(20.0, float(p.get("duration", DEFAULT_BAKE_DURATION)))
	_configure_audio()
	_connect_ui_once()
	_reset_batch_state()

	var show_intro := not bool(p.get("skip_intro", false)) and not GameState.has_flag("minigame.bakery_oven.seen_guide")
	if show_intro:
		GameState.set_flag("minigame.bakery_oven.seen_guide", true)
		_set_guide_visible(true)
	else:
		_set_guide_visible(false)

	pause_overlay.hide()
	win_overlay.hide()
	restart_fade.color.a = 0.0
	_update_hud()


func _configure_audio() -> void:
	var sfx_bus := &"SFX" if AudioServer.get_bus_index(&"SFX") != -1 else &"Master"
	for player in [sfx_wood, sfx_vent, sfx_warn, sfx_win]:
		if player:
			player.bus = sfx_bus
	if ambience_player:
		ambience_player.bus = &"Ambience" if AudioServer.get_bus_index(&"Ambience") != -1 else &"Master"
		if ambience_player.stream and "loop" in ambience_player.stream:
			ambience_player.stream.loop = true
		if not ambience_player.playing and not DisplayServer.get_name().begins_with("headless"):
			ambience_player.play()


func _connect_ui_once() -> void:
	if not scene_canvas.draw.is_connected(_draw_scene):
		scene_canvas.draw.connect(_draw_scene)
	if add_wood_button.pressed.is_connected(_on_add_wood_pressed):
		return
	add_wood_button.pressed.connect(_on_add_wood_pressed)
	vent_slider.value_changed.connect(_on_vent_slider_changed)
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


func _reset_batch_state() -> void:
	state = State.PLAYING
	elapsed_bake = 0.0
	sim_time = 0.0
	temperature = INIT_TEMP
	vent_target = 0.0
	vent_effective = 0.0
	_vent_history.clear()
	_vent_history.append({"t": 0.0, "v": 0.0})
	_wood_pulses.clear()
	_wood_cooldown_timer = 0.0
	out_of_bounds_time = 0.0
	optimal_time = 0.0
	_progress_bucket_time = 0.0
	current_wind = 0.0
	used_adaptive_margin = false
	_fail_reason = ""
	_state_timer = 0.0
	_flying_logs.clear()
	_steam_puffs.clear()
	_sparks.clear()
	_wind_streaks.clear()
	if is_node_ready():
		vent_slider.set_value_no_signal(0.0)
	_set_feedback("Bà Sáu: Giữ lửa lò trong vùng xanh [160°C – 200°C] tới khi bánh chín nha con!")
	_update_hud()


# --- Logic mô phỏng nhiệt độ (GDD Mục 5.5.4 & Bảng 43) ----------------------

func get_current_stage() -> int:
	var ratio := elapsed_bake / maxf(bake_duration, 1.0)
	if ratio < 1.0 / 3.0:
		return 1
	if ratio < 2.0 / 3.0:
		return 2
	return 3


func get_wind_amplitude(stage: int) -> float:
	match stage:
		1: return 0.0
		2: return 1.0
		_: return 2.0


func compute_wind_disturbance(t: float, stage: int) -> float:
	var amp := get_wind_amplitude(stage)
	if amp <= 0.0:
		return 0.0
	return amp * sin(TAU * t / WIND_PERIOD)


func get_effective_out_tolerance() -> float:
	return get_effective_tolerance(BASE_OUT_TOLERANCE)


func add_wood_log(bypass_cooldown: bool = false) -> bool:
	if state != State.PLAYING:
		return false
	if not bypass_cooldown and _wood_cooldown_timer > 0.0:
		return false
	# Đếm số khúc củi chưa cháy hết
	var active_count := 0
	for pulse in _wood_pulses:
		if float(pulse["end_t"]) > sim_time:
			active_count += 1
	if active_count >= MAX_QUEUED_LOGS:
		_set_feedback("Lò đang đầy củi rồi, đợi lửa cháy bớt đã Minh ơi!")
		return false

	var start_t := sim_time + WOOD_DELAY
	_wood_pulses.append({"start_t": start_t, "end_t": start_t + WOOD_BURN_DURATION})
	_wood_cooldown_timer = WOOD_COOLDOWN
	_flying_logs.append({"t": 0.0, "dur": 0.36})
	_play_sfx(sfx_wood, _rng.randf_range(0.95, 1.06))
	return true


func set_vent_opening(value: float) -> void:
	var clamped := clampf(value, 0.0, 1.0)
	if is_equal_approx(clamped, vent_target):
		return
	vent_target = clamped
	_vent_history.append({"t": sim_time, "v": vent_target})
	# Giới hạn kích thước lịch sử
	while _vent_history.size() > 64 and float(_vent_history[1]["t"]) < sim_time - VENT_DELAY - 1.0:
		_vent_history.pop_front()
	if is_node_ready():
		vent_slider.set_value_no_signal(vent_target * 100.0)


func _sample_delayed_vent(t_query: float) -> float:
	var target_t := t_query - VENT_DELAY
	var val := 0.0
	for entry in _vent_history:
		if float(entry["t"]) <= target_t:
			val = float(entry["v"])
		else:
			break
	return val


func _compute_wood_heat(t_query: float) -> float:
	var total := 0.0
	for pulse in _wood_pulses:
		if t_query >= float(pulse["start_t"]) and t_query <= float(pulse["end_t"]):
			total += WOOD_HEAT_RATE
	return total


func step_simulation(delta: float) -> void:
	if state != State.PLAYING:
		return

	var prev_temp := temperature
	sim_time += delta
	elapsed_bake = minf(bake_duration, elapsed_bake + delta)
	_wood_cooldown_timer = maxf(0.0, _wood_cooldown_timer - delta)

	# Dọn các thanh củi đã cháy hết
	while not _wood_pulses.is_empty() and float(_wood_pulses[0]["end_t"]) < sim_time - 0.5:
		_wood_pulses.pop_front()

	var stage := get_current_stage()
	current_wind = compute_wind_disturbance(elapsed_bake, stage)
	vent_effective = _sample_delayed_vent(sim_time)

	var wood_heat := _compute_wood_heat(sim_time)
	var vent_cool := VENT_MAX_COOL * vent_effective
	var ambient_cool := COOL_LAMBDA * (temperature - ENV_TEMP)
	var dT_dt := wood_heat - vent_cool - ambient_cool + current_wind
	temperature = clampf(temperature + dT_dt * delta, ENV_TEMP, 280.0)

	# Kiểm tra vùng tối ưu [160; 200] & tiến triển OnProgress (Bảng 59)
	if temperature >= OPTIMAL_MIN and temperature <= OPTIMAL_MAX:
		optimal_time += delta
		_progress_bucket_time += delta
		if _progress_bucket_time >= PROGRESS_INTERVAL:
			_progress_bucket_time -= PROGRESS_INTERVAL
			report_progress()

	# Kiểm tra vùng cho phép [140; 220]
	if temperature < ALLOWED_MIN or temperature > ALLOWED_MAX:
		var was_in := out_of_bounds_time <= 0.0
		out_of_bounds_time += delta
		if was_in:
			_play_sfx(sfx_warn, 0.95)
			if temperature > ALLOWED_MAX:
				_set_feedback("Coi chừng! Nhiệt độ cao quá 220°C rồi, kéo mở cửa gió mau!")
			else:
				_set_feedback("Lò nguội dưới 140°C rồi, bỏ thêm củi và đóng cửa gió lại!")
		var eff_tol := get_effective_out_tolerance()
		if out_of_bounds_time > BASE_OUT_TOLERANCE:
			used_adaptive_margin = true
		if out_of_bounds_time >= eff_tol:
			_trigger_batch_fail(temperature > ALLOWED_MAX)
			return
	else:
		if out_of_bounds_time > 0.0 and prev_temp != temperature:
			_set_feedback("Tốt lắm! Nhiệt độ lò đã trở lại vùng an toàn.")
		out_of_bounds_time = 0.0

	if elapsed_bake >= bake_duration:
		_enter_won_state()


func predict_temperature(lookahead_sec: float = 3.0) -> float:
	var t_sim := temperature
	var dt := 0.25
	var steps := int(lookahead_sec / dt)
	var stage := get_current_stage()
	for i in steps:
		var q_t := sim_time + (i + 1) * dt
		var q_bake := minf(bake_duration, elapsed_bake + (i + 1) * dt)
		var wh := _compute_wood_heat(q_t)
		var vc := VENT_MAX_COOL * _sample_delayed_vent(q_t)
		var w := compute_wind_disturbance(q_bake, stage)
		var dT := wh - vc - COOL_LAMBDA * (t_sim - ENV_TEMP) + w
		t_sim = clampf(t_sim + dT * dt, ENV_TEMP, 280.0)
	return t_sim


func _trigger_batch_fail(overheated: bool) -> void:
	state = State.FAIL_FEEDBACK
	_state_timer = 0.0
	_fail_reason = "Bánh bị khét vì lửa quá gắt!" if overheated else "Lò nguội quá lâu nên bánh chưa chín đều!"
	report_fail()
	_play_sfx(sfx_warn, 0.72)
	if highest_hint_tier == 0 or (fail_count != 3 and fail_count != 6 and fail_count != 9):
		_set_feedback("%s Mình làm lại mẻ mới nha!" % _fail_reason)


func _soft_retry_batch() -> void:
	# Tái lập <= 2 giây (Luật R2 & GP-TC-07): giữ nguyên N_fail và gợi ý F
	var tw := create_tween()
	tw.tween_property(restart_fade, "color:a", 0.85, 0.22)
	await tw.finished
	if not is_inside_tree():
		return
	_reset_batch_state()
	var tw_in := create_tween()
	tw_in.tween_property(restart_fade, "color:a", 0.0, 0.25)
	await tw_in.finished


func _enter_won_state() -> void:
	state = State.WON
	_play_sfx(sfx_win, 1.0)
	var ratio := optimal_time / maxf(bake_duration, 1.0)
	var tinh_te := ratio >= 0.80 and not used_adaptive_margin
	var badge := "Đạt chuẩn 'Tinh tế' (≥ 80%% tối ưu)" if tinh_te else "Tỉ lệ giữ nhiệt tối ưu: %d%%" % int(roundf(ratio * 100.0))
	win_summary_label.text = "Mẻ bánh tét của Bà Sáu đã chín dẻo thơm!\nNhận được: Bánh tét quà quê & 5 Hạt Gió\n%s" % badge
	win_replay_button.visible = _standalone_mode
	win_finish_button.text = "Thoát [E / A]" if _standalone_mode else "Hoàn thành [E / A]"
	win_overlay.show()
	win_finish_button.grab_focus()


func _emit_win_result() -> void:
	var ratio := optimal_time / maxf(bake_duration, 1.0)
	var tinh_te := ratio >= 0.80 and not used_adaptive_margin
	# GDD Bảng 43 & 63: Trông lò bánh thưởng cố định bánh tét và 5 Hạt Gió
	finish({
		"success": true,
		"score": int(roundf(ratio * 100.0)),
		"item_id": "banh_tet",
		"amount": 1,
		"wind_seeds": 5,
		"flawless": false,
		"tinh_te": tinh_te,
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
	return not pause_overlay.visible and state == State.PLAYING


func _on_minigame_process(delta: float) -> void:
	_visual_t += delta
	_fit_world_viewport()
	_update_particles(delta)

	if pause_overlay.visible or is_paused_for_guide:
		scene_canvas.queue_redraw()
		return

	restart_bar.visible = restart_hold_progress > 0.02
	restart_bar.value = (restart_hold_progress / RESTART_HOLD_TIME) * 100.0

	if state == State.PLAYING:
		# Chỉnh cửa gió liên tục bằng A/D, mũi tên hoặc Analog trái tay cầm
		var axis_x := Input.get_axis(&"move_left", &"move_right")
		if absf(axis_x) > 0.12:
			set_vent_opening(vent_target + axis_x * 0.70 * delta)
		step_simulation(delta)
	elif state == State.FAIL_FEEDBACK:
		_state_timer += delta
		if _state_timer >= 0.85:
			state = State.WON # Tạm khoá tránh gọi lặp trong khi await fade
			_soft_retry_batch()

	_update_hud()
	scene_canvas.queue_redraw()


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

	if state != State.PLAYING:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var lp := _screen_to_logical(mb.position)
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if WOOD_PILE_RECT.has_point(lp):
					add_wood_log()
					get_viewport().set_input_as_handled()
				elif VENT_CONTROL_RECT.has_point(lp):
					_dragging_vent = true
					_apply_vent_from_logical_x(lp.x)
					_play_sfx(sfx_vent, 1.0)
					get_viewport().set_input_as_handled()
			else:
				_dragging_vent = false
		return

	if event is InputEventMouseMotion and _dragging_vent:
		var lp := _screen_to_logical((event as InputEventMouseMotion).position)
		_apply_vent_from_logical_x(lp.x)
		return

	if event.is_action_pressed(&"interact") or event.is_action_pressed(&"move_up") or event.is_action_pressed(&"ui_accept"):
		add_wood_log()
		get_viewport().set_input_as_handled()


func _apply_vent_from_logical_x(lx: float) -> void:
	var t := clampf((lx - (VENT_CONTROL_RECT.position.x + 12.0)) / (VENT_CONTROL_RECT.size.x - 24.0), 0.0, 1.0)
	set_vent_opening(t)


func _screen_to_logical(screen_pos: Vector2) -> Vector2:
	var s: float = world_viewport.scale.x if world_viewport.scale.x > 0.0 else 3.0
	return (screen_pos - world_viewport.position) / s


func _fit_world_viewport() -> void:
	var s: float = minf(size.x / LOGICAL_SIZE.x, size.y / LOGICAL_SIZE.y)
	world_viewport.scale = Vector2(s, s)
	world_viewport.position = (size - LOGICAL_SIZE * s) * 0.5


func _on_add_wood_pressed() -> void:
	if not is_paused_for_guide and not pause_overlay.visible:
		add_wood_log()


func _on_vent_slider_changed(val: float) -> void:
	set_vent_opening(val / 100.0)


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
	win_overlay.hide()
	_reset_batch_state()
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
	var rem := maxf(0.0, bake_duration - elapsed_bake)
	var mins := int(rem) / 60
	var secs := int(rem) % 60
	timer_label.text = "Còn lại: %02d:%02d" % [mins, secs]

	var zone_tag := "Tối ưu" if (temperature >= OPTIMAL_MIN and temperature <= OPTIMAL_MAX) else ("Cho phép" if (temperature >= ALLOWED_MIN and temperature <= ALLOWED_MAX) else ("QUÁ NÓNG!" if temperature > ALLOWED_MAX else "QUÁ NGUỘI!"))
	temp_label.text = "Nhiệt độ: %d°C (%s)" % [int(roundf(temperature)), zone_tag]
	if temperature > ALLOWED_MAX or temperature < ALLOWED_MIN:
		temp_label.add_theme_color_override(&"font_color", Color(1.0, 0.45, 0.38))
	elif temperature >= OPTIMAL_MIN and temperature <= OPTIMAL_MAX:
		temp_label.add_theme_color_override(&"font_color", Color(0.56, 0.96, 0.58))
	else:
		temp_label.add_theme_color_override(&"font_color", Color(1.0, 0.86, 0.44))

	var stage := get_current_stage()
	var wind_desc := "Yên gió" if stage == 1 else ("Gió nhẹ (±1°C/s)" if stage == 2 else "Gió mạnh (±2°C/s)")
	stage_label.text = "Giai đoạn %d/3 · %s" % [stage, wind_desc]

	var ratio := (optimal_time / maxf(elapsed_bake, 0.01)) * 100.0 if elapsed_bake > 0.5 else 100.0
	optimal_label.text = "Giữ vùng tối ưu: %d%% (Mục tiêu ≥ 80%%)" % int(roundf(ratio))
	vent_value_label.text = "Cửa gió: %d%%" % int(roundf(vent_target * 100.0))


func _play_sfx(player: AudioStreamPlayer, pitch: float = 1.0) -> void:
	if player and player.stream and not DisplayServer.get_name().begins_with("headless"):
		player.pitch_scale = pitch
		player.play()


# --- Hiệu ứng hạt & Vẽ cảnh Bếp Lò Bánh Pixel Art (640x360) -----------------

func _update_particles(delta: float) -> void:
	for log_item in _flying_logs:
		log_item["t"] = float(log_item["t"]) + delta
	_flying_logs = _flying_logs.filter(func(x: Dictionary) -> bool: return float(x["t"]) < float(x["dur"]))

	# Hơi nước nồi bánh tét
	_steam_timer -= delta
	if _steam_timer <= 0.0 and temperature >= 135.0:
		_steam_timer = clampf(0.45 - (temperature - 140.0) * 0.0025, 0.14, 0.45)
		_steam_puffs.append({
			"pos": Vector2(290.0 + _rng.randf_range(-28.0, 28.0), 108.0),
			"vel": Vector2(current_wind * 8.0 + _rng.randf_range(-5.0, 5.0), _rng.randf_range(-24.0, -14.0)),
			"r": _rng.randf_range(4.0, 7.0),
			"life": 0.0,
			"max": _rng.randf_range(0.9, 1.4),
		})
	for p in _steam_puffs:
		p["life"] = float(p["life"]) + delta
		p["pos"] = (p["pos"] as Vector2) + (p["vel"] as Vector2) * delta
		p["r"] = float(p["r"]) + delta * 5.0
	_steam_puffs = _steam_puffs.filter(func(p: Dictionary) -> bool: return float(p["life"]) < float(p["max"]))

	# Tia lửa trong bếp lò
	_spark_timer -= delta
	if _spark_timer <= 0.0:
		_spark_timer = clampf(0.32 - (temperature - 140.0) * 0.002, 0.08, 0.35)
		_sparks.append({
			"pos": Vector2(290.0 + _rng.randf_range(-24.0, 24.0), 258.0),
			"vel": Vector2(_rng.randf_range(-10.0, 10.0) + current_wind * 4.0, _rng.randf_range(-34.0, -18.0)),
			"life": 0.0,
			"max": _rng.randf_range(0.4, 0.8),
		})
	for sp in _sparks:
		sp["life"] = float(sp["life"]) + delta
		sp["pos"] = (sp["pos"] as Vector2) + (sp["vel"] as Vector2) * delta
	_sparks = _sparks.filter(func(sp: Dictionary) -> bool: return float(sp["life"]) < float(sp["max"]))

	# Gió ngoài cửa sổ
	_wind_streak_timer -= delta
	if _wind_streak_timer <= 0.0 and absf(current_wind) > 0.25:
		_wind_streak_timer = 0.22
		_wind_streaks.append({
			"pos": Vector2(405.0 if current_wind > 0.0 else 510.0, _rng.randf_range(86.0, 162.0)),
			"vx": signf(current_wind) * (48.0 + absf(current_wind) * 28.0),
			"len": _rng.randf_range(16.0, 28.0),
			"life": 0.0,
			"max": 0.65,
		})
	for ws in _wind_streaks:
		ws["life"] = float(ws["life"]) + delta
		var wp: Vector2 = ws["pos"]
		wp.x += float(ws["vx"]) * delta
		ws["pos"] = wp
	_wind_streaks = _wind_streaks.filter(func(ws: Dictionary) -> bool: return float(ws["life"]) < float(ws["max"]))


func _draw_scene() -> void:
	var c := scene_canvas
	# 1. Nền bếp nhà quê ấm áp (640x360)
	c.draw_rect(Rect2(0, 0, 640, 268), Color(0.24, 0.17, 0.14))
	c.draw_rect(Rect2(0, 268, 640, 92), Color(0.32, 0.22, 0.16))
	# Xà gỗ & ván tường
	c.draw_rect(Rect2(0, 52, 640, 14), Color(0.18, 0.12, 0.09))
	for wx in range(36, 640, 96):
		c.draw_rect(Rect2(wx, 66, 8, 202), Color(0.20, 0.14, 0.11))
	c.draw_rect(Rect2(0, 266, 640, 4), Color(0.16, 0.11, 0.08))

	# 2. Cửa sổ nhìn ra vườn + dấu hiệu gió thổi (cây & vệt gió)
	var win_r := Rect2(396, 78, 124, 96)
	c.draw_rect(win_r.grow(5.0), Color(0.16, 0.10, 0.08))
	c.draw_rect(win_r, Color(0.56, 0.80, 0.94))
	# Tán cây ngoài cửa sổ đung đưa theo gió
	var sway := sin(_visual_t * 3.2) * 3.0 + current_wind * 5.5
	c.draw_rect(Rect2(404, 142, 108, 32), Color(0.36, 0.64, 0.34))
	c.draw_circle(Vector2(436 + sway, 132), 20.0, Color(0.26, 0.56, 0.28))
	c.draw_circle(Vector2(476 + sway * 1.15, 126), 24.0, Color(0.30, 0.62, 0.32))
	# Vệt gió qua cửa sổ
	for ws in _wind_streaks:
		var wp: Vector2 = ws["pos"]
		if win_r.has_point(wp):
			var al := 0.75 * (1.0 - float(ws["life"]) / float(ws["max"]))
			c.draw_line(wp, wp + Vector2(float(ws["len"]), 0.0), Color(0.96, 0.98, 1.0, al), 2.0)
	# Khung song cửa sổ
	c.draw_rect(Rect2(455, 78, 6, 96), Color(0.18, 0.12, 0.09))
	c.draw_rect(Rect2(396, 123, 124, 6), Color(0.18, 0.12, 0.09))

	# Nhãn gió cạnh cửa sổ
	var wind_txt := "Gió êm" if absf(current_wind) < 0.2 else ("Gió thổi bùng lửa!" if current_wind > 0.0 else "Gió lạnh tạt lò!")
	var wind_col := Color(0.84, 0.94, 1.0) if absf(current_wind) < 0.2 else (Color(1.0, 0.78, 0.42) if current_wind > 0.0 else Color(0.58, 0.86, 1.0))
	c.draw_string(FONT, Vector2(402, 194), wind_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, wind_col)

	# 3. Lò bánh gạch nung ở giữa
	var oven_r := Rect2(204, 168, 174, 124)
	c.draw_rect(oven_r.grow(3.0), Color(0.15, 0.10, 0.08))
	c.draw_rect(oven_r, Color(0.66, 0.34, 0.23))
	# Vân gạch
	for by in range(178, 286, 18):
		c.draw_line(Vector2(206, by), Vector2(376, by), Color(0.48, 0.22, 0.15), 2.0)
	c.draw_rect(Rect2(198, 162, 186, 10), Color(0.76, 0.44, 0.30))

	# Nồi bánh tét bự trên lò
	c.draw_rect(Rect2(228, 114, 126, 48), Color(0.28, 0.30, 0.36))
	c.draw_rect(Rect2(236, 120, 26, 36), Color(0.42, 0.45, 0.52))
	c.draw_rect(Rect2(222, 108, 138, 8), Color(0.46, 0.50, 0.58))
	c.draw_rect(Rect2(276, 98, 30, 10), Color(0.74, 0.56, 0.30))
	# Hơi nước bay lên
	for p in _steam_puffs:
		var al := 0.45 * (1.0 - float(p["life"]) / float(p["max"]))
		c.draw_circle(p["pos"], float(p["r"]), Color(0.96, 0.96, 0.98, al))

	# Cửa lò & ánh lửa
	var firebox := Rect2(246, 204, 88, 88)
	c.draw_rect(firebox.grow(3.0), Color(0.14, 0.08, 0.06))
	c.draw_rect(firebox, Color(0.10, 0.06, 0.05))
	var glow_intensity := clampf((temperature - 100.0) / 140.0, 0.12, 1.0)
	c.draw_circle(Vector2(290, 256), 56.0 * glow_intensity, Color(1.0, 0.48, 0.12, 0.18 * glow_intensity))

	# Ngọn lửa pixel dao động theo nhiệt độ
	var flame_h := clampf((temperature - 90.0) * 0.44, 10.0, 68.0)
	for fi in range(5):
		var fx := 258.0 + fi * 16.0
		var flick := sin(_visual_t * (10.0 + fi * 1.7) + fi) * 5.0
		var h_i := flame_h * (0.75 + 0.25 * sin(fi * 1.4)) + flick
		c.draw_rect(Rect2(fx - 7, 286 - h_i, 14, h_i), Color(0.95, 0.34, 0.12))
		c.draw_rect(Rect2(fx - 4, 286 - h_i * 0.68, 8, h_i * 0.68), Color(1.0, 0.72, 0.20))
		c.draw_rect(Rect2(fx - 2, 286 - h_i * 0.36, 4, h_i * 0.36), Color(1.0, 0.96, 0.65))

	# Tia lửa
	for sp in _sparks:
		var al := 0.9 * (1.0 - float(sp["life"]) / float(sp["max"]))
		c.draw_rect(Rect2(sp["pos"], Vector2(3, 3)), Color(1.0, 0.84, 0.30, al))

	# 4. Đống củi bên trái (vùng click trực tiếp!)
	c.draw_rect(WOOD_PILE_RECT.grow(2.0), Color(0.14, 0.10, 0.08, 0.55))
	for row in range(3):
		for col_i in range(3 - row):
			var lx := 72.0 + col_i * 30.0 + row * 14.0
			var ly := 292.0 - row * 18.0
			c.draw_rect(Rect2(lx, ly, 26, 14), Color(0.46, 0.28, 0.16))
			c.draw_rect(Rect2(lx + 2, ly + 2, 22, 4), Color(0.64, 0.42, 0.24))
			c.draw_circle(Vector2(lx + 26, ly + 7), 6.0, Color(0.76, 0.58, 0.36))
	c.draw_string(FONT, Vector2(64, 226), "Đống củi [Click / E]", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.92, 0.72))

	# Thanh củi đang bay vào lò + chỉ báo củi đang chờ bốc lửa (tau1 = 1.5s)
	for fl in _flying_logs:
		var k := float(fl["t"]) / float(fl["dur"])
		var pos := Vector2(115, 268).lerp(Vector2(290, 264), k)
		pos.y -= sin(k * PI) * 46.0
		c.draw_rect(Rect2(pos - Vector2(12, 5), Vector2(24, 10)), Color(0.54, 0.34, 0.18))

	var queued := 0
	var burning := 0
	for pulse in _wood_pulses:
		if sim_time < float(pulse["start_t"]):
			queued += 1
		elif sim_time <= float(pulse["end_t"]):
			burning += 1
	if queued > 0 or burning > 0:
		c.draw_string(FONT, Vector2(216, 314), "Củi cháy: %d · Sắp bốc (1.5s): %d" % [burning, queued], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.84, 0.48))

	# 5. Cửa thông gió bên phải lò (vùng kéo/click trực tiếp!)
	c.draw_rect(VENT_CONTROL_RECT.grow(3.0), Color(0.14, 0.10, 0.08))
	c.draw_rect(VENT_CONTROL_RECT, Color(0.24, 0.26, 0.32))
	var open_w := (VENT_CONTROL_RECT.size.x - 16.0) * vent_target
	# Khe gió mở màu xanh mát
	c.draw_rect(Rect2(VENT_CONTROL_RECT.position.x + 8.0, VENT_CONTROL_RECT.position.y + 12.0, open_w, 24.0), Color(0.46, 0.82, 0.96, 0.85))
	# Tấm cửa sắt trượt
	var plate_x := VENT_CONTROL_RECT.position.x + 8.0 + open_w
	var plate_w := maxf(8.0, (VENT_CONTROL_RECT.size.x - 16.0) - open_w)
	c.draw_rect(Rect2(plate_x, VENT_CONTROL_RECT.position.y + 10.0, plate_w, 28.0), Color(0.52, 0.54, 0.60))
	c.draw_string(FONT, Vector2(VENT_CONTROL_RECT.position.x + 4, VENT_CONTROL_RECT.position.y + 54), "Cửa gió: %d%%" % int(roundf(vent_target * 100.0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.84, 0.94, 1.0))

	# 6. Cột Nhiệt Kế lớn bên phải
	_draw_thermometer(c)


func _draw_thermometer(c: CanvasItem) -> void:
	var r := THERMO_BAR_RECT
	c.draw_rect(r.grow(5.0), Color(0.12, 0.09, 0.08))
	c.draw_rect(r, Color(0.20, 0.18, 0.22))

	# Quy đổi nhiệt độ -> tọa độ Y
	var y_from_temp := func(t_val: float) -> float:
		var frac := clampf((t_val - THERMO_MIN) / (THERMO_MAX - THERMO_MIN), 0.0, 1.0)
		return r.position.y + r.size.y * (1.0 - frac)

	var y_220: float = y_from_temp.call(ALLOWED_MAX)
	var y_200: float = y_from_temp.call(OPTIMAL_MAX)
	var y_160: float = y_from_temp.call(OPTIMAL_MIN)
	var y_140: float = y_from_temp.call(ALLOWED_MIN)

	# Các vùng nhiệt trên thước
	c.draw_rect(Rect2(r.position.x, r.position.y, r.size.x, y_220 - r.position.y), Color(0.76, 0.22, 0.20, 0.72))
	c.draw_rect(Rect2(r.position.x, y_220, r.size.x, y_200 - y_220), Color(0.92, 0.70, 0.22, 0.72))
	c.draw_rect(Rect2(r.position.x, y_200, r.size.x, y_160 - y_200), Color(0.26, 0.78, 0.36, 0.85))
	c.draw_rect(Rect2(r.position.x, y_160, r.size.x, y_140 - y_160), Color(0.92, 0.70, 0.22, 0.72))
	c.draw_rect(Rect2(r.position.x, y_140, r.size.x, (r.position.y + r.size.y) - y_140), Color(0.24, 0.46, 0.78, 0.72))

	# Nhãn mốc nhiệt độ
	for mark_t in [220.0, 200.0, 160.0, 140.0]:
		var my: float = y_from_temp.call(mark_t)
		c.draw_line(Vector2(r.position.x - 4, my), Vector2(r.position.x + r.size.x + 4, my), Color(1, 0.98, 0.9, 0.85), 1.5)
		c.draw_string(FONT, Vector2(r.position.x - 34, my + 4), "%d°" % int(mark_t), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.96, 0.86))

	# Mũi tên nhiệt độ hiện tại
	var cur_y: float = y_from_temp.call(temperature)
	c.draw_rect(Rect2(r.position.x - 6, cur_y - 3, r.size.x + 12, 6), Color(1, 1, 1))
	c.draw_rect(Rect2(r.position.x - 4, cur_y - 2, r.size.x + 8, 4), Color(0.98, 0.32, 0.22))

	# Gợi ý trực quan Cấp 3 (F >= 9): dự báo nhiệt độ 3s tới
	if visual_aid_enabled:
		var pred_y: float = y_from_temp.call(predict_temperature(3.0))
		c.draw_line(Vector2(r.position.x + r.size.x + 6, cur_y), Vector2(r.position.x + r.size.x + 14, pred_y), Color(0.45, 0.98, 0.72), 2.0)
		c.draw_circle(Vector2(r.position.x + r.size.x + 14, pred_y), 4.0, Color(0.45, 0.98, 0.72))

	# Thanh cảnh báo khi ra ngoài vùng cho phép [140; 220]
	if out_of_bounds_time > 0.0:
		var eff_tol := get_effective_out_tolerance()
		var ratio := clampf(out_of_bounds_time / maxf(eff_tol, 0.1), 0.0, 1.0)
		var bar_r := Rect2(204, 72, 174, 16)
		c.draw_rect(bar_r.grow(2.0), Color(0.1, 0.05, 0.05))
		c.draw_rect(bar_r, Color(0.25, 0.10, 0.10))
		c.draw_rect(Rect2(bar_r.position, Vector2(bar_r.size.x * ratio, bar_r.size.y)), Color(0.98, 0.28, 0.22))
		c.draw_string(FONT, Vector2(208, 84), "Nguy cơ hỏng bánh: %.1fs / %.1fs" % [out_of_bounds_time, eff_tol], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.96, 0.9))
