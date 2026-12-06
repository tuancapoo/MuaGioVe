extends Node
## Mở đầu Chương 2 trong phòng ngủ Minh (sau khi kết thúc Chương 1 ở living_room):
## Minh thức dậy vào buổi sáng Chương 2, tự nhủ ra phòng khách chào Ông Nội.

const DIALOGUE_PATH := "res://data/dialogues/ch2_story.dialogue"
const FLAG_CH2_MORNING := "ch2.morning_done"


func _ready() -> void:
	if GameState.chapter != 2 or GameState.has_flag(FLAG_CH2_MORNING):
		return
	call_deferred("_run_morning")


func _run_morning() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return

	var player := get_tree().get_first_node_in_group(&"player") as Player
	if player:
		player.lock(&"ch2_morning")
		player.anim.flip_h = false

	await get_tree().create_timer(0.55).timeout
	if not is_inside_tree():
		return

	var dlg := _load_dialogue()
	if dlg:
		DialogueManager.show_dialogue_balloon(dlg, "ch2_morning_wakeup")
		await DialogueManager.dialogue_ended

	if not is_inside_tree():
		return

	GameState.set_flag(FLAG_CH2_MORNING, true)
	if is_instance_valid(player):
		player.unlock(&"ch2_morning")


func _load_dialogue() -> DialogueResource:
	if FileAccess.file_exists(DIALOGUE_PATH):
		var raw := FileAccess.get_file_as_string(DIALOGUE_PATH)
		if not raw.is_empty():
			return DialogueManager.create_resource_from_text(raw)
	if ResourceLoader.exists(DIALOGUE_PATH):
		return load(DIALOGUE_PATH) as DialogueResource
	return null
