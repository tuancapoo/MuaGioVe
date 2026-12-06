extends Node2D
## Hiển thị cây dừa có cánh diều mắc trên ngọn trước khi gỡ, và cây dừa sạch sau khi gỡ xong.

@onready var stuck_sprite: Sprite2D = $StuckSprite
@onready var clean_sprite: Sprite2D = $CleanSprite


func _ready() -> void:
	GameState.changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	var rescued := GameState.has_flag("ch2.kite_rescued")
	if stuck_sprite:
		stuck_sprite.visible = not rescued
	if clean_sprite:
		clean_sprite.visible = rescued
