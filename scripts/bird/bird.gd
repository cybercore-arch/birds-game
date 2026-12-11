class_name Bird
extends CharacterBody3D
## Птица. Режимы:
##   GROUND - ходьба и бег по земле (с зажатым Ctrl - режим WINGS: мышь = взмахи, разбег и взлёт)
##   WINGS  - на земле с зажатым Ctrl: разбег и взмахи
##   AUTO   - полёт: птица летит туда, куда смотрит камера
##   FALL   - в воздухе без скорости: падение, взмахи (Ctrl + мышь вниз) возвращают в полёт
##   STUN   - оглушение после удара
##
## Полёт аркадный, ради боёв: направление движения плавно (с пределом скорости поворота) идёт
## за взглядом камеры, скорость задана напрямую: W разгон, S торможение, ничего - крейсер.
## Пике разгоняет, набор высоты тормозит, поэтому высота имеет цену, но срыва в воздухе нет.
## Ctrl - взмахи (взлёт с земли и скорость выше крейсера в воздухе, тратят выносливость).
## Q/E - плавный рывок в сторону с бочкой, Shift - рывок вперёд.
## Вертолётные птицы (колибри, flight_model = 1) летают иначе: WASD относительно камеры,
## Space вверх, Ctrl вниз, Shift быстрее, зависание на месте.
## Крен и анимация крыльев только показывают движение.
##
## Оси тела: -Z вперёд, +Y вверх, +X вправо. Крен roll > 0 - левый.

signal mode_changed(new_mode: int)
signal crashed(impact: float)
signal died

enum Mode { GROUND, WINGS, AUTO, FALL, STUN }

const MODE_NAMES := ["Земля", "Крылья", "Полёт", "Падение", "Оглушён"]
const NEUTRAL_AIM := -0.2 ## совпадает с CameraRig.NEUTRAL_PITCH

@export var data: BirdData
@export var controller: BirdController

var intent := BirdIntent.new()
var mode: int = Mode.GROUND

var orient := Basis.IDENTITY   ## ориентация тела
var ang := Vector3.ZERO        ## угловая скорость кувырка (только оглушение)
var yaw := 0.0                 ## производные от orient (камера, HUD, тесты); roll > 0 - левый крен
var pitch := 0.0
var roll := 0.0
var spread := 0.6              ## раскрытие крыльев для анимации: 0 сложены ... 1 раскрыты

# телеметрия (HUD и панель настройки)
var target_speed := 0.0
var climb_angle := 0.0         ## угол траектории, рад (+ вверх)

var health := 100.0
var stamina := 100.0
var exhausted := false         ## выносливость кончилась: разгон, взмахи и рывки недоступны
var flap_level := 0.0          ## сила взмахов в этом тике, 0..1 (анимация и HUD)
var stun_time := 0.0
var dead := false
var updraft := Callable()      ## func(pos: Vector3) -> float: восходящий поток, м/с^2

var _model: BirdModel
var _shape: CollisionShape3D
var _time := 0.0
var _spent := 0.0
var _spin := Vector3.ZERO
var _dash := Vector3.ZERO      ## текущая добавка скорости от рывка в сторону
var _dash_axis := Vector3.RIGHT
var _dash_side := 0.0
var _dash_age := 99.0
var _dash_timer := 0.0
var _burst := 0.0              ## текущая добавка скорости от рывка вперёд
var _burst_age := 99.0
var _burst_timer := 0.0
var _visual_roll := 0.0        ## бочка при рывке (только вид)
var _prev_left := false
var _prev_right := false
var _prev_run := false
var _bank := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _ready() -> void:
	floor_max_angle = deg_to_rad(55.0)
	floor_snap_length = 0.3
	_model = BirdModel.new()
	add_child(_model)
	_shape = CollisionShape3D.new()
	_shape.shape = SphereShape3D.new()
	add_child(_shape)
	if data:
		apply_data(data)


func apply_data(new_data: BirdData) -> void:
	data = new_data
	_model.build(data)
	(_shape.shape as SphereShape3D).radius = 0.3 * data.size
	health = data.max_health
	stamina = data.stamina_max
	exhausted = false
	spread = 0.6


func teleport(pos: Vector3, new_yaw: float) -> void:
	launch(pos, new_yaw, 0.0, Vector3.ZERO)
	_spin = Vector3.ZERO
	stun_time = 0.0
	dead = false
	health = data.max_health
	stamina = data.stamina_max
	exhausted = false
	_reset_dashes()
	_set_mode(Mode.GROUND)


## Поставить птицу в воздух с заданным курсом, тангажом и скоростью (тесты, респавн).
func launch(pos: Vector3, new_yaw: float, new_pitch: float, vel: Vector3) -> void:
	global_position = pos
	yaw = new_yaw
	pitch = new_pitch
	roll = 0.0
	_bank = 0.0
	orient = Basis.from_euler(Vector3(pitch, yaw, roll), EULER_ORDER_YXZ)
	basis = orient
	ang = Vector3.ZERO
	_reset_dashes()
	velocity = vel


func _reset_dashes() -> void:
	_dash = Vector3.ZERO
	_dash_age = 99.0
	_burst = 0.0
	_burst_age = 99.0
	_visual_roll = 0.0


func forward() -> Vector3:
	return -orient.z


func speed_ms() -> float:
	return velocity.length()


func is_heli() -> bool:
	return data != null and data.flight_model == 1


func _physics_process(delta: float) -> void:
	if data == null:
		return
	_time += delta
	if controller:
		controller.poll(intent)
	stun_time = maxf(stun_time - delta, 0.0)
	_dash_timer = maxf(_dash_timer - delta, 0.0)
	_burst_timer = maxf(_burst_timer - delta, 0.0)
	flap_level = 0.0
	_spent = 0.0

	_update_mode()
	match mode:
		Mode.GROUND, Mode.WINGS:
			_ground(delta)
		Mode.AUTO:
			if is_heli():
				_heli(delta)
			else:
				_fly(delta)
		Mode.FALL:
			_fall(delta)
		Mode.STUN:
			_stun(delta)
	_prev_left = intent.wing_left
	_prev_right = intent.wing_right
	_prev_run = intent.run
	_update_stamina(delta)

	var before := velocity
	move_and_slide()
	_check_impacts(before)

	basis = orient * Basis(Vector3.BACK, _visual_roll)
	_animate_wings(delta)


# --- режимы -----------------------------------------------------------------

func _update_mode() -> void:
	var new_mode: int = mode
	if stun_time > 0.0 or dead:
		new_mode = Mode.STUN
	elif is_on_floor():
		new_mode = Mode.WINGS if (intent.wings and not is_heli()) else Mode.GROUND
	elif is_heli():
		new_mode = Mode.AUTO
	else:
		# гистерезис, чтобы режим не мигал на границе скорости
		var threshold := data.min_flight_speed * (0.85 if mode == Mode.AUTO else 1.15)
		new_mode = Mode.AUTO if velocity.length() >= threshold else Mode.FALL
	_set_mode(new_mode)


func _set_mode(new_mode: int) -> void:
	if new_mode == mode:
		return
	mode = new_mode
	mode_changed.emit(mode)


# --- земля и взлёт --------------------------------------------------------------

func _ground(delta: float) -> void:
	var wings := intent.wings and not is_heli()
	var dir := Vector3(intent.move.x, 0.0, -intent.move.y).rotated(Vector3.UP, intent.aim_yaw)
	var moving := dir.length() > 0.01 and not wings
	var speed := data.run_speed if intent.run else data.walk_speed
	var wanted := dir.normalized() * speed if moving else Vector3.ZERO
	var accel := data.ground_accel * (0.15 if wings else 1.0)
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(wanted, accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if is_on_floor():
		velocity.y = -1.0
		if intent.jump or (is_heli() and intent.jump_held):
			velocity.y = data.jump_velocity
	else:
		velocity.y -= _gravity * delta
	if moving:
		yaw = lerp_angle(yaw, atan2(-dir.x, -dir.z), 1.0 - exp(-12.0 * delta))
	if wings:
		# взмахи (Ctrl): птица разворачивается по камере, поднимает нос и разбегается
		yaw = lerp_angle(yaw, intent.aim_yaw, 1.0 - exp(-6.0 * delta))
		_flap_step(delta)
	spread = move_toward(spread, 0.15, 3.0 * delta)
	_level_on_ground(delta, 0.4 if wings else 0.0)


## На земле ориентация собирается из углов: нос и крен плавно выравниваются.
func _level_on_ground(delta: float, nose_up := 0.0) -> void:
	pitch = lerpf(pitch, nose_up, 1.0 - exp(-8.0 * delta))
	roll = lerpf(roll, 0.0, 1.0 - exp(-8.0 * delta))
	_bank = roll
	ang = Vector3.ZERO
	_visual_roll = 0.0
	orient = Basis.from_euler(Vector3(pitch, yaw, roll), EULER_ORDER_YXZ)


## Взмахи (Ctrl): ускорение вверх и вперёд по носу. Чем быстрее летим, тем меньше от них толку.
## Тратят выносливость. Без сил взмахи слабые.
func _flap_step(delta: float) -> void:
	var tired := 0.2 if exhausted else 1.0
	var eff := clampf(1.0 - velocity.length() / (data.min_flight_speed * data.flap_speed_falloff * 2.0), 0.0, 1.0) * tired
	velocity += (orient.y * data.flap_lift_ratio + forward() * data.flap_thrust_ratio) * data.max_flap_accel * eff * delta
	flap_level = 1.0
	_spent += data.flap_stamina_cost * delta


# --- полёт ---------------------------------------------------------------------

func _fly(delta: float) -> void:
	var base := velocity - _dash
	var speed := maxf(base.length() - _burst, 0.0)
	var cur_dir := base.normalized() if base.length() > 0.1 else forward()

	# скорость: ничего - крейсер, W - разгон, S - торможение, Ctrl - взмахи
	var tired := exhausted
	var target := data.cruise_speed
	var flapping := intent.wings and not tired
	var sprint := intent.move.y > 0.0 and not tired
	if intent.move.y < 0.0:
		target = data.brake_speed
	elif sprint:
		target = data.max_speed
	if flapping:
		target = maxf(target, data.flap_boost_speed)
		_spent += data.flap_stamina_cost * delta
		flap_level = 1.0
	elif sprint:
		_spent += data.sprint_stamina_cost * delta
	target_speed = target

	# куда лететь: взгляд камеры; набор высоты зависит от скорости (нет скорости - нет набора)
	var speed_f := clampf((speed - data.min_flight_speed) / maxf(data.cruise_speed - data.min_flight_speed, 0.1), 0.0, 1.0)
	var climb := deg_to_rad(data.max_climb_deg) * lerpf(0.35, 1.0, speed_f)
	var dive := deg_to_rad(data.max_dive_deg)
	var path := clampf((intent.aim_pitch - NEUTRAL_AIM) * data.pitch_gain, -dive, climb)
	var target_dir := Vector3(-sin(intent.aim_yaw) * cos(path), sin(path), -cos(intent.aim_yaw) * cos(path))

	var angle := cur_dir.angle_to(target_dir)
	var new_dir := cur_dir
	if angle > 0.0001:
		var step := minf(angle * (1.0 - exp(-data.turn_response * delta)), deg_to_rad(data.turn_rate_deg) * delta)
		var axis := cur_dir.cross(target_dir)
		if axis.length() < 0.0001:
			axis = Vector3.UP
		new_dir = cur_dir.rotated(axis.normalized(), step).normalized()

	# скорость догоняет желаемую, пике разгоняет, набор высоты тормозит
	var gamma := asin(clampf(new_dir.y, -1.0, 1.0))
	speed += (target - speed) * (1.0 - exp(-data.speed_response * delta))
	speed -= new_dir.y * data.slope_accel * (0.4 if flapping else 1.0) * delta
	speed = clampf(speed, 0.0, data.max_dive_speed)
	climb_angle = gamma

	_update_dashes(delta, tired)
	velocity = new_dir * (speed + _burst) + _dash

	if updraft.is_valid():
		var w: float = updraft.call(global_position)
		if w > 0.0:
			velocity.y += w * delta * 2.0

	# направление взгляда птицы и крен по скорости поворота
	var old_heading := atan2(-cur_dir.x, -cur_dir.z)
	var new_heading := atan2(-new_dir.x, -new_dir.z)
	var turn_rate := wrapf(new_heading - old_heading, -PI, PI) / delta if Vector2(new_dir.x, new_dir.z).length() > 0.2 else 0.0
	var max_bank := deg_to_rad(data.max_bank_deg)
	var bank_target := clampf(turn_rate * data.bank_per_turn * cos(gamma), -max_bank, max_bank)
	_bank = lerpf(_bank, bank_target, 1.0 - exp(-8.0 * delta))
	_set_orient(new_dir, _bank, delta, 14.0)

	# анимация: чем быстрее, тем плотнее сложены крылья; торможение раскрывает их
	var spread_target := clampf(inverse_lerp(data.max_speed, data.brake_speed, speed), 0.0, 1.0) * 0.85 + 0.15
	spread = lerpf(spread, spread_target, 1.0 - exp(-6.0 * delta))


## Рывки: Q/E - плавный рывок в сторону с бочкой, Shift - рывок вперёд (самолётные птицы).
## Оба имеют плавный разгон и торможение, поэтому не дёргают камеру.
func _update_dashes(delta: float, tired: bool) -> void:
	var left_press := intent.wing_left and not _prev_left
	var right_press := intent.wing_right and not _prev_right
	if (left_press or right_press) and _dash_timer <= 0.0 and not tired and stamina >= data.dash_stamina_cost:
		_dash_side = 1.0 if right_press else -1.0
		_dash_axis = orient.x
		_dash_age = 0.0
		_dash_timer = data.dash_cooldown
		stamina -= data.dash_stamina_cost
	if _dash_age < data.dash_time:
		_dash_age += delta
		var x := clampf(_dash_age / data.dash_time, 0.0, 1.0)
		# sin^2: скорость плавно растёт от нуля и затухает до нуля, смещение равно dash_distance
		var peak := 2.0 * data.dash_distance / data.dash_time
		_dash = _dash_axis * _dash_side * peak * sin(PI * x) * sin(PI * x)
		_visual_roll = -_dash_side * TAU * smoothstep(0.0, 1.0, x)
	else:
		_dash = Vector3.ZERO
		_visual_roll = 0.0

	var burst_press := intent.run and not _prev_run
	if burst_press and not is_heli() and _burst_timer <= 0.0 and not tired and stamina >= data.burst_stamina_cost:
		_burst_age = 0.0
		_burst_timer = data.burst_cooldown
		stamina -= data.burst_stamina_cost
	if _burst_age < data.burst_time:
		_burst_age += delta
		var bx := sin(PI * clampf(_burst_age / data.burst_time, 0.0, 1.0))
		_burst = data.burst_speed * bx * bx
	else:
		_burst = 0.0


## Вертолётный полёт (колибри): направление задаёт WASD относительно камеры, Space вверх, Ctrl вниз,
## Shift быстрее. Без нажатий птица зависает на месте. Корпус наклоняется по движению.
func _heli(delta: float) -> void:
	var tired := exhausted
	var sprint := intent.run and not tired
	var speed := data.heli_sprint_speed if sprint else data.heli_speed
	var horizontal := Vector3(intent.move.x, 0.0, -intent.move.y).rotated(Vector3.UP, intent.aim_yaw)
	if horizontal.length() > 1.0:
		horizontal = horizontal.normalized()
	var vert := float(intent.jump_held) - float(intent.wings)
	var wanted := horizontal * speed
	wanted.y = vert * data.heli_climb_speed
	target_speed = wanted.length()
	if sprint and horizontal.length() > 0.1:
		_spent += data.heli_sprint_stamina_cost * delta

	var base := velocity - _dash
	base = base.move_toward(wanted, data.heli_accel * delta)
	_update_dashes(delta, tired)
	velocity = base + _dash
	climb_angle = asin(clampf(velocity.y / maxf(velocity.length(), 0.1), -1.0, 1.0))

	# нос к камере, корпус наклоняется по скорости (вперёд - вниз носом, вбок - в бок)
	var step := deg_to_rad(data.heli_turn_rate_deg) * delta
	var err := wrapf(intent.aim_yaw - yaw, -PI, PI)
	yaw += clampf(err * (1.0 - exp(-10.0 * delta)), -step, step)
	var local := Basis.from_euler(Vector3(0.0, yaw, 0.0)).transposed() * base
	var tilt_pitch := -clampf(-local.z / data.heli_sprint_speed, -1.0, 1.0) * data.heli_tilt * 1.4
	var tilt_roll := -clampf(local.x / data.heli_sprint_speed, -1.0, 1.0) * data.heli_tilt * 1.4
	pitch = lerpf(pitch, tilt_pitch, 1.0 - exp(-8.0 * delta))
	roll = lerpf(roll, tilt_roll, 1.0 - exp(-8.0 * delta))
	_bank = roll
	orient = Basis.from_euler(Vector3(pitch, yaw, roll), EULER_ORDER_YXZ)
	spread = lerpf(spread, 1.0, 1.0 - exp(-6.0 * delta))
	flap_level = 0.6


## Ориентация по направлению движения и крену, со сглаживанием.
func _set_orient(dir: Vector3, bank: float, delta: float, rate: float) -> void:
	var right := dir.cross(Vector3.UP)
	if right.length() < 0.05:
		right = orient.x
	right = right.normalized()
	var up := right.cross(dir).normalized()
	var target := Basis(right, up, -dir) * Basis(Vector3.BACK, bank)
	orient = orient.orthonormalized().slerp(target, 1.0 - exp(-rate * delta)).orthonormalized()
	_sync_euler()


# --- падение и оглушение -----------------------------------------------------------

func _fall(delta: float) -> void:
	# Скорости не хватает: обычная гравитация, нос смотрит по движению.
	# Ctrl = взмахи: тянут вверх и вперёд по камере и возвращают в полёт.
	velocity.y -= _gravity * delta
	var horizontal := Vector3(velocity.x, 0.0, velocity.z) * exp(-0.3 * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if intent.wings:
		yaw = lerp_angle(yaw, intent.aim_yaw, 1.0 - exp(-6.0 * delta))
		_flap_step(delta)
		pitch = lerpf(pitch, 0.6, 1.0 - exp(-4.0 * delta))
	else:
		var speed := velocity.length()
		var target_pitch := asin(clampf(velocity.y / speed, -1.0, 1.0)) if speed > 2.0 else -0.6
		pitch = lerpf(pitch, clampf(target_pitch, -1.2, 0.8), 1.0 - exp(-3.0 * delta))
		if Vector2(velocity.x, velocity.z).length() > 2.0:
			yaw = lerp_angle(yaw, atan2(-velocity.x, -velocity.z), 1.0 - exp(-3.0 * delta))
	roll = lerpf(roll, 0.0, 1.0 - exp(-4.0 * delta))
	_bank = roll
	_visual_roll = 0.0
	spread = lerpf(spread, 0.7, 1.0 - exp(-4.0 * delta))
	orient = Basis.from_euler(Vector3(pitch, yaw, roll), EULER_ORDER_YXZ)


func _stun(delta: float) -> void:
	# кувырок: никакого управления, только гравитация и сопротивление
	_spin = _spin.move_toward(Vector3.ZERO, 2.0 * delta)
	ang = _spin
	var w := ang.length()
	if w > 0.0001:
		orient = (orient * Basis(ang / w, w * delta)).orthonormalized()
	_reset_dashes()
	velocity.y -= _gravity * delta
	var horizontal := Vector3(velocity.x, 0.0, velocity.z) * exp(-0.5 * delta)
	if is_on_floor():
		horizontal = horizontal.move_toward(Vector3.ZERO, data.ground_accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	_sync_euler()
	_bank = roll


## Производные углы: курс, тангаж и крен (положительный - левый).
func _sync_euler() -> void:
	var f := -orient.z
	pitch = asin(clampf(f.y, -1.0, 1.0))
	if Vector2(f.x, f.z).length() > 0.05:
		yaw = atan2(-f.x, -f.z)
		var lr := f.cross(Vector3.UP).normalized()
		var up_level := lr.cross(f)
		roll = atan2(orient.x.dot(up_level), orient.x.dot(lr))


# --- выносливость и удары -------------------------------------------------------

func _update_stamina(delta: float) -> void:
	stamina -= _spent
	if _spent <= 0.0 and flap_level < 0.03:
		var regen := data.stamina_regen_ground if mode == Mode.GROUND else data.stamina_regen_glide
		stamina += regen * delta
	stamina = clampf(stamina, 0.0, data.stamina_max)
	if stamina <= 0.0:
		exhausted = true
	elif exhausted and stamina >= data.stamina_max * data.exhausted_recover:
		exhausted = false


func _check_impacts(before: Vector3) -> void:
	if dead:
		return
	var worst := 0.0
	for i in get_slide_collision_count():
		worst = maxf(worst, -before.dot(get_slide_collision(i).get_normal()))
	if worst <= data.crash_speed:
		return
	var excess := worst - data.crash_speed
	health -= excess * data.crash_damage
	stun_time = clampf(0.5 + excess * 0.1, 0.5, 3.0)
	velocity *= 0.5
	_spin = Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)).normalized() * 5.0
	crashed.emit(worst)
	if health <= 0.0:
		health = 0.0
		dead = true
		died.emit()


# --- визуал -------------------------------------------------------------------

func _animate_wings(delta: float) -> void:
	var target_l := 0.0
	var target_r := 0.0
	match mode:
		Mode.AUTO:
			if is_heli():
				target_l = sin(_time * 40.0) * 0.55   # быстрое жужжание, как у колибри
			elif flap_level > 0.1:
				target_l = sin(_time * 12.0) * 0.8
			else:
				target_l = 0.05 * sin(_time * 2.0)
			target_r = target_l
		Mode.GROUND, Mode.WINGS, Mode.FALL:
			if flap_level > 0.1:
				target_l = sin(_time * (40.0 if is_heli() else 12.0)) * 0.8
			elif mode == Mode.FALL:
				target_l = sin(_time * 14.0) * 0.5
			target_r = target_l
		Mode.STUN:
			target_l = sin(_time * 17.0) * 0.6
			target_r = -target_l
	_model.pose(target_l, target_r, spread, mode == Mode.GROUND or mode == Mode.WINGS, delta)
