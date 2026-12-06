class_name Hud
extends CanvasLayer
## Простой HUD: режим, скорость, высота и подсказка по управлению.

var bird: Bird

var _status := Label.new()
var _help := Label.new()

const HELP_TEXT := """Земля: WASD - ходьба, Shift - бег, Space - прыжок
Ctrl (держать) - крылья: мышь вниз = взмах, мышь влево/вправо = крен,
  ЛКМ/Q - только левое крыло, ПКМ/E - только правое, W/S - нос вниз/вверх
Отпустил Ctrl в воздухе - автополёт: летит куда смотрит камера, W/S - скорость
1 / 2 - колибри / орёл    R - вернуться на старт    Esc - мышь"""


func _ready() -> void:
	_status.position = Vector2(16.0, 12.0)
	_status.add_theme_font_size_override("font_size", 20)
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 6)
	add_child(_status)
	_help.position = Vector2(16.0, 620.0)
	_help.text = HELP_TEXT
	_help.add_theme_font_size_override("font_size", 14)
	_help.add_theme_color_override("font_outline_color", Color.BLACK)
	_help.add_theme_constant_override("outline_size", 4)
	add_child(_help)


func _process(_delta: float) -> void:
	if bird == null or bird.data == null:
		return
	_status.text = "%s | %s | скорость %d м/с | высота %d м" % [
		bird.data.display_name,
		Bird.MODE_NAMES[bird.mode],
		roundi(bird.velocity.length()),
		roundi(bird.global_position.y)]
