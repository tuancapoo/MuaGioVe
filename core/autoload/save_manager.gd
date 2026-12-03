extends Node
## Autoload "SaveManager": Lưu & Tải tiến trình game (Hệ thống 4 – docs/HE_THONG.md).
##
## API chính:
##   SaveManager.save_game()        # ghi user://save.json (an toàn qua save.tmp)
##   SaveManager.load_game()        # đọc → GameState → nạp đúng map + vị trí Minh
##   SaveManager.has_save()         # kiểm tra có file save hợp lệ hay không
##   SaveManager.autosave()         # tự lưu (nếu đang cutscene/minigame/chuyển map thì đợi xong)
##   SaveManager.new_game()         # reset GameState về mặc định, vào chương đầu
##   SaveManager.delete_save()      # xoá file save (nếu cần)

signal game_saved
signal game_loaded

const SAVE_PATH := "user://save.json"
const TMP_PATH := "user://save.tmp"
const MAIN_SCENE_PATH := "res://core/main/main.tscn"
const SETTINGS_SCRIPT := preload("res://ui/settings/settings.gd")
const SAVE_VERSION := 1

var _dialogue_open := false
var _pending_autosave := false
var _pending_load: Dictionary = {}
var _loading := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_connect_signals.call_deferred()


func _connect_signals() -> void:
	if not SceneManager.map_change_finished.is_connected(_on_map_change_finished):
		SceneManager.map_change_finished.connect(_on_map_change_finished)
	if not EventBus.quest_changed.is_connected(_on_gameplay_milestone):
		EventBus.quest_changed.connect(_on_gameplay_milestone)
	if not EventBus.minigame_finished.is_connected(_on_minigame_finished):
		EventBus.minigame_finished.connect(_on_minigame_finished)
	if not EventBus.item_collected.is_connected(_on_item_event):
		EventBus.item_collected.connect(_on_item_event)
	if not EventBus.item_removed.is_connected(_on_item_event):
		EventBus.item_removed.connect(_on_item_event)
	if not GameState.changed.is_connected(_on_game_state_changed):
		GameState.changed.connect(_on_game_state_changed)

	var dlg := get_node_or_null("/root/DialogueManager")
	if dlg:
		if not dlg.dialogue_started.is_connected(_on_dialogue_started):
			dlg.dialogue_started.connect(_on_dialogue_started)
		if not dlg.dialogue_ended.is_connected(_on_dialogue_ended):
			dlg.dialogue_ended.connect(_on_dialogue_ended)

	var mg := get_node_or_null("/root/MinigameManager")
	if mg and not mg.minigame_closed.is_connected(_on_minigame_closed):
		mg.minigame_closed.connect(_on_minigame_closed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if _can_save_now():
			save_game()


# ==============================================================================
# API CÔNG KHAI
# ==============================================================================

## Kiểm tra đã có file save hợp lệ trong user://save.json chưa.
func has_save() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var data := _read_save_dict()
	return not data.is_empty() and not String(data.get("player", {}).get("map", "")).is_empty()


## Lưu toàn bộ GameState + vị trí Minh ra user://save.json (ghi tạm save.tmp rồi đổi tên).
func save_game(show_toast: bool = false) -> bool:
	if not _is_in_gameplay():
		return false

	var payload := _build_save_data()
	if payload.is_empty():
		return false

	var json_text := JSON.stringify(payload, "\t")
	if not _write_atomic(json_text):
		push_error("SaveManager: không ghi được file save (%s)" % SAVE_PATH)
		return false

	_pending_autosave = false
	game_saved.emit()
	if show_toast:
		EventBus.toast_requested.emit("Đã lưu game!")
	return true


## Tự động lưu. Nếu đang cutscene / minigame / hội thoại / chuyển map thì hẹn lưu ngay khi xong.
func autosave() -> void:
	if _loading:
		return
	if _can_save_now():
		save_game(false)
	else:
		_pending_autosave = true


## Đọc user://save.json → khôi phục GameState → nạp đúng map và đặt Minh về đúng vị trí.
func load_game() -> bool:
	var data := _read_save_dict()
	if data.is_empty():
		push_warning("SaveManager: không có file save hợp lệ để tải.")
		return false

	data = _migrate(data)
	var player_info: Dictionary = data.get("player", {})
	var map_id := String(player_info.get("map", ""))
	if map_id.is_empty() or not SceneManager.map_exists(map_id):
		push_error("SaveManager: map lưu '%s' không tồn tại." % map_id)
		return false

	_loading = true
	_pending_autosave = false
	_apply_state_from_dict(data)
	SETTINGS_SCRIPT.apply_saved_settings()

	var main := get_tree().current_scene
	if main != null and main.has_method("load_saved_map"):
		main.load_saved_map(player_info)
		_loading = false
		game_loaded.emit()
		return true

	# Đang ở MainMenu (hoặc scene khác Main): gửi dữ liệu cho Main._ready() nạp trực tiếp.
	_pending_load = player_info.duplicate(true)
	var err := get_tree().change_scene_to_file(MAIN_SCENE_PATH)
	if err != OK:
		_pending_load.clear()
		_loading = false
		push_error("SaveManager: không chuyển được sang %s (err=%d)" % [MAIN_SCENE_PATH, err])
		return false
	return true


## Main._ready() gọi để kiểm tra xem có dữ liệu tải game đang chờ không.
func has_pending_load() -> bool:
	return not _pending_load.is_empty()


## Main._ready() lấy và xoá dữ liệu chờ sau khi tải xong.
func consume_pending_load() -> Dictionary:
	var info := _pending_load.duplicate(true)
	_pending_load.clear()
	return info


## Main._ready() báo đã nạp xong map + đặt xong vị trí Minh.
func notify_load_finished() -> void:
	_loading = false
	game_loaded.emit()


## Bắt đầu game mới: đưa GameState & QuestManager về mặc định rồi vào chương đầu.
func new_game() -> void:
	_loading = false
	_pending_autosave = false
	_pending_load.clear()
	_reset_state()
	SETTINGS_SCRIPT.apply_saved_settings()
	get_tree().change_scene_to_file(MAIN_SCENE_PATH)


## Xoá file save hiện tại trên đĩa.
func delete_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	if FileAccess.file_exists(TMP_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_PATH))


## Thông tin tóm tắt của file save (dùng cho UI nếu cần hiển thị chương / ngày / thời điểm).
func get_save_summary() -> Dictionary:
	var data := _read_save_dict()
	if data.is_empty():
		return {}
	return {
		"saved_at": String(data.get("saved_at", "")),
		"chapter": int(data.get("chapter", 0)),
		"day": int(data.get("day", 1)),
		"time": String(data.get("time", "morning")),
		"map": String(data.get("player", {}).get("map", "")),
	}


# ==============================================================================
# ĐIỀU KIỆN AN TOÀN & SỰ KIỆN TỰ LƯU
# ==============================================================================

func _is_in_gameplay() -> bool:
	var main := get_tree().current_scene
	if main == null or not main.has_method("load_map"):
		return false
	if GameState.current_map.is_empty():
		return false
	var player := get_tree().get_first_node_in_group(&"player")
	return is_instance_valid(player)


func _can_save_now() -> bool:
	if _loading or not _is_in_gameplay():
		return false
	if SceneManager.is_busy():
		return false
	if _dialogue_open:
		return false
	var mg := get_node_or_null("/root/MinigameManager")
	if mg and mg.has_method("is_running") and bool(mg.call("is_running")):
		return false

	var player := get_tree().get_first_node_in_group(&"player")
	if is_instance_valid(player) and "_locks" in player:
		var locks: Dictionary = player._locks
		if locks.has(&"cutscene") or locks.has(&"dialogue") or locks.has(&"transition"):
			return false
	return true


func _flush_pending_autosave() -> void:
	if _pending_autosave and _can_save_now():
		save_game(false)


func _on_map_change_finished(_map_id: String) -> void:
	if _loading:
		return
	autosave()


func _on_gameplay_milestone(_a: Variant = null, _b: Variant = null) -> void:
	if _loading:
		return
	autosave()


func _on_minigame_finished(_id: String, _result: Dictionary) -> void:
	if _loading:
		return
	autosave()


func _on_minigame_closed(_id: String, _result: Dictionary) -> void:
	_flush_pending_autosave.call_deferred()


func _on_item_event(_item_id: StringName) -> void:
	if _loading:
		return
	autosave()


func _on_dialogue_started(_resource: Variant) -> void:
	_dialogue_open = true


func _on_dialogue_ended(_resource: Variant) -> void:
	_dialogue_open = false
	_flush_pending_autosave.call_deferred()


func _on_game_state_changed() -> void:
	if _pending_autosave:
		_flush_pending_autosave.call_deferred()


# ==============================================================================
# ĐÓNG GÓI / KHÔI PHỤC DỮ LIỆU & GHI FILE AN TOÀN
# ==============================================================================

func _build_save_data() -> Dictionary:
	var player := get_tree().get_first_node_in_group(&"player") as Node2D
	if not is_instance_valid(player):
		return {}

	var flip_h := false
	var anim := player.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if anim:
		flip_h = anim.flip_h

	# Không lưu cờ settings.* vào file save gameplay (cài đặt nằm riêng ở user://settings.cfg)
	var clean_flags := {}
	for key in GameState.flags:
		var k := String(key)
		if k.begins_with("settings."):
			continue
		clean_flags[k] = GameState.flags[key]

	var quest_objectives := {}
	var qm := get_node_or_null("/root/QuestManager")
	if qm and "objective_progress" in qm:
		quest_objectives = (qm.objective_progress as Dictionary).duplicate(true)

	return {
		"version": SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(false, false),
		"chapter": int(GameState.chapter),
		"day": int(GameState.day),
		"time": GameState.time,
		"player": {
			"map": GameState.current_map,
			"spawn": "",
			"pos": [player.global_position.x, player.global_position.y],
			"flip_h": flip_h,
		},
		"flags": clean_flags,
		"quests": GameState.quests.duplicate(true),
		"quest_objectives": quest_objectives,
		"inventory": GameState.inventory.duplicate(true),
		"wind_seeds": int(GameState.wind_seeds),
	}


func _apply_state_from_dict(data: Dictionary) -> void:
	_reset_state()

	GameState.chapter = int(data.get("chapter", 1))
	GameState.day = int(data.get("day", 1))

	var time_str := String(data.get("time", "morning"))
	var time_idx := GameState.TIME_NAMES.find(time_str)
	if time_idx >= 0:
		GameState.time_of_day = time_idx as GameState.DayPart
	elif data.has("time_of_day"):
		GameState.time_of_day = clampi(int(data.get("time_of_day", 0)), 0, GameState.TIME_NAMES.size() - 1) as GameState.DayPart

	var player_info: Dictionary = data.get("player", {})
	GameState.current_map = String(player_info.get("map", ""))

	var raw_flags: Variant = data.get("flags", {})
	if raw_flags is Dictionary:
		for k in (raw_flags as Dictionary):
			GameState.flags[String(k)] = _normalize_json_value((raw_flags as Dictionary)[k])

	var raw_quests: Variant = data.get("quests", {})
	if raw_quests is Dictionary:
		for k in (raw_quests as Dictionary):
			GameState.quests[String(k)] = String((raw_quests as Dictionary)[k])

	var raw_inv: Variant = data.get("inventory", {})
	if raw_inv is Dictionary:
		for k in (raw_inv as Dictionary):
			var count := int((raw_inv as Dictionary)[k])
			if count > 0:
				GameState.inventory[String(k)] = count

	GameState.wind_seeds = int(data.get("wind_seeds", 0))

	var qm := get_node_or_null("/root/QuestManager")
	if qm and "objective_progress" in qm:
		qm.objective_progress.clear()
		var raw_obj: Variant = data.get("quest_objectives", {})
		if raw_obj is Dictionary:
			for k in (raw_obj as Dictionary):
				qm.objective_progress[String(k)] = bool((raw_obj as Dictionary)[k])

	GameState.time_changed.emit()
	GameState.changed.emit()


func _reset_state() -> void:
	GameState.chapter = 0
	GameState.day = 1
	GameState.time_of_day = GameState.DayPart.MORNING
	GameState.current_map = ""
	GameState.flags.clear()
	GameState.quests.clear()
	GameState.wind_seeds = 0
	GameState.inventory.clear()
	GameState.pipe_minigame_pending = false

	var qm := get_node_or_null("/root/QuestManager")
	if qm and "objective_progress" in qm:
		qm.objective_progress.clear()


## JSON đọc số nguyên thành float (vd 4.0) → chuyển lại int nếu là số tròn.
func _normalize_json_value(val: Variant) -> Variant:
	if val is float:
		var f: float = val
		if is_equal_approx(f, roundf(f)):
			return int(roundf(f))
		return f
	if val is Dictionary:
		var out := {}
		for k in (val as Dictionary):
			out[String(k)] = _normalize_json_value((val as Dictionary)[k])
		return out
	if val is Array:
		var arr: Array = []
		for item in (val as Array):
			arr.append(_normalize_json_value(item))
		return arr
	return val


## Nâng cấp cấu trúc save cũ nếu sau này tăng SAVE_VERSION.
func _migrate(data: Dictionary) -> Dictionary:
	var ver := int(data.get("version", 1))
	if ver < SAVE_VERSION:
		data["version"] = SAVE_VERSION
	return data


func _read_save_dict() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return {}
	var raw := FileAccess.get_file_as_string(SAVE_PATH)
	if raw.strip_edges().is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		return parsed
	return {}


## Ghi ra save.tmp rồi đổi tên thành save.json để tránh hỏng file khi tắt máy đột ngột.
func _write_atomic(content: String) -> bool:
	var file := FileAccess.open(TMP_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(content)
	file.flush()
	file.close()

	var abs_tmp := ProjectSettings.globalize_path(TMP_PATH)
	var abs_save := ProjectSettings.globalize_path(SAVE_PATH)
	var err := DirAccess.rename_absolute(abs_tmp, abs_save)
	if err != OK:
		# Trên Windows, rename có thể báo lỗi nếu đích đang tồn tại → xoá đích rồi đổi tên lại.
		if FileAccess.file_exists(SAVE_PATH):
			DirAccess.remove_absolute(abs_save)
		err = DirAccess.rename_absolute(abs_tmp, abs_save)
	return err == OK
