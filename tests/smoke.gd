extends SceneTree
## Проверка физики без окна:
##   godot --headless --fixed-fps 60 --path . --script res://tests/smoke.gd
##   godot --headless --fixed-fps 60 --path . --script res://tests/smoke.gd -- eagle
##
## Прогоняет сценарии для каждой птицы, печатает измерения и проверяет,
## что полёт управляем: взлёт, крейсер, разгон и торможение, повороты, набор высоты и пике, рывок, выносливость, удары.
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
		intent.jump_held = false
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


func _initialize() -> void:
	main_node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_node)
	scenarios = [
		{"name": "взлёт", "for": "plane", "frames": 300, "fn": _fn_takeoff},
		{"name": "крейсер", "for": "plane", "frames": 360, "fn": _fn_idle, "fly": true},
		{"name": "разгон (W)", "for": "plane", "frames": 360, "fn": _fn_sprint, "fly": true},
		{"name": "торможение (S)", "for": "plane", "frames": 360, "fn": _fn_brake, "fly": true},
		{"name": "взмахи в воздухе (Ctrl)", "for": "plane", "frames": 360, "fn": _fn_flap, "fly": true},
		{"name": "поворот на 90", "for": "plane", "frames": 300, "fn": _fn_turn, "fly": true},
		{"name": "набор высоты", "for": "plane", "frames": 480, "fn": _fn_climb, "fly": true},
		{"name": "пикирование", "for": "plane", "frames": 240, "fn": _fn_dive, "fly": true},
		{"name": "падение и выход", "for": "plane", "frames": 420, "fn": _fn_idle, "vel": Vector3(0, 0, -3), "pitch": 0.5},
		{"name": "рывок в сторону (E)", "frames": 120, "fn": _fn_dash, "fly": true},
		{"name": "рывок вперёд (Shift)", "for": "plane", "frames": 180, "fn": _fn_burst, "fly": true},
		{"name": "выносливость кончается", "for": "plane", "frames": 1000, "fn": _fn_exhaust, "fly": true},
		{"name": "удар о землю", "for": "plane", "frames": 240, "fn": _fn_dive, "fly": true, "above_ground": 60.0},
		{"name": "восходящий поток", "for": "plane", "frames": 120, "fn": _fn_idle, "thermal": true},
		{"name": "вертолёт: старт с земли", "for": "heli", "frames": 180, "fn": _fn_heli_up},
		{"name": "вертолёт: зависание", "for": "heli", "frames": 180, "fn": _fn_idle, "fly": true},
		{"name": "вертолёт: вперёд (W)", "for": "heli", "frames": 180, "fn": _fn_sprint, "fly": true},
		{"name": "вертолёт: ускорение (Shift)", "for": "heli", "frames": 240, "fn": _fn_heli_sprint, "fly": true},
		{"name": "вертолёт: вверх и вниз", "for": "heli", "frames": 330, "fn": _fn_heli_vert, "fly": true},
		{"name": "вертолёт: вбок (A)", "for": "heli", "frames": 180, "fn": _fn_heli_strafe, "fly": true},
	]
	var only: Array = OS.get_cmdline_user_args()
	var bird_indices := [0, 1]
	if "eagle" in only:
		bird_indices = [1]
	elif "hummingbird" in only:
		bird_indices = [0]
	for b in bird_indices:
		for sc in scenarios:
			var want: String = sc.get("for", "")
			var heli_bird: bool = (b == 0)   # колибри - вертолёт
			if want == "plane" and heli_bird or want == "heli" and not heli_bird:
				continue
			queue.append([b, sc])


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

	if current.has("fly") or current.has("vel") or current.has("thermal"):
		var pos := FLY_START
		var world: World = main_node.world
		if current.has("above_ground"):
			pos.y = world.height_at(pos.x, pos.z) + current["above_ground"]
		var v := Vector3.ZERO
		if current.has("fly"):
			v = Vector3.ZERO if bird.is_heli() else Vector3(0, 0, -bird.data.cruise_speed)
		elif current.has("thermal"):
			var t: Vector4 = world.thermals[0]
			pos = Vector3(t.x, world.height_at(t.x, t.y) + 40.0, t.y + 6.0)
			v = Vector3(0, 0, -bird.data.cruise_speed)
		else:
			v = current.get("vel", Vector3.ZERO)
		bird.launch(pos, 0.0, current.get("pitch", 0.0), v)
	else:
		bird.teleport(Vector3(150, main_node.world.height_at(150, 160) + 0.5, 160), 0.0)
	print("\n--- %s | %s ---" % [bird.data.display_name, current["name"]])


func _record(bird: Bird) -> void:
	modes_seen[Bird.MODE_NAMES[bird.mode]] = true
	var t := ctrl.frame / 60.0
	samples.append({
		"t": t, "mode": bird.mode, "y": bird.global_position.y,
		"speed": bird.velocity.length(), "vy": bird.velocity.y,
		"stamina": bird.stamina, "health": bird.health, "exhausted": bird.exhausted,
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
	var min_speed := 1e9
	var max_y := -1e9
	var min_y := 1e9
	var max_roll := 0.0
	for s in samples:
		max_speed = maxf(max_speed, s["speed"])
		min_speed = minf(min_speed, s["speed"])
		max_y = maxf(max_y, s["y"])
		min_y = minf(min_y, s["y"])
		max_roll = maxf(max_roll, absf(s["roll"]))
	match current["name"]:
		"взлёт":
			_check("взлетает (набрал > 5 м)", max_y - first["y"] > 5.0, "набрал %.1f м" % (max_y - first["y"]))
			var t_fly := -1.0
			for s in samples:
				if s["mode"] == Bird.Mode.AUTO:
					t_fly = s["t"]
					break
			_check("переходит в полёт за 3.5 с", t_fly >= 0.0 and t_fly < 3.5, "через %.2f с" % t_fly)
		"крейсер":
			_check("скорость держится у крейсерской (±1.5)", absf(last["speed"] - d.cruise_speed) < 1.5, "в конце %.1f, крейсер %.1f" % [last["speed"], d.cruise_speed])
			_check("высота не теряется без команды (±3 м)", absf(last["y"] - first["y"]) < 3.0, "изменение %.1f м" % (last["y"] - first["y"]))
		"разгон (W)":
			_check("W разгоняет до максимума (±2) за 4 с", absf(max_speed - d.max_speed) < 2.0, "макс %.1f, цель %.1f" % [max_speed, d.max_speed])
			_check("выносливость тратится", last["stamina"] < first["stamina"], "%.1f -> %.1f" % [first["stamina"], last["stamina"]])
		"торможение (S)":
			_check("S тормозит почти до brake_speed (±1.5)", absf(last["speed"] - d.brake_speed) < 1.5, "в конце %.1f, цель %.1f" % [last["speed"], d.brake_speed])
			_check("торможение не роняет в падение", not modes_seen.has("Падение"), str(modes_seen.keys()))
		"взмахи в воздухе (Ctrl)":
			_check("Ctrl разгоняет до flap_boost_speed (±2)", absf(max_speed - d.flap_boost_speed) < 2.0, "макс %.1f, цель %.1f" % [max_speed, d.flap_boost_speed])
			_check("выносливость тратится", last["stamina"] < first["stamina"] - 10.0, "%.1f -> %.1f" % [first["stamina"], last["stamina"]])
		"поворот на 90":
			var t_turn := -1.0
			for s in samples:
				if absf(s["yaw"] - 1.5) < 0.09:
					t_turn = s["t"]
					break
			_check("разворачивается на курс камеры быстрее 2 с", t_turn >= 0.0 and t_turn < 2.0, "за %.2f с" % t_turn)
			_check("крен виден при повороте, но не больше предела", max_roll > 0.2 and max_roll <= deg_to_rad(d.max_bank_deg) + 0.15, "макс %.2f рад" % max_roll)
			_check("перелёт курса небольшой (<0.3 рад)", _max_yaw(1.5) < 1.8, "макс курс %.2f" % _max_yaw(1.5))
			_check("высота не теряется на вираже (±5 м)", absf(last["y"] - first["y"]) < 5.0, "изменение %.1f м" % (last["y"] - first["y"]))
		"набор высоты":
			_check("камера вверх набирает высоту (> 15 м)", max_y - first["y"] > 15.0, "набрал %.1f м" % (max_y - first["y"]))
			_check("набор не роняет в падение", not modes_seen.has("Падение"), str(modes_seen.keys()))
			_check("скорость падает при наборе, но не ниже порога", min_speed >= d.min_flight_speed * 0.85, "мин %.1f" % min_speed)
		"пикирование":
			_check("пике разгоняет выше крейсера", max_speed > d.cruise_speed + 5.0, "макс %.1f" % max_speed)
			_check("скорость не выше предела", max_speed <= d.max_dive_speed + 0.5, "макс %.1f, предел %.1f" % [max_speed, d.max_dive_speed])
			_check("теряет высоту", first["y"] - min_y > 30.0, "потерял %.1f м" % (first["y"] - min_y))
		"падение и выход":
			_check("есть режим падения", modes_seen.has("Падение"), str(modes_seen.keys()))
			_check("возвращается в полёт", modes_seen.has("Полёт"), str(modes_seen.keys()))
		"рывок в сторону (E)":
			var dx: float = last["pos"].x - first["pos"].x
			_check("рывок смещает вправо на dash_distance (±1.5 м)", absf(dx - d.dash_distance) < 1.5, "сдвиг %.1f м, цель %.1f" % [dx, d.dash_distance])
			var max_acc := 0.0
			for k in range(1, samples.size()):
				max_acc = maxf(max_acc, absf(samples[k]["pos"].x - 2.0 * samples[k - 1]["pos"].x + (samples[k - 2]["pos"].x if k >= 2 else samples[k - 1]["pos"].x)) * 3600.0)
			_check("рывок плавный (боковое ускорение < 140 м/с^2)", max_acc < 140.0, "макс %.0f" % max_acc)
		"выносливость кончается":
			var min_stamina := 1e9
			var got_exhausted := false
			for s in samples:
				min_stamina = minf(min_stamina, s["stamina"])
				got_exhausted = got_exhausted or s["exhausted"]
			_check("выносливость доходит до нуля", min_stamina <= 0.5, "минимум %.1f" % min_stamina)
			_check("наступает истощение", got_exhausted, "")
			var worst := 0.0
			var since := -1.0
			for s in samples:
				if not s["exhausted"]:
					since = -1.0
					continue
				if since < 0.0:
					since = s["t"]
				if s["t"] - since > 2.0:
					worst = maxf(worst, s["speed"])
			_check("через 2 с после истощения скорость не выше крейсера (+3)", worst < d.cruise_speed + 3.0, "макс %.1f" % worst)
		"удар о землю":
			_check("удар зафиксирован", crashed_impact > d.crash_speed, "скорость удара %.1f" % crashed_impact)
			_check("здоровье упало или птица погибла", died_flag or last["health"] < d.max_health, "%.1f" % last["health"])
			_check("оглушение включалось", modes_seen.has("Оглушён"), str(modes_seen.keys()))
		"рывок вперёд (Shift)":
			_check("рывок вперёд добавляет скорость (> крейсер + 6)", max_speed > d.cruise_speed + 6.0, "макс %.1f" % max_speed)
			_check("после рывка скорость возвращается к крейсеру (±1.5)", absf(last["speed"] - d.cruise_speed) < 1.5, "в конце %.1f" % last["speed"])
		"вертолёт: старт с земли":
			_check("взлетает с земли (> 4 м за 3 с)", max_y - first["y"] > 4.0, "набрал %.1f м" % (max_y - first["y"]))
			_check("не падает в режим падения", not modes_seen.has("Падение"), str(modes_seen.keys()))
		"вертолёт: зависание":
			_check("висит на месте (скорость < 0.5, высота ±0.5)", last["speed"] < 0.5 and absf(last["y"] - first["y"]) < 0.5, "скорость %.2f, dy %.2f" % [last["speed"], last["y"] - first["y"]])
		"вертолёт: вперёд (W)":
			_check("разгоняется до heli_speed (±1)", absf(last["speed"] - d.heli_speed) < 1.0, "в конце %.1f" % last["speed"])
			_check("летит вперёд по камере (-Z)", last["pos"].z < first["pos"].z - 10.0, "dz %.1f" % (last["pos"].z - first["pos"].z))
		"вертолёт: ускорение (Shift)":
			_check("Shift разгоняет до heli_sprint_speed (±1)", absf(max_speed - d.heli_sprint_speed) < 1.0, "макс %.1f" % max_speed)
			_check("выносливость тратится", last["stamina"] < first["stamina"], "%.1f -> %.1f" % [first["stamina"], last["stamina"]])
		"вертолёт: вверх и вниз":
			_check("Space поднимает", max_y - first["y"] > 12.0, "набрал %.1f м" % (max_y - first["y"]))
			_check("Ctrl опускает", max_y - last["y"] > 12.0, "спуск %.1f м" % (max_y - last["y"]))
		"вертолёт: вбок (A)":
			_check("A сдвигает влево (-X) без разворота", last["pos"].x < first["pos"].x - 10.0 and absf(last["yaw"]) < 0.1, "dx %.1f yaw %.2f" % [last["pos"].x - first["pos"].x, last["yaw"]])
		"восходящий поток":
			var best := 0.0
			for s in samples:
				best = maxf(best, s["vy"])
			_check("в потоке есть подъём (вертикальная скорость > 0)", best > 0.0, "макс vy %.2f" % best)


func _max_yaw(_target: float) -> float:
	var m := -9.0
	for s in samples:
		m = maxf(m, s["yaw"])
	return m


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
	if frame > 70:
		i.aim_pitch = 0.3   # после отрыва тянем камеру вверх


func _fn_sprint(_frame: int, i: BirdIntent) -> void:
	i.move.y = 1.0


func _fn_brake(_frame: int, i: BirdIntent) -> void:
	i.move.y = -1.0


func _fn_flap(_frame: int, i: BirdIntent) -> void:
	i.wings = true


func _fn_turn(_frame: int, i: BirdIntent) -> void:
	i.aim_yaw = 1.5


func _fn_climb(_frame: int, i: BirdIntent) -> void:
	i.aim_pitch = 0.5


func _fn_dive(_frame: int, i: BirdIntent) -> void:
	i.aim_pitch = -1.3


func _fn_dash(frame: int, i: BirdIntent) -> void:
	i.wing_right = frame >= 10 and frame < 14


func _fn_burst(frame: int, i: BirdIntent) -> void:
	i.run = frame >= 10 and frame < 14


func _fn_heli_up(frame: int, i: BirdIntent) -> void:
	i.jump_held = frame >= 20


func _fn_heli_sprint(_frame: int, i: BirdIntent) -> void:
	i.move.y = 1.0
	i.run = true


func _fn_heli_vert(frame: int, i: BirdIntent) -> void:
	if frame < 150:
		i.jump_held = true
	elif frame < 300:
		i.wings = true


func _fn_heli_strafe(_frame: int, i: BirdIntent) -> void:
	i.move.x = -1.0


func _fn_exhaust(_frame: int, i: BirdIntent) -> void:
	i.wings = true
	i.move.y = 1.0
