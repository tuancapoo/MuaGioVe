extends Node
## Khi Minh bước ra khu xóm (nha_minh_va_an) lần đầu ở Chương 2:
## An xuất hiện chào buổi sáng và cùng Minh đi làm quen hàng xóm (npc.an.following = true).

const DIALOGUE_PATH := "res://data/dialogues/ch2_story.dialogue"
const FLAG_MET_AN_CH2 := "ch2.met_an"


func _ready() -> void:
	if GameState.chapter != 2 or GameState.has_flag(FLAG_MET_AN_CH2):
		return
	call_deferred("_run_greeting")


func _run_greeting() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return

	var player := get_tree().get_first_node_in_group(&"player") as Player
	var an_npc := get_parent().get_node_or_null("NPCs/AnCh2Greet") as Node2D
	if player:
		player.lock(&"ch2_an_greeting")
		player.anim.flip_h = true
	if an_npc:
		var spr := an_npc.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
		if spr:
			spr.flip_h = false

	await get_tree().create_timer(0.45).timeout
	if not is_inside_tree():
		return

	var dlg := _load_dialogue()
	if dlg:
		DialogueManager.show_dialogue_balloon(dlg, "ch2_an_join")
		await DialogueManager.dialogue_ended

	if not is_inside_tree():
		return

	GameState.set_flag(FLAG_MET_AN_CH2, true)
	GameState.npc_set("an", "following", true)
	if is_instance_valid(player):
		player.unlock(&"ch2_an_greeting")


func _load_dialogue() -> DialogueResource:
	if FileAccess.file_exists(DIALOGUE_PATH):
		var raw := FileAccess.get_file_as_string(DIALOGUE_PATH)
		if not raw.is_empty():
			return DialogueManager.create_resource_from_text(raw)
	if ResourceLoader.exists(DIALOGUE_PATH):
		return load(DIALOGUE_PATH) as DialogueResource
	return null
