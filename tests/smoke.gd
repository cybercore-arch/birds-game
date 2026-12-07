extends SceneTree
## Проверка физики без окна:
##   godot --headless --fixed-fps 60 --path . --script res://tests/smoke.gd
##   godot --headless --fixed-fps 60 --path . --script res://tests/smoke.gd -- eagle
##
## Прогоняет сценарии для каждой птицы, печатает измерения и проверяет,
## что нет бесплатного разгона, планирование работает, срыв выправляется, удары ранят.
## Код выхода 1, если хоть одна проверка не прошла.

class ScriptedController:
	extends BirdController
	var fn: Callable
	var frame := 0
	func poll(intent: BirdIntent) -> void:
		intent.move = Vector2.ZERO
		intent.run = false
		intent.jump = false
		intent.wings = false
		intent.wing_left = false
		intent.wing_right = false
		intent.mouse_delta = Vector2.ZERO
		intent.nose_up = false
		intent.nose_down = false
		intent.boost = false
		intent.brake = false
		intent.toggle_auto_flap = false
		intent.aim_yaw = 0.0
		intent.aim_pitch = CameraRig.NEUTRAL_PITCH
		frame += 1
		if fn.is_valid():
			fn.call(frame, intent)

const FLY_START := Vector3(150.0, 100.0, 160.0)   ## открытое место, ничто не мешает лететь на -Z

var main_node: Node3D
var ctrl := ScriptedController.new()
var scenarios: Array[Dictionary] = []
var queue: Array = []        ## пары [индекс птицы, сценарий]
var current: Dictionary = {}
var current_bird := 0
var frames := 0
var samples: Array = []
var modes_seen := {}
var crashed_impact := 0.0
var died_flag := false
var failures := 0
var checks := 0
var started := false


func _initialize() -> void:
	main_node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_node)

	scenarios = [
		{"name": "takeoff", "frames": 600, "fn": _fn_takeoff},
		{"name": "glide без авто-взмахов", "frames": 900, "fn": _fn_idle, "auto_flap": false, "fly": 1.0},
		{"name": "glide с авто-взмахами", "frames": 600, "fn": _fn_idle, "auto_flap": true, "fly": 1.0},
		{"name": "пикирование (Shift)", "frames": 600, "fn": _fn_dive, "auto_flap": true, "fly": 1.0},
		{"name": "разгон с малой скорости", "frames": 360, "fn": _fn_idle, "auto_flap": false, "fly": 0.7},
		{"name": "срыв и выход из него", "frames": 420, "fn": _fn_idle, "auto_flap": false, "vel": Vector3(0, 0, -3), "pitch": 0.5},
		{"name": "поворот на 90", "frames": 480, "fn": _fn_turn, "auto_flap": true, "fly": 1.0},
		{"name": "удар о землю", "frames": 240, "fn": _fn_idle, "auto_flap": false, "vel": Vector3(0, -30, -5), "pitch": -1.2, "above_ground": 12.0},
		{"name": "выносливость кончается", "frames": 900, "fn": _fn_exhaust, "auto_flap": true, "fly": 1.0},
		{"name": "восходящий поток", "frames": 120, "fn": _fn_idle, "auto_flap": false, "thermal": true},
	]
	var only: Array = OS.get_cmdline_user_args()
	var bird_indices := [0, 1]
	if "eagle" in only:
		bird_indices = [1]
	elif "hummingbird" in only:
		bird_indices = [0]
	for b in bird_indices:
		for s in scenarios:
			queue.append([b, s])


func _process(_delta: float) -> bool:
	frames += 1
	if frames < 3:
		return false     # даём миру достроиться
	var bird: Bird = main_node.bird

	if current.is_empty():
		if queue.is_empty():
			print("\n=== проверок: %d, провалено: %d ===" % [checks, failures])
			quit(1 if failures > 0 else 0)
			return true
		_begin(queue.pop_front())
		return false

	_record(bird)
	if ctrl.frame >= current["frames"]:
		_finish(bird)
		current = {}
	return false


func _begin(item: Array) -> void:
	current_bird = item[0]
	current = item[1]
	var bird: Bird = main_node.bird
	main_node._select_bird(current_bird)
	bird.controller = ctrl
	if not bird.crashed.is_connected(_on_crashed):
		bird.crashed.connect(_on_crashed)
		bird.died.connect(_on_died)
	ctrl.fn = current["fn"]
	ctrl.frame = 0
	samples.clear()
	modes_seen.clear()
	crashed_impact = 0.0
	died_flag = false
	bird.auto_flap = current.get("auto_flap", true)

	if current.has("fly") or current.has("vel") or current.has("thermal"):
		var pos := FLY_START
		var world: World = main_node.world
		if current.has("above_ground"):
			pos.y = world.height_at(pos.x, pos.z) + current["above_ground"]
		if current.has("thermal"):
			var t: Vector4 = world.thermals[0]
			pos = Vector3(t.x, world.height_at(t.x, t.y) + 40.0, t.y + 6.0)
		bird.global_position = pos
		bird.yaw = 0.0
		bird.pitch = current.get("pitch", 0.0)
		var v: Vector3 = Vector3.ZERO
		if current.has("fly"):
			var cruise: float = (bird.data.cruise_speed if current["fly"] >= 1.0 else bird.data.glide_speed * 0.7)
			v = Vector3(0, 0, -cruise)
		else:
			v = current.get("vel", Vector3.ZERO)
		if current.has("thermal"):
			v = Vector3(0, 0, -bird.data.glide_speed)
		bird.velocity = v
	print("\n--- %s | %s ---" % [bird.data.display_name, current["name"]])


func _record(bird: Bird) -> void:
	modes_seen[Bird.MODE_NAMES[bird.mode]] = true
	var t := ctrl.frame / 60.0
	samples.append({
		"t": t, "mode": bird.mode, "y": bird.global_position.y,
		"speed": bird.velocity.length(), "vy": bird.velocity.y,
		"stamina": bird.stamina, "health": bird.health,
		"yaw": bird.yaw, "roll": bird.roll, "pos": bird.global_position,
	})
	if ctrl.frame % 60 == 0:
		print("t=%4.1f %-9s y=%6.1f speed=%5.1f vy=%5.1f stamina=%5.1f hp=%5.1f yaw=%5.2f roll=%5.2f" % [
			t, Bird.MODE_NAMES[bird.mode], bird.global_position.y, bird.velocity.length(),
			bird.velocity.y, bird.stamina, bird.health, bird.yaw, bird.roll])


func _on_crashed(impact: float) -> void:
	crashed_impact = maxf(crashed_impact, impact)


func _on_died() -> void:
	died_flag = true


func _finish(bird: Bird) -> void:
	var d := bird.data
	var first: Dictionary = samples[0]
	var last: Dictionary = samples[samples.size() - 1]
	var max_speed := 0.0
	var min_y := 1e9
	var max_y := -1e9
	var max_roll := 0.0
	for s in samples:
		max_speed = maxf(max_speed, s["speed"])
		min_y = minf(min_y, s["y"])
		max_y = maxf(max_y, s["y"])
		max_roll = maxf(max_roll, absf(s["roll"]))
	var cap := d.glide_speed * 2.6
	match current["name"]:
		"takeoff":
			_check("взлетает (высота над стартом > 15 м)", max_y - first["y"] > 15.0, "набрал %.1f м" % (max_y - first["y"]))
			_check("скорость не выше предела", max_speed <= cap + 0.01, "макс %.1f" % max_speed)
			var liftoff_speed := -1.0
			for s in samples:
				if s["y"] - first["y"] > 3.0:
					liftoff_speed = s["speed"]
					break
			var can_hover: bool = d.max_flap_accel * d.flap_lift_ratio > 9.8
			if can_hover:
				_check("умеет зависать: отрывается почти с места", liftoff_speed >= 0.0, "скорость при отрыве %.1f" % liftoff_speed)
			else:
				_check("не умеет зависать: нужен разбег (скорость при отрыве >= 5)", liftoff_speed >= 5.0, "скорость при отрыве %.1f" % liftoff_speed)
		"glide без авто-взмахов":
			_check("не разгоняется бесплатно (макс скорость <= начальной + 0.5)", max_speed <= first["speed"] + 0.5, "начало %.1f макс %.1f" % [first["speed"], max_speed])
			_check("скорость падает до скорости планирования", last["speed"] < first["speed"], "в конце %.1f" % last["speed"])
			var mid: Dictionary = samples[samples.size() - 420]
			var sink: float = (mid["y"] - last["y"]) / (last["t"] - mid["t"])
			_check("в установившемся планировании снижается умеренно (0.5..4 м/с)", sink > 0.5 and sink < 4.0, "%.2f м/с на скорости %.1f" % [sink, last["speed"]])
			_check("не срывается", not modes_seen.has("Падение"), str(modes_seen.keys()))
		"glide с авто-взмахами":
			var drop: float = first["y"] - last["y"]
			_check("держит высоту (потеря < 12 м за 10 с)", drop < 12.0, "потеря %.1f м" % drop)
			_check("скорость около крейсерской (±5)", absf(last["speed"] - d.cruise_speed) < 5.0, "в конце %.1f, крейсер %.1f" % [last["speed"], d.cruise_speed])
			_check("не разгоняется выше крейсерской больше чем на 2", max_speed <= d.cruise_speed + 2.0, "макс %.1f" % max_speed)
			_check("тратит выносливость", last["stamina"] < d.stamina_max - 5.0, "осталось %.1f" % last["stamina"])
		"пикирование (Shift)":
			_check("пикирование разгоняет выше крейсерской", max_speed > d.cruise_speed + 5.0, "макс %.1f" % max_speed)
			_check("предел скорости соблюдается", max_speed <= cap + 0.01, "макс %.1f, предел %.1f" % [max_speed, cap])
			_check("высота платится за скорость", min_y < first["y"] - 15.0, "минимум %.1f" % min_y)
		"разгон с малой скорости":
			_check("без взмахов разгон идёт только за счёт высоты (скорость не больше скорости планирования)", max_speed <= d.glide_speed + 1.0, "начало %.1f макс %.1f, планирование %.1f" % [first["speed"], max_speed, d.glide_speed])
		"срыв и выход из него":
			_check("попадает в режим падения", modes_seen.has("Падение"), str(modes_seen.keys()))
			_check("выходит из срыва в автополёт", last["mode"] == Bird.Mode.AUTO or last["mode"] == Bird.Mode.GROUND, Bird.MODE_NAMES[last["mode"]])
			_check("теряет не больше 90 м", first["y"] - min_y < 90.0, "потеря %.1f" % (first["y"] - min_y))
		"поворот на 90":
			var turned: float = absf(wrapf(last["yaw"] - first["yaw"], -PI, PI))
			_check("поворачивает примерно на заданный угол (±0.3 рад)", absf(turned - 1.5) < 0.3, "повернул %.2f рад" % turned)
			_check("кренится при повороте (> 0.25 рад)", max_roll > 0.25, "макс крен %.2f" % max_roll)
			_check("не теряет больше 30 м", first["y"] - min_y < 30.0, "потеря %.1f" % (first["y"] - min_y))
			_check("скорость в разумных пределах", max_speed <= d.cruise_speed + 5.0, "макс %.1f" % max_speed)
		"удар о землю":
			_check("удар зафиксирован", crashed_impact > d.crash_speed, "сила %.1f" % crashed_impact)
			_check("здоровье упало или птица погибла", last["health"] < d.max_health or died_flag, "hp %.1f" % last["health"])
			_check("оглушение включалось", modes_seen.has("Оглушён"), str(modes_seen.keys()))
		"выносливость кончается":
			var min_stamina := 1e9
			for s in samples:
				min_stamina = minf(min_stamina, s["stamina"])
			_check("выносливость доходит до нуля при форсаже", min_stamina <= 0.5, "минимум %.1f" % min_stamina)
		"восходящий поток":
			var gain: float = last["y"] - first["y"]
			var best := 0.0
			for s in samples:
				best = maxf(best, s["vy"])
			_check("в потоке есть подъём (вертикальная скорость > 0)", best > 0.0, "макс vy %.2f, прирост высоты %.1f" % [best, gain])


func _check(label: String, ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("  [%s] %s  (%s)" % ["OK" if ok else "FAIL", label, detail])


# --- сценарии ------------------------------------------------------------------

func _fn_idle(_frame: int, _i: BirdIntent) -> void:
	pass


func _fn_takeoff(frame: int, i: BirdIntent) -> void:
	if frame < 30:
		return
	i.wings = true
	if frame == 30:
		i.jump = true
	# серия взмахов: 4 тика мышь вниз, 4 тика вверх
	var phase := (frame - 30) % 8
	i.mouse_delta = Vector2(0, 30) if phase < 4 else Vector2(0, -30)
	i.nose_up = frame > 120 and frame <= 135


func _fn_dive(frame: int, i: BirdIntent) -> void:
	if frame > 60 and frame <= 300:
		i.nose_down = true


func _fn_turn(_frame: int, i: BirdIntent) -> void:
	i.aim_yaw = 1.5


func _fn_exhaust(frame: int, i: BirdIntent) -> void:
	i.boost = true
	i.nose_up = frame > 600
