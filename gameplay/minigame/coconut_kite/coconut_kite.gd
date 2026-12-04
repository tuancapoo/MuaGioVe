class_name CoconutKiteMinigame
extends MinigameBase
## Mini-game 2.4: Cánh diều mắc trên ngọn dừa (GDD Bảng 18, 36, 37, 45, 56, 59, 61; GP-TC-10, BAL-TC-10).
##
## Cơ chế vật lý 2D tắt dần (Bảng 37: trọng lực 9.81, trần vận tốc 3.0 unit/s, cản tuyến tính/góc 0.50/0.80):
## - Diều mắc trên ngọn dừa cao 6.0 unit (cây sào 4.5 unit + tầm với 1.5 unit).
## - Lực gỡ F_free = 6.0 N (giảm 20% còn 4.8 N khi kéo thuận gió); lực làm rách F_tear = 12.0 N.
## - Dung sai hướng theta_tol = 35° (nới thích ứng theo chỉ số F).
## - Kéo sai hướng lần 1 với F >= F_free: diều mắc sâu hơn (F_free tăng +25% lên 7.5 N).
## - Kéo quá F_tear (> 12 N) hoặc sai hướng lần 2: rách giấy → tái lập <= 2 s.
## - 3 giai đoạn (Bảng 56): Giai đoạn 1 (không gió) → Giai đoạn 2 (gió nhẹ) → Giai đoạn 3 (gió đổi hướng mỗi 10 s).

enum State {
	PLAYING,
	DESCENDING,
	TEAR_FEEDBACK,
	WON,
}

const LOGICAL_SIZE := Vector2(640.0, 360.0)
const FONT := preload("res://assets/fonts/vt323_regular.ttf")

## Hằng số GDD Bảng 37 & 45
const TREE_HEIGHT_UNIT := 6.0
const POLE_LEN_UNIT := 4.5
const BASE_F_FREE := 6.0
const DOWNWIND_DISCOUNT := 0.20    # Kéo thuận gió giảm 20% lực cần thiết
const DEEPER_SNAG_MULT := 1.25     # Mắc sâu hơn +25% (6.0 -> 7.5 N)
const F_TEAR := 12.0
const BASE_THETA_TOL_DEG := 35.0
const WIND_SWITCH_PERIOD := 10.0
const LINEAR_DAMPING := 0.50
const ANGULAR_DAMPING := 0.80
const MAX_FORCE := 14.0
const PULL_HOLD_REQUIRED := 0.52

## Vị trí ngọn dừa và Minh trong tọa độ logic 640x360
const KITE_ANCHOR := Vector2(364.0, 108.0)
const MINH_POS := Vector2(216.0, 298.0)
const SNAG_TARGET_ANGLES := [142.0, 125.0, 158.0] # Độ (0° = phải, 90° = xuống, 180° = trái)

var state: State = State.PLAYING
var stage: int = 1                 # 1..3 ứng với 3 nút mắc
var stuck_deeper: bool = false
var wrong_pull_strikes: int = 0
var _wrong_pull_cooldown: float = 0.0

var pull_angle_deg: float = 142.0
var pull_force: float = 0.0
var is_pulling: bool = false
var snag_hold_progress: float = 0.0
var _reported_half_progress: bool = false

var wind_speed: float = 0.0        # m/s
var wind_dir_deg: float = 150.0    # Hướng gió thổi tới (độ)
var _wind_timer: float = 0.0

## Trạng thái vật lý diều tắt dần
var kite_pos: Vector2 = KITE_ANCHOR
var kite_vel: Vector2 = Vector2.ZERO
var kite_rot: float = -0.25
var kite_ang_vel: float = 0.0
var kite_descend_t: float = 0.0
var used_adaptive_margin: bool = false
var _state_timer: float = 0.0
var _visual_t: float = 0.0
var _using_mouse_aim: bool = false
var _wind_streaks: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()

@onready var world_viewport: Node2D = $WorldViewport
@onready var scene_canvas: Node2D = $WorldViewport/SceneCanvas

@onready var stage_label: Label = %StageLabel
@onready var force_label: Label = %ForceLabel
@onready var wind_label: Label = %WindLabel
@onready var flawless_label: Label = %FlawlessLabel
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

@onready var sfx_pull: AudioStreamPlayer = $Audio/SfxPull
@onready var sfx_free: AudioStreamPlayer = $Audio/SfxFree
@onready var sfx_tear: AudioStreamPlayer = $Audio/SfxTear
@onready var sfx_win: AudioStreamPlayer = $Audio/SfxWin
@onready var ambience_player: AudioStreamPlayer = $Audio/AmbiencePlayer


func _on_setup(p: Dictionary) -> void:
	minigame_id = "coconut_kite"
	minigame_title = "Cánh diều mắc trên ngọn dừa"
	can_call_na = false # GDD Bảng 18 & Luật R5
	hint_lines = PackedStringArray([
		"Bé Na: Nhìn hướng lá dừa bay theo gió rồi kéo xuôi chiều đó, lực khoảng 6N – 10N thôi Minh!",
		"Ông Nội: 'Cây cao gió lớn, đừng giật mạnh quá 12N kẻo rách giấy diều con ơi.'",
		"Gợi ý trực quan: Đã bật vùng nón góc kéo an toàn ngay trên ngọn dừa!"
	])

	_rng.randomize()
	_configure_audio()
	_connect_ui_once()
	_reset_rescue_state()

	var show_intro := not bool(p.get("skip_intro", false)) and not GameState.has_flag("minigame.coconut_kite.seen_guide")
	if show_intro:
		GameState.set_flag("minigame.coconut_kite.seen_guide", true)
		_set_guide_visible(true)
	else:
		_set_guide_visible(false)

	pause_overlay.hide()
	win_overlay.hide()
	restart_fade.color.a = 0.0
	_update_hud()


func _configure_audio() -> void:
	var sfx_bus := &"SFX" if AudioServer.get_bus_index(&"SFX") != -1 else &"Master"
	for player in [sfx_pull, sfx_free, sfx_tear, sfx_win]:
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
	if guide_button.pressed.is_connected(request_hint):
		return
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


func _reset_rescue_state() -> void:
	state = State.PLAYING
	stage = 1
	stuck_deeper = false
	wrong_pull_strikes = 0
	_wrong_pull_cooldown = 0.0
	pull_angle_deg = 142.0
	pull_force = 0.0
	is_pulling = false
	snag_hold_progress = 0.0
	_reported_half_progress = false
	used_adaptive_margin = false
	kite_pos = KITE_ANCHOR
	kite_vel = Vector2.ZERO
	kite_rot = -0.22
	kite_ang_vel = 0.0
	kite_descend_t = 0.0
	_wind_timer = 0.0
	_setup_wind_for_stage(stage)
	_set_feedback("Bé Tám: Anh Minh dùng sào hướng về phía cành lá đang kẹt rồi kéo nhẹ xuống nha!")
	_update_hud()


func _setup_wind_for_stage(s: int) -> void:
	if s == 1:
		wind_speed = 0.0
		wind_dir_deg = 145.0
	elif s == 2:
		wind_speed = 3.5
		wind_dir_deg = 130.0
	else:
		wind_speed = 4.5
		wind_dir_deg = 165.0
		_wind_timer = 0.0


# --- Quy tắc vật lý & gỡ diều (GDD Bảng 45 & BAL-TC-10) ----------------------

func get_target_release_angle_deg() -> float:
	return float(SNAG_TARGET_ANGLES[clampi(stage - 1, 0, SNAG_TARGET_ANGLES.size() - 1)])


func get_effective_angle_tolerance_deg() -> float:
	return get_effective_tolerance(BASE_THETA_TOL_DEG)


static func angle_diff_deg(a: float, b: float) -> float:
	var d := fposmod(a - b + 180.0, 360.0) - 180.0
	return absf(d)


func is_downwind(angle_deg: float) -> bool:
	if wind_speed <= 0.1:
		return false
	return angle_diff_deg(angle_deg, wind_dir_deg) <= 45.0


func get_current_f_free(angle_deg: float = pull_angle_deg) -> float:
	var f := BASE_F_FREE * (DEEPER_SNAG_MULT if stuck_deeper else 1.0)
	if is_downwind(angle_deg):
		f *= (1.0 - DOWNWIND_DISCOUNT)
	return f


## Bước mô phỏng gỡ diều (trả về trạng thái: "idle", "pulling", "snagged_deeper", "stage_freed", "torn")
func step_pull_mechanics(angle_deg: float, force: float, delta: float) -> String:
	if state != State.PLAYING:
		return "busy"

	pull_angle_deg = angle_deg
	pull_force = clampf(force, 0.0, MAX_FORCE)
	_wrong_pull_cooldown = maxf(0.0, _wrong_pull_cooldown - delta)

	# Kiểm tra lực làm rách giấy F > 12.0 N (Bảng 45 & BAL-TC-10)
	if pull_force > F_TEAR:
		_trigger_kite_tear("Á! Kéo mạnh quá %dN nên giấy diều bị rách mất rồi!" % int(F_TEAR))
		return "torn"

	var f_req := get_current_f_free(pull_angle_deg)
	var diff := angle_diff_deg(pull_angle_deg, get_target_release_angle_deg())
	var eff_tol := get_effective_angle_tolerance_deg()

	if pull_force >= f_req:
		if diff <= eff_tol:
			if diff > BASE_THETA_TOL_DEG:
				used_adaptive_margin = true
			snag_hold_progress += delta / PULL_HOLD_REQUIRED
			if snag_hold_progress >= 0.5 and not _reported_half_progress:
				_reported_half_progress = true
				report_progress() # Bảng 59: sào chạm / diều dịch chuyển >= 0.5 unit
			if snag_hold_progress >= 1.0:
				return _advance_snag_stage()
			return "pulling"
		else:
			if _wrong_pull_cooldown <= 0.0:
				snag_hold_progress = maxf(0.0, snag_hold_progress - delta * 1.5)
				if wrong_pull_strikes == 0:
					wrong_pull_strikes = 1
					stuck_deeper = true
					_wrong_pull_cooldown = 0.85
					kite_vel += Vector2(18.0, -14.0)
					_play_sfx(sfx_pull, 0.72)
					_set_feedback("Kéo lệch hướng mất rồi! Diều mắc sâu hơn (cần %.1fN) — chỉnh lại góc kéo!" % get_current_f_free(get_target_release_angle_deg()))
					return "snagged_deeper"
				else:
					_trigger_kite_tear("Kéo sai hướng lần nữa làm giấy diều bị tét rồi!")
					return "torn"
	else:
		snag_hold_progress = maxf(0.0, snag_hold_progress - delta * 0.8)

	return "idle"


func _advance_snag_stage() -> String:
	snag_hold_progress = 0.0
	_reported_half_progress = false
	report_progress()
	_play_sfx(sfx_free, 1.0 + stage * 0.08)

	if stage < 3:
		stage += 1
		stuck_deeper = false
		wrong_pull_strikes = 0
		_setup_wind_for_stage(stage)
		var msg := "Tốt lắm! Gỡ được cành %d/3 rồi — giờ gió bắt đầu thổi nhẹ!" % (stage - 1) if stage == 2 else "Hay quá! Chỉ còn 1 nút mắc cuối — chú ý gió đổi hướng mỗi 10s!"
		_set_feedback(msg)
		return "stage_freed"

	# Đã gỡ cả 3 nút → diều lượn nhẹ xuống đất an toàn
	state = State.DESCENDING
	kite_descend_t = 0.0
	_set_feedback("Được rồi! Diều thoát khỏi ngọn dừa và đang hạ xuống an toàn!")
	return "stage_freed"


func _trigger_kite_tear(msg: String) -> void:
	state = State.TEAR_FEEDBACK
	_state_timer = 0.0
	report_fail()
	_play_sfx(sfx_tear, 0.92)
	if highest_hint_tier == 0 or (fail_count != 3 and fail_count != 6 and fail_count != 9):
		_set_feedback("%s (Đặt lại vị trí diều...)" % msg)


func _soft_retry_kite() -> void:
	# Tái lập <= 2 giây (Luật R2 & GP-TC-10)
	var tw := create_tween()
	tw.tween_property(restart_fade, "color:a", 0.85, 0.20)
	await tw.finished
	if not is_inside_tree():
		return
	_reset_rescue_state()
	var tw_in := create_tween()
	tw_in.tween_property(restart_fade, "color:a", 0.0, 0.22)
	await tw_in.finished


func _enter_won_state() -> void:
	state = State.WON
	_play_sfx(sfx_win, 1.0)
	var tinh_te := fail_count == 0 and not used_adaptive_margin
	var badge := "Thành tích 'Tinh tế': Đạt (+1 Hạt Gió!)" if tinh_te else "Số lần rách giấy: %d (0 lần để đạt Tinh tế)" % fail_count
	win_summary_label.text = "Minh đã gỡ cánh diều xuống nguyên vẹn cho Bé Tám!\n%s" % badge
	win_replay_button.visible = _standalone_mode
	win_finish_button.text = "Thoát [E / A]" if _standalone_mode else "Hoàn thành [E / A]"
	win_overlay.show()
	win_finish_button.grab_focus()


func _emit_win_result() -> void:
	var tinh_te := fail_count == 0 and not used_adaptive_margin
	finish({
		"success": true,
		"score": maxi(50, 100 - fail_count * 15),
		"wind_seeds": 1,
		"flawless": tinh_te,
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
	_update_wind_streaks(delta)

	if pause_overlay.visible or is_paused_for_guide:
		scene_canvas.queue_redraw()
		return

	restart_bar.visible = restart_hold_progress > 0.02
	restart_bar.value = (restart_hold_progress / RESTART_HOLD_TIME) * 100.0

	if state == State.PLAYING:
		# Gió đổi hướng ở Giai đoạn 3 (mỗi 10 s — Bảng 45)
		if stage == 3:
			_wind_timer += delta
			if _wind_timer >= WIND_SWITCH_PERIOD:
				_wind_timer -= WIND_SWITCH_PERIOD
				wind_dir_deg = 120.0 if wind_dir_deg > 145.0 else 170.0
				_set_feedback("Gió vừa đổi hướng! Quan sát lá dừa rồi chỉnh lại góc kéo nha!")

		# Điều chỉnh hướng kéo bằng Phím / Analog trái
		var aim_vec := Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
		if aim_vec.length() > 0.15:
			_using_mouse_aim = false
			var target_deg := rad_to_deg(aim_vec.angle())
			# Chuyển mượt góc kéo
			var diff := fposmod(target_deg - pull_angle_deg + 180.0, 360.0) - 180.0
			pull_angle_deg = fposmod(pull_angle_deg + clampf(diff, -140.0 * delta, 140.0 * delta), 360.0)

		# Lực kéo: giữ Click trái / E / A để tăng lực mượt; thả để giảm
		var holding := is_pulling or Input.is_action_pressed(&"interact") or Input.is_action_pressed(&"ui_accept")
		if holding:
			# Tăng chậm nhẹ khi qua vùng 5..10N để người chơi dễ giữ ổn định không vượt 12N
			var ramp := 4.4 if (pull_force >= 5.0 and pull_force <= 10.5) else 7.5
			pull_force = minf(MAX_FORCE, pull_force + ramp * delta)
		else:
			pull_force = maxf(0.0, pull_force - 11.0 * delta)

		_update_kite_physics(delta)
		step_pull_mechanics(pull_angle_deg, pull_force, delta)

	elif state == State.DESCENDING:
		kite_descend_t = minf(1.0, kite_descend_t + delta / 1.15)
		var start_p := KITE_ANCHOR + Vector2(-12.0, 12.0)
		var end_p := MINH_POS + Vector2(22.0, -48.0)
		kite_pos = start_p.lerp(end_p, kite_descend_t) + Vector2(sin(kite_descend_t * PI * 2.0) * 14.0, 0.0)
		kite_rot = lerpf(kite_rot, 0.0, clampf(delta * 4.0, 0.0, 1.0))
		if kite_descend_t >= 1.0:
			_enter_won_state()

	elif state == State.TEAR_FEEDBACK:
		_state_timer += delta
		if _state_timer >= 0.85:
			state = State.WON
			_soft_retry_kite()

	_update_hud()
	scene_canvas.queue_redraw()


func _update_kite_physics(delta: float) -> void:
	# Lực lò xo neo trên cành dừa + lực kéo của sào + lực gió + tắt dần (Bảng 37)
	var anchor := KITE_ANCHOR + Vector2((stage - 1) * -6.0, (stage - 1) * 8.0)
	var spring := (anchor - kite_pos) * (16.0 if not stuck_deeper else 22.0)
	var pull_dir := Vector2.from_angle(deg_to_rad(pull_angle_deg))
	var pull_vec := pull_dir * (pull_force * 3.8)
	var wind_vec := Vector2.from_angle(deg_to_rad(wind_dir_deg)) * (wind_speed * 3.2)
	var acc := spring + pull_vec + wind_vec
	kite_vel += acc * delta
	kite_vel *= exp(-LINEAR_DAMPING * 3.0 * delta)
	# Trần vận tốc 3.0 unit/s (~ 90 px/s trong cảnh logic)
	if kite_vel.length() > 90.0:
		kite_vel = kite_vel.normalized() * 90.0
	kite_pos += kite_vel * delta

	var target_rot := -0.22 + (pull_force / F_TEAR) * 0.28 * signf(pull_dir.x) + sin(_visual_t * 3.0) * (0.04 + wind_speed * 0.015)
	kite_ang_vel += (target_rot - kite_rot) * 18.0 * delta
	kite_ang_vel *= exp(-ANGULAR_DAMPING * 4.0 * delta)
	kite_rot += kite_ang_vel * delta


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

	if event is InputEventMouseMotion:
		var lp := _screen_to_logical((event as InputEventMouseMotion).position)
		var delta_vec := lp - kite_pos
		if delta_vec.length() > 14.0:
			_using_mouse_aim = true
			pull_angle_deg = fposmod(rad_to_deg(delta_vec.angle()), 360.0)
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			is_pulling = mb.pressed
			if mb.pressed:
				var lp := _screen_to_logical(mb.position)
				var delta_vec := lp - kite_pos
				if delta_vec.length() > 14.0:
					_using_mouse_aim = true
					pull_angle_deg = fposmod(rad_to_deg(delta_vec.angle()), 360.0)
				_play_sfx(sfx_pull, 1.0)
			get_viewport().set_input_as_handled()
		return


func _screen_to_logical(screen_pos: Vector2) -> Vector2:
	var s: float = world_viewport.scale.x if world_viewport.scale.x > 0.0 else 3.0
	return (screen_pos - world_viewport.position) / s


func _fit_world_viewport() -> void:
	var s: float = minf(size.x / LOGICAL_SIZE.x, size.y / LOGICAL_SIZE.y)
	world_viewport.scale = Vector2(s, s)
	world_viewport.position = (size - LOGICAL_SIZE * s) * 0.5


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
	_reset_rescue_state()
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
	stage_label.text = "Nút mắc: %d / 3 · %s" % [stage, "Giai đoạn 1 (Yên gió)" if stage == 1 else ("Giai đoạn 2 (Gió nhẹ)" if stage == 2 else "Giai đoạn 3 (Gió đổi hướng)")]
	var f_req := get_current_f_free(pull_angle_deg)
	var dw_tag := " (Thuận gió -20%)" if is_downwind(pull_angle_deg) else ""
	force_label.text = "Lực kéo: %.1f N  (Cần ≥ %.1fN%s · Đứt > %.0fN)" % [pull_force, f_req, dw_tag, F_TEAR]
	if pull_force > F_TEAR * 0.85:
		force_label.add_theme_color_override(&"font_color", Color(1.0, 0.44, 0.38))
	elif pull_force >= f_req:
		force_label.add_theme_color_override(&"font_color", Color(0.56, 0.96, 0.58))
	else:
		force_label.add_theme_color_override(&"font_color", Color(1.0, 0.95, 0.84))

	wind_label.text = "Gió: Không gió" if wind_speed <= 0.1 else ("Gió %.1f m/s · Hướng %d°" % [wind_speed, int(wind_dir_deg)])
	flawless_label.text = "Rách giấy: %d (Tinh tế: 0 lần)" % fail_count if fail_count == 0 else "Rách giấy: %d" % fail_count


func _play_sfx(player: AudioStreamPlayer, pitch: float = 1.0) -> void:
	if player and player.stream and not DisplayServer.get_name().begins_with("headless"):
		player.pitch_scale = pitch
		player.play()


func _update_wind_streaks(delta: float) -> void:
	if wind_speed > 0.1 and _rng.randf() < delta * (3.0 + wind_speed * 0.8):
		var dir := Vector2.from_angle(deg_to_rad(wind_dir_deg))
		var start := Vector2(_rng.randf_range(80.0, 560.0), _rng.randf_range(36.0, 210.0))
		_wind_streaks.append({"pos": start, "vel": dir * (70.0 + wind_speed * 18.0), "life": 0.0, "max": 0.75})
	for ws in _wind_streaks:
		ws["life"] = float(ws["life"]) + delta
		ws["pos"] = (ws["pos"] as Vector2) + (ws["vel"] as Vector2) * delta
	_wind_streaks = _wind_streaks.filter(func(ws: Dictionary) -> bool: return float(ws["life"]) < float(ws["max"]))


# --- Vẽ cảnh Cây Dừa & Cánh Diều Pixel Art (640x360) ------------------------

func _draw_scene() -> void:
	var c := scene_canvas
	# Bầu trời, mây, đồng lúa & bờ cỏ
	c.draw_rect(Rect2(0, 0, 640, 265), Color(0.47, 0.76, 0.96))
	c.draw_rect(Rect2(0, 210, 640, 55), Color(0.48, 0.75, 0.42))
	c.draw_rect(Rect2(0, 265, 640, 95), Color(0.32, 0.62, 0.30))
	c.draw_rect(Rect2(0, 290, 640, 42), Color(0.68, 0.56, 0.40))

	# Đám mây trôi nhẹ
	for mi in range(3):
		var mx := fposmod(80.0 + mi * 210.0 - _visual_t * (4.0 + wind_speed * 2.0), 700.0) - 60.0
		var my := 56.0 + (mi % 2) * 24.0
		c.draw_circle(Vector2(mx, my), 18.0, Color(0.97, 0.98, 1.0, 0.85))
		c.draw_circle(Vector2(mx + 18, my + 2), 14.0, Color(0.97, 0.98, 1.0, 0.85))
		c.draw_circle(Vector2(mx - 16, my + 4), 13.0, Color(0.97, 0.98, 1.0, 0.85))

	# Vệt gió
	for ws in _wind_streaks:
		var al := 0.55 * (1.0 - float(ws["life"]) / float(ws["max"]))
		var v: Vector2 = ws["vel"]
		var p: Vector2 = ws["pos"]
		c.draw_line(p, p + v.normalized() * 22.0, Color(1, 1, 1, al), 2.0)

	# Thân cây dừa cao 6.0 unit
	var trunk_pts := PackedVector2Array()
	for i in range(14):
		var t := float(i) / 13.0
		var tx := 430.0 - sin(t * 1.1) * 44.0
		var ty := 296.0 - t * 204.0
		trunk_pts.append(Vector2(tx, ty))
	for i in range(trunk_pts.size() - 1):
		var w := lerpf(16.0, 9.0, float(i) / 12.0)
		c.draw_line(trunk_pts[i], trunk_pts[i + 1], Color(0.46, 0.32, 0.22), w)
		c.draw_line(trunk_pts[i], trunk_pts[i + 1], Color(0.58, 0.42, 0.30), w * 0.45)

	# Tán lá dừa đung đưa theo gió
	var crown := trunk_pts[trunk_pts.size() - 1]
	var sway_rad := sin(_visual_t * 2.2) * (0.04 + wind_speed * 0.025)
	var frond_angles := [-2.7, -2.1, -1.4, -0.5, 0.1, 0.65, 2.4]
	for ang in frond_angles:
		var a := float(ang) + sway_rad
		var tip := crown + Vector2.from_angle(a) * 68.0 + Vector2(0, 14.0)
		var mid := crown.lerp(tip, 0.5) + Vector2(0, -10.0)
		c.draw_line(crown, mid, Color(0.20, 0.56, 0.24), 8.0)
		c.draw_line(mid, tip, Color(0.28, 0.66, 0.28), 5.0)
	# Trái dừa
	for co in [Vector2(-6, 6), Vector2(5, 8), Vector2(0, 12)]:
		c.draw_circle(crown + co, 6.0, Color(0.38, 0.28, 0.14))

	# Minh cầm cây sào (4.5 unit) đứng bên trái cây dừa
	c.draw_rect(Rect2(MINH_POS.x - 10, MINH_POS.y - 44, 20, 44), Color(0.22, 0.38, 0.68))
	c.draw_rect(Rect2(MINH_POS.x - 8, MINH_POS.y - 60, 16, 16), Color(0.92, 0.74, 0.58))
	c.draw_rect(Rect2(MINH_POS.x - 9, MINH_POS.y - 64, 18, 7), Color(0.18, 0.14, 0.16))
	var hand_pos := MINH_POS + Vector2(8.0, -30.0)

	# Cây sào tre & dây thừng nối tới diều
	if state == State.PLAYING:
		var pole_tip := hand_pos.lerp(kite_pos, 0.86)
		c.draw_line(hand_pos, pole_tip, Color(0.76, 0.62, 0.32), 4.0)
		c.draw_line(pole_tip, kite_pos, Color(0.90, 0.86, 0.72), 2.0)

		# Nón hướng kéo an toàn (hiện rõ hơn khi visual_aid_enabled hoặc gợi ý hướng gỡ)
		var target_rad := deg_to_rad(get_target_release_angle_deg())
		var tol_rad := deg_to_rad(get_effective_angle_tolerance_deg())
		var cone_len := 64.0 if visual_aid_enabled else 44.0
		var cone_alpha := 0.34 if visual_aid_enabled else 0.16
		var p1 := kite_pos + Vector2.from_angle(target_rad - tol_rad) * cone_len
		var p2 := kite_pos + Vector2.from_angle(target_rad + tol_rad) * cone_len
		c.draw_colored_polygon(PackedVector2Array([kite_pos, p1, p2]), Color(0.36, 0.96, 0.52, cone_alpha))

		# Mũi tên hướng kéo hiện tại của người chơi
		var pull_vec := Vector2.from_angle(deg_to_rad(pull_angle_deg)) * (24.0 + pull_force * 3.8)
		var diff := angle_diff_deg(pull_angle_deg, get_target_release_angle_deg())
		var arrow_col := Color(0.40, 0.98, 0.56) if (diff <= get_effective_angle_tolerance_deg() and pull_force <= F_TEAR) else Color(0.98, 0.40, 0.34)
		c.draw_line(kite_pos, kite_pos + pull_vec, arrow_col, 3.0)
		c.draw_circle(kite_pos + pull_vec, 4.5, arrow_col)

	# Vẽ cánh diều (xoay theo kite_rot)
	_draw_kite_at(c, kite_pos, kite_rot)

	# Mũi tên chỉ hướng gió rõ ràng bên góc phải trên
	if wind_speed > 0.1:
		var wc := Vector2(560, 88)
		c.draw_circle(wc, 22.0, Color(0.08, 0.10, 0.16, 0.72))
		var wd := Vector2.from_angle(deg_to_rad(wind_dir_deg)) * 16.0
		c.draw_line(wc - wd * 0.4, wc + wd, Color(0.56, 0.92, 1.0), 3.0)
		c.draw_circle(wc + wd, 4.0, Color(0.56, 0.92, 1.0))
		c.draw_string(FONT, Vector2(534, 124), "Chiều gió", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.98, 0.88))

	# Thanh đo lực kéo [0..14 N] ngay cạnh gốc dừa
	_draw_force_gauge(c)


func _draw_kite_at(c: CanvasItem, center: Vector2, rot: float) -> void:
	var r := 16.0
	var top := center + Vector2(0, -r).rotated(rot)
	var right := center + Vector2(r * 0.85, 0).rotated(rot)
	var bottom := center + Vector2(0, r * 1.15).rotated(rot)
	var left := center + Vector2(-r * 0.85, 0).rotated(rot)
	c.draw_colored_polygon(PackedVector2Array([top, right, bottom, left]), Color(0.94, 0.34, 0.28))
	c.draw_colored_polygon(PackedVector2Array([top, right, center]), Color(0.98, 0.82, 0.28))
	c.draw_colored_polygon(PackedVector2Array([bottom, left, center]), Color(0.98, 0.82, 0.28))
	c.draw_line(top, bottom, Color(0.38, 0.24, 0.14), 2.0)
	c.draw_line(left, right, Color(0.38, 0.24, 0.14), 2.0)
	# Đuôi diều
	var tail_prev := bottom
	for ti in range(1, 5):
		var tp := bottom + Vector2(sin(_visual_t * 5.0 + ti) * 5.0 - ti * 3.0, ti * 8.0).rotated(rot * 0.5)
		c.draw_line(tail_prev, tp, Color(0.98, 0.56, 0.42), 2.0)
		tail_prev = tp


func _draw_force_gauge(c: CanvasItem) -> void:
	var gx := 548.0
	var gy := 154.0
	var gw := 26.0
	var gh := 136.0
	c.draw_rect(Rect2(gx - 4, gy - 4, gw + 8, gh + 8), Color(0.08, 0.08, 0.12, 0.88))
	var f_req := get_current_f_free(pull_angle_deg)
	var y_from_f := func(fv: float) -> float:
		return gy + gh * (1.0 - clampf(fv / MAX_FORCE, 0.0, 1.0))

	var y_tear: float = y_from_f.call(F_TEAR)
	var y_req: float = y_from_f.call(f_req)
	c.draw_rect(Rect2(gx, gy, gw, y_tear - gy), Color(0.86, 0.22, 0.20, 0.82))
	c.draw_rect(Rect2(gx, y_tear, gw, y_req - y_tear), Color(0.28, 0.82, 0.42, 0.84))
	c.draw_rect(Rect2(gx, y_req, gw, (gy + gh) - y_req), Color(0.36, 0.44, 0.56, 0.78))

	var cur_y: float = y_from_f.call(pull_force)
	c.draw_rect(Rect2(gx - 5, cur_y - 2.5, gw + 10, 5), Color(1, 1, 1))
	c.draw_string(FONT, Vector2(gx - 28, y_tear + 4), "12N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.75, 0.75))
	c.draw_string(FONT, Vector2(gx - 28, y_req + 4), "%.1f" % f_req, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.75, 1, 0.8))

	# Tiến độ giữ gỡ nút hiện tại
	if snag_hold_progress > 0.01:
		var prog_r := Rect2(KITE_ANCHOR.x - 36, KITE_ANCHOR.y - 36, 72, 8)
		c.draw_rect(prog_r.grow(1.5), Color(0.08, 0.08, 0.12))
		c.draw_rect(Rect2(prog_r.position, Vector2(prog_r.size.x * snag_hold_progress, prog_r.size.y)), Color(0.42, 0.98, 0.56))
