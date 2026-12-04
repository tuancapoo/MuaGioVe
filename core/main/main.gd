extends Node2D
## Scene khởi chạy: nạp map hiện tại và đặt Minh vào đó.
## Đổi map trong game: SceneManager.change_map(map_id, spawn).

@export var start_map: PackedScene = preload("res://world/areas/phong_minh_o_thanh_pho/phong_minh_o_thanh_pho.tscn")
## Bạn đồng hành sống xuyên suốt khi đổi map (con của World, không thuộc map nào).
## Chỉ hiện / đi theo khi cờ npc.an.following = true.
@export var companion_scene: PackedScene = preload("res://gameplay/companion/an_companion.tscn")

## Giao diện tạo sẵn khi vào game (không đặt trong main.tscn để tránh sửa chung 1 scene)
const UI_SCRIPTS := [
	preload("res://ui/action_wheel/action_wheel.gd"),   # vòng chọn Xem / Nhặt / Dùng đồ
	preload("res://ui/inventory/inventory_panel.gd"),   # Túi đồ (Tab)
	preload("res://ui/hud/toast.gd"),                   # thông báo góc màn hình
	preload("res://ui/hud/quest_hud.gd"),               # ô nhiệm vụ góc trên trái
	preload("res://ui/mash_bar/mash_bar.gd"),           # thanh "bấm E liên tục" (hái dưa…)
	preload("res://ui/hud/controls_popup.gd"),          # hướng dẫn nút chơi (H)
	preload("res://ui/menu/pause_menu.gd"),             # menu tạm dừng (Esc)
]
const AN_CHASE_GUIDE_SCRIPT := preload("res://gameplay/companion/an_chase_guide.gd")

@onready var world: Node2D = $World
@onready var player: Player = $Player

var map_node: GameMap
var companion: Node2D


func _ready() -> void:
	for script in UI_SCRIPTS:
		var ui: Node = script.new()
		ui.name = script.resource_path.get_file().get_basename().to_pascal_case()
		add_child(ui)
	if companion_scene:
		companion = companion_scene.instantiate()
		world.add_child(companion)
	var chase_guide: Node2D = AN_CHASE_GUIDE_SCRIPT.new()
	world.add_child(chase_guide)
	if SaveManager.has_pending_load():
		var saved_player := SaveManager.consume_pending_load()
		load_saved_map(saved_player)
		SaveManager.notify_load_finished()
		return

	var is_ch0 := start_map != null and start_map.resource_path.ends_with("phong_minh_o_thanh_pho.tscn")
	var is_ch1_morning := start_map != null and start_map.resource_path.ends_with("phong_ngu_minh.tscn")
	GameState.chapter = 0 if is_ch0 else 1
	GameState.npc_set("an", "following", not is_ch0 and not is_ch1_morning)
	load_map(start_map)


## SceneManager gọi hàm này khi đổi map. spawn = tên Marker2D trong "Spawns/" của map mới.
func load_map(scene: PackedScene, spawn: String = "") -> void:
	if map_node:
		world.remove_child(map_node)
		map_node.queue_free()
	map_node = scene.instantiate() as GameMap
	world.add_child(map_node)
	map_node.place_player(player, spawn)
	if companion:
		companion.get_node("Follower").snap_behind()


## SaveManager gọi hàm này để nạp đúng map và đặt Minh về đúng vị trí đã lưu.
func load_saved_map(player_info: Dictionary) -> void:
	var map_id := String(player_info.get("map", ""))
	var path := SceneManager.MAP_PATH % [map_id, map_id]
	if not ResourceLoader.exists(path):
		push_error("Main.load_saved_map: không tìm thấy map '%s'" % path)
		load_map(start_map)
		return
	var spawn := String(player_info.get("spawn", ""))
	load_map(load(path) as PackedScene, spawn)
	var pos_arr: Variant = player_info.get("pos", [])
	if pos_arr is Array and (pos_arr as Array).size() >= 2:
		player.global_position = Vector2(float(pos_arr[0]), float(pos_arr[1]))
		player.velocity = Vector2.ZERO
	if player_info.has("flip_h") and player.anim:
		player.anim.flip_h = bool(player_info["flip_h"])
	if player.camera:
		player.camera.reset_smoothing()
	if companion:
		companion.get_node("Follower").snap_behind()


func _unhandled_input(event: InputEvent) -> void:
	# Phím thử (chỉ bản debug): F2 bật / tắt An đi theo, F9 lưu game thủ công.
	if OS.is_debug_build() and event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F2:
			GameState.npc_set("an", "following", not GameState.npc_get("an", "following", false))
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_F9:
			SaveManager.save_game(true)
			get_viewport().set_input_as_handled()
