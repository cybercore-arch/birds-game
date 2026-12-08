class_name Tuner
extends CanvasLayer
## Панель настройки физики прямо в игре (F1). Мышь остаётся захваченной, управление с клавиатуры:
##   F1 - показать/скрыть            Up/Down - выбрать параметр
##   Left/Right - изменить (Shift - быстрее)    PageUp/PageDown - прыжок по группам
##   Backspace - сбросить параметр   Delete - сбросить все    C - скопировать изменённое в буфер
## Правки идут в рабочую копию BirdData, файлы .tres не меняются: итоговые числа скопируй (C)
## и пришли, я внесу их в игру.

const VISIBLE_ROWS := 15

var bird: Bird

var _label := Label.new()
var _bg := ColorRect.new()
var _rows: Array[Dictionary] = []   ## {name, group}
var _selected := 0
var _data: BirdData
var _note := ""
var _note_time := 0.0


func _ready() -> void:
	layer = 5
	visible = false
	_bg.color = Color(0.0, 0.0, 0.0, 0.62)
	_bg.position = Vector2(860.0, 8.0)
	_bg.size = Vector2(410.0, 520.0)
	add_child(_bg)
	_label.position = Vector2(870.0, 12.0)
	_label.add_theme_font_size_override("font_size", 13)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 3)
	add_child(_label)


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed:
		return
	var key: int = event.physical_keycode
	if key == KEY_F1 and not event.echo:
		visible = not visible
		_refresh_rows()
		get_viewport().set_input_as_handled()
		return
	if not visible:
		return
	var handled := true
	match key:
		KEY_UP:
			_selected = (_selected - 1 + _rows.size()) % _rows.size()
		KEY_DOWN:
			_selected = (_selected + 1) % _rows.size()
		KEY_PAGEUP:
			_jump_group(-1)
		KEY_PAGEDOWN:
			_jump_group(1)
		KEY_LEFT:
			_change(-1.0)
		KEY_RIGHT:
			_change(1.0)
		KEY_BACKSPACE:
			_reset_one()
		KEY_DELETE:
			_reset_all()
		KEY_C:
			_copy()
		_:
			handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _refresh_rows() -> void:
	_rows.clear()
	if bird == null or bird.data == null:
		return
	_data = bird.data
	var group := ""
	for prop in _data.get_property_list():
		if prop["usage"] & PROPERTY_USAGE_GROUP:
			group = prop["name"]
			continue
		if prop["type"] != TYPE_FLOAT or not (prop["usage"] & PROPERTY_USAGE_EDITOR):
			continue
		if group == "Внешний вид":
			continue
		_rows.append({"name": prop["name"], "group": group})
	_selected = clampi(_selected, 0, maxi(_rows.size() - 1, 0))


func _jump_group(dir: int) -> void:
	if _rows.is_empty():
		return
	var g: String = _rows[_selected]["group"]
	var i := _selected
	while true:
		i += dir
		if i < 0 or i >= _rows.size():
			return
		if _rows[i]["group"] != g:
			g = _rows[i]["group"]
			# при движении вверх встаём на первый параметр группы
			while dir < 0 and i > 0 and _rows[i - 1]["group"] == g:
				i -= 1
			_selected = i
			return


func _default_of(prop: String) -> float:
	var path: String = _data.get_meta("source_path", "")
	if path != "":
		var original: Resource = load(path)
		return float(original.get(prop))
	return float(_data.get(prop))


func _change(dir: float) -> void:
	if _rows.is_empty():
		return
	var prop: String = _rows[_selected]["name"]
	var v: float = _data.get(prop)
	var step := maxf(absf(v) * 0.05, 0.01)
	if Input.is_physical_key_pressed(KEY_SHIFT):
		step *= 4.0
	_data.set(prop, snappedf(v + dir * step, 0.001))


func _reset_one() -> void:
	if _rows.is_empty():
		return
	var prop: String = _rows[_selected]["name"]
	_data.set(prop, _default_of(prop))


func _reset_all() -> void:
	for r in _rows:
		_data.set(r["name"], _default_of(r["name"]))
	_say("Всё сброшено")


func _copy() -> void:
	var lines: PackedStringArray = []
	for r in _rows:
		var v: float = _data.get(r["name"])
		if not is_equal_approx(v, _default_of(r["name"])):
			lines.append("%s = %s" % [r["name"], str(snappedf(v, 0.001))])
	var text := "# %s\n%s" % [_data.display_name, "\n".join(lines)]
	DisplayServer.clipboard_set(text)
	print(text)
	_say("Скопировано в буфер: %d параметров" % lines.size())


func _say(text: String) -> void:
	_note = text
	_note_time = 2.5


func _process(delta: float) -> void:
	if not visible or bird == null or bird.data == null:
		return
	if bird.data != _data:
		_refresh_rows()
	_note_time = maxf(_note_time - delta, 0.0)
	var b := bird
	var sink := -b.velocity.y
	var horizontal := Vector2(b.velocity.x, b.velocity.z).length()
	var quality := horizontal / sink if sink > 0.3 else 0.0
	var t := "ФИЗИКА %s   (F1 скрыть)\n" % _data.display_name
	t += "v %.1f м/с  α %.1f°  β %.1f°  g %.2f  крылья %.2f%s\n" % [
		b.velocity.length(), rad_to_deg(b.aoa), rad_to_deg(b.beta), b.load_g, b.spread,
		"  СРЫВ" if b.stalled else ""]
	t += "верт. %.1f м/с  качество %s\n" % [b.velocity.y, ("%.1f:1" % quality) if quality > 0.0 else "-"]
	t += "↑↓ выбор  ←→ значение (Shift быстрее)  PgUp/PgDn группа\nBackspace сброс  Del сброс всех  C копировать\n\n"
	var first := clampi(_selected - VISIBLE_ROWS / 2, 0, maxi(_rows.size() - VISIBLE_ROWS, 0))
	var last_group := ""
	for i in range(first, mini(first + VISIBLE_ROWS, _rows.size())):
		var r := _rows[i]
		if r["group"] != last_group:
			last_group = r["group"]
			t += "— %s —\n" % last_group
		var v: float = _data.get(r["name"])
		var changed := not is_equal_approx(v, _default_of(r["name"]))
		t += "%s %-22s %8s%s\n" % [">" if i == _selected else " ", r["name"], str(snappedf(v, 0.001)), " *" if changed else ""]
	if _note_time > 0.0:
		t += "\n" + _note
	_label.text = t
