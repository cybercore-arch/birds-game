class_name Hud
extends CanvasLayer
## HUD: режим, скорость, высота, полоски здоровья и выносливости, подсказка по управлению.

var bird: Bird

var _status := Label.new()
var _help := Label.new()
var _bars := Control.new()

const HELP_TEXT := """Земля: WASD - ходьба, Shift - бег, Space - прыжок
Ctrl (держать) - крылья: мышь вниз = взмах, мышь влево/вправо = крен, ЛКМ/Q и ПКМ/E - только левое/правое крыло
В воздухе: W - раскрыть крылья (нос вверх, торможение), S - сложить крылья (пике, разгон), A/D - подруливание с Ctrl
Отпустил Ctrl в воздухе - автополёт: летит туда, куда смотрит камера. F - вкл/выкл авто-взмахи
F1 - панель настройки физики    1 / 2 - колибри / орёл    R - на старт    Esc - освободить мышь"""


func _ready() -> void:
	_status.position = Vector2(16.0, 12.0)
	_style(_status, 20, 6)
	add_child(_status)
	_help.position = Vector2(16.0, 586.0)
	_help.text = HELP_TEXT
	_style(_help, 14, 4)
	add_child(_help)
	_bars.position = Vector2(16.0, 70.0)
	_bars.draw.connect(_draw_bars)
	add_child(_bars)


func _style(label: Label, size: int, outline: int) -> void:
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", outline)


func _process(_delta: float) -> void:
	if bird == null or bird.data == null:
		return
	var flap_text := ""
	if bird.mode == Bird.Mode.AUTO:
		flap_text = " | авто-взмахи %s" % ("вкл" if bird.auto_flap and not bird.exhausted else "выкл")
	if bird.stalled and bird.mode != Bird.Mode.GROUND:
		flap_text += " | СРЫВ"
	_status.text = "%s | %s | скорость %d м/с | высота %d м%s" % [
		bird.data.display_name,
		Bird.MODE_NAMES[bird.mode],
		roundi(bird.velocity.length()),
		roundi(bird.global_position.y),
		flap_text]
	_bars.queue_redraw()


func _draw_bars() -> void:
	if bird == null or bird.data == null:
		return
	_bar(0.0, bird.health / bird.data.max_health, Color(0.85, 0.2, 0.2))
	var stamina_color := Color(0.9, 0.55, 0.15) if bird.exhausted else Color(0.95, 0.85, 0.25)
	_bar(18.0, bird.stamina / bird.data.stamina_max, stamina_color)


func _bar(y: float, fraction: float, color: Color) -> void:
	_bars.draw_rect(Rect2(0.0, y, 220.0, 12.0), Color(0.0, 0.0, 0.0, 0.55))
	_bars.draw_rect(Rect2(1.0, y + 1.0, 218.0 * clampf(fraction, 0.0, 1.0), 10.0), color)
