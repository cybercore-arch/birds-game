class_name Bird
extends CharacterBody3D
## Птица. Режимы:
##   GROUND - ходьба и бег по земле
##   WINGS  - зажат Ctrl: ручное управление крыльями (мышь = взмахи и крен)
##   AUTO   - в воздухе без Ctrl: автополёт (планирование + по желанию авто-взмахи)
##   FALL   - в воздухе без скорости: срыв, птица падает носом по потоку, пока не разгонится
##   STUN   - оглушена после удара о препятствие
##
## Полёт построен на упрощённой аэродинамике: подъёмная сила зависит от скорости и угла
## атаки, лишней энергии неоткуда взяться. Разгоняет только высота (пикирование)
## или взмахи, а взмахи стоят выносливости и перестают работать на большой скорости.

signal mode_changed(new_mode: int)
signal crashed(impact: float)
signal died

enum Mode { GROUND, WINGS, AUTO, FALL, STUN }

const MODE_NAMES := ["Земля", "Крылья", "Автополёт", "Падение", "Оглушён"]
const MAX_PITCH := 1.45

@export var data: BirdData
@export var controller: BirdController

var intent := BirdIntent.new()
var mode: int = Mode.GROUND
var yaw := 0.0
var pitch := 0.0
var roll := 0.0
var roll_target := 0.0
var wing_l := 0.0            ## положение левого крыла в ручном режиме: -1 вверх ... +1 вниз
var wing_r := 0.0

var health := 100.0
var stamina := 100.0
var exhausted := false       ## выносливость кончилась: взмахи почти не работают, пока не отдохнёт
var auto_flap := true        ## авто-взмахи в автополёте (F)
var flap_level := 0.0        ## сила взмахов в этом тике, 0..1 (для анимации и HUD)
var stun_time := 0.0
var dead := false
var updraft := Callable()    ## func(pos: Vector3) -> float: восходящий поток, м/с^2

var _model: BirdModel
var _shape: CollisionShape3D
var _wing_visual := Vector2.ZERO
var _time := 0.0
var _flap_l := 0.0
var _flap_r := 0.0
var _spent := 0.0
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


func teleport(pos: Vector3, new_yaw: float) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	yaw = new_yaw
	pitch = 0.0
	roll = 0.0
	roll_target = 0.0
	stun_time = 0.0
	dead = false
	health = data.max_health
	stamina = data.stamina_max
	exhausted = false
	_flap_l = 0.0
	_flap_r = 0.0
	_set_mode(Mode.GROUND)


func forward() -> Vector3:
	return -_flight_basis().z


func _physics_process(delta: float) -> void:
	if data == null:
		return
	_time += delta
	if controller:
		controller.poll(intent)
	if intent.toggle_auto_flap:
		auto_flap = not auto_flap
	stun_time = maxf(stun_time - delta, 0.0)
	flap_level = 0.0
	_spent = 0.0

	_update_mode()
	match mode:
		Mode.GROUND:
			_ground(delta)
		Mode.WINGS:
			_wings(delta)
		Mode.AUTO:
			_auto(delta)
		Mode.FALL:
			_fall(delta)
		Mode.STUN:
			_stun(delta)
	_update_stamina(delta)

	var before := velocity
	move_and_slide()
	_check_impacts(before)

	basis = Basis.from_euler(Vector3(pitch, yaw, roll), EULER_ORDER_YXZ)
	_animate_wings(delta)


# --- режимы -----------------------------------------------------------------

func _update_mode() -> void:
	var new_mode: int = mode
	if stun_time > 0.0 or dead:
		new_mode = Mode.STUN
	elif intent.wings:
		new_mode = Mode.WINGS
	elif is_on_floor():
		new_mode = Mode.GROUND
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


# --- земля ---------------------------------------------------------------------

func _ground(delta: float) -> void:
	var dir := Vector3(intent.move.x, 0.0, -intent.move.y).rotated(Vector3.UP, intent.aim_yaw)
	var moving := dir.length() > 0.01
	var speed := data.run_speed if intent.run else data.walk_speed
	var wanted := dir.normalized() * speed if moving else Vector3.ZERO
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(wanted, data.ground_accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if is_on_floor():
		velocity.y = -1.0
		if intent.jump:
			velocity.y = data.jump_velocity
	else:
		velocity.y -= _gravity * delta
	if moving:
		yaw = lerp_angle(yaw, atan2(-dir.x, -dir.z), 1.0 - exp(-12.0 * delta))
	pitch = lerpf(pitch, 0.0, 1.0 - exp(-8.0 * delta))
	roll = lerpf(roll, 0.0, 1.0 - exp(-8.0 * delta))
	roll_target = 0.0


# --- ручное управление крыльями ----------------------------------------------

func _wings(delta: float) -> void:
	var pb := _flight_basis()
	var fwd := -pb.z
	var up := pb.y
	var speed := velocity.length()
	var dx := intent.mouse_delta.x
	var dy := intent.mouse_delta.y

	if is_on_floor() and intent.jump:
		velocity.y = data.jump_velocity

	# Какие крылья слушаются мыши: оба, либо только выбранное (ЛКМ/Q, ПКМ/E)
	var use_l := true
	var use_r := true
	if intent.wing_left != intent.wing_right:
		use_l = intent.wing_left
		use_r = intent.wing_right

	# Сила взмаха = скорость движения мыши вниз (вверх - просто подъём крыла без тяги)
	var stroke := clampf(maxf(dy, 0.0) / delta / data.full_flap_px_per_sec, 0.0, 1.0)
	# Инерция крыла: сила быстро нарастает на ударе и медленно спадает,
	# поэтому серия взмахов даёт ровную тягу, а не рваную.
	var target_l := stroke if use_l else 0.0
	var target_r := stroke if use_r else 0.0
	_flap_l = lerpf(_flap_l, target_l, 1.0 - exp(-(40.0 if target_l > _flap_l else 6.0) * delta))
	_flap_r = lerpf(_flap_r, target_r, 1.0 - exp(-(40.0 if target_r > _flap_r else 6.0) * delta))
	if use_l:
		wing_l = clampf(wing_l + dy * 0.015, -1.0, 1.0)
	if use_r:
		wing_r = clampf(wing_r + dy * 0.015, -1.0, 1.0)
	wing_l = move_toward(wing_l, 0.0, 1.2 * delta)
	wing_r = move_toward(wing_r, 0.0, 1.2 * delta)

	# Взмахи дают ускорение, но не больше max_flap_accel, и чем быстрее летим,
	# тем меньше от них толку. Без сил они почти бесполезны.
	var flap := (_flap_l + _flap_r) * 0.5
	var tired := 0.2 if exhausted else 1.0
	var eff := clampf(1.0 - speed / (data.glide_speed * data.flap_speed_falloff), 0.0, 1.0) * tired
	velocity += (up * data.flap_lift_ratio + fwd * data.flap_thrust_ratio) * flap * data.max_flap_accel * eff * delta
	flap_level = flap
	if flap > 0.03:
		_spent += flap * data.flap_stamina_cost * delta

	# Крен: мышь влево/вправо и разница взмахов крыльев
	var max_roll := deg_to_rad(data.max_roll_deg)
	roll_target -= dx * data.roll_mouse_sens + (_flap_l - _flap_r) * data.roll_flap_rate * delta
	roll_target = move_toward(roll_target, 0.0, data.roll_return * delta)
	roll_target = clampf(roll_target, -max_roll, max_roll)
	roll = lerpf(roll, roll_target, 1.0 - exp(-data.roll_response * delta))

	# Нос: Space вверх, Shift вниз. Если нос не трогать, он сам выравнивается по потоку.
	var pitch_input := float(intent.nose_up) - float(intent.nose_down)
	if pitch_input != 0.0:
		pitch = clampf(pitch + pitch_input * deg_to_rad(data.pitch_rate_deg) * delta, -MAX_PITCH, MAX_PITCH)
	elif not is_on_floor() and speed > 4.0:
		var gamma := asin(clampf(velocity.y / speed, -1.0, 1.0))
		pitch = lerpf(pitch, gamma, 1.0 - exp(-data.stability * delta))

	yaw -= intent.move.x * deg_to_rad(data.key_yaw_rate_deg) * delta

	_air_step(delta)
	if is_on_floor():
		# разбег по земле: трение слабое, чтобы можно было взлететь
		var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(Vector3.ZERO, data.ground_accel * 0.15 * delta)
		velocity.x = horizontal.x
		velocity.z = horizontal.z


# --- автополёт -------------------------------------------------------------------

func _auto(delta: float) -> void:
	var speed := maxf(velocity.length(), 1.0)
	var hs := Vector2(velocity.x, velocity.z).length()
	var gamma := asin(clampf(velocity.y / speed, -1.0, 1.0))

	# Куда хотим лететь по вертикали: взгляд камеры (вверх/вниз), Space - круче вверх, Shift - ныряем
	var max_path := deg_to_rad(data.auto_max_pitch_deg)
	var path_target := clampf(intent.aim_pitch - CameraRig.NEUTRAL_PITCH, -max_path, max_path)
	path_target += float(intent.nose_up) * 0.35 - float(intent.nose_down) * 0.7
	path_target = clampf(path_target, -1.2, max_path)
	# Скорость важнее высоты: если она упала ниже скорости лучшего планирования,
	# птица опускает нос и снижается, а не тянет вверх и не срывается.
	# Поэтому без взмахов она планирует с постоянным снижением.
	var hold_speed := data.glide_speed * 0.95
	path_target -= clampf((hold_speed - speed) * 0.12, 0.0, 0.8)

	# Поворот к направлению камеры: нужная угловая скорость превращается в крен
	var yaw_error := wrapf(intent.aim_yaw - yaw, -PI, PI)
	var omega_max := deg_to_rad(data.auto_turn_rate_deg)
	var omega_wanted := clampf(yaw_error * 2.5, -omega_max, omega_max)
	var roll_limit := deg_to_rad(data.max_roll_deg) * 0.85
	var roll_cmd := clampf(atan(omega_wanted * maxf(hs, 5.0) / _gravity), -roll_limit, roll_limit)
	roll = lerpf(roll, roll_cmd, 1.0 - exp(-5.0 * delta))

	# Автопилот подбирает угол атаки так, чтобы подъёмной силы хватило и на вес,
	# и на изгиб траектории к нужному углу. Если скорости не хватает, угол упирается
	# в потолок (до срыва), птица проседает, разгоняется в пике и только потом выравнивается.
	var cosr := maxf(cos(roll), 0.45)
	var ratio := (speed / data.glide_speed) * (speed / data.glide_speed)
	var bend_g := speed * 1.5 * (path_target - gamma) / _gravity
	var cl_need := (cos(gamma) / cosr + bend_g) / maxf(ratio, 0.05)
	# сложенные крылья (Shift) дают почти нулевую подъёмную силу: резкое пике
	var aoa_floor := -20.0 if intent.nose_down else -8.0
	var aoa_cmd := clampf(
		(cl_need - 1.0) * deg_to_rad(data.aoa_ref_deg),
		deg_to_rad(aoa_floor),
		deg_to_rad(data.stall_aoa_deg) * 0.8)
	var pitch_cmd := clampf(gamma + aoa_cmd, -MAX_PITCH, MAX_PITCH)
	pitch = lerpf(pitch, pitch_cmd, 1.0 - exp(-data.auto_pitch_response * delta))

	# Авто-взмахи: тянут до крейсерской скорости и помогают набирать высоту.
	# Тяга падает с ростом скорости, поэтому выше крейсера разгоняет только пикирование.
	if auto_flap and not exhausted:
		var target_speed := data.cruise_speed + (data.boost_speed if intent.boost else 0.0)
		var speed_need := clampf((target_speed - speed) * 0.6, 0.0, 1.0)
		var climb_need := clampf(path_target * 3.0, 0.0, 1.0) * data.auto_climb_assist
		var frac := maxf(speed_need, climb_need)
		var eff := clampf(1.0 - speed / (target_speed * 1.35), 0.0, 1.0)
		velocity += forward() * frac * data.auto_flap_thrust * eff * delta
		flap_level = frac
		_spent += frac * data.auto_flap_stamina_cost * (3.0 if intent.boost else 1.0) * delta

	_air_step(delta)


# --- срыв и оглушение --------------------------------------------------------------

func _fall(delta: float) -> void:
	# Нос идёт по потоку (не круче 70 вниз), крылья выравниваются: птица пикирует,
	# набирает скорость и возвращается в автополёт.
	var speed := velocity.length()
	var gamma := asin(clampf(velocity.y / speed, -1.0, 1.0)) if speed > 1.0 else -1.0
	pitch = lerpf(pitch, maxf(gamma, -1.2), 1.0 - exp(-2.5 * delta))
	roll = lerpf(roll, 0.0, 1.0 - exp(-3.0 * delta))
	roll_target = 0.0
	_air_step(delta)


func _stun(delta: float) -> void:
	# кувырок: никакого управления, только гравитация и сопротивление
	roll += 5.0 * delta
	pitch = lerpf(pitch, -0.6, 1.0 - exp(-2.0 * delta))
	velocity.y -= _gravity * delta
	var horizontal := Vector3(velocity.x, 0.0, velocity.z) * exp(-0.5 * delta)
	if is_on_floor():
		horizontal = horizontal.move_toward(Vector3.ZERO, data.ground_accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if roll > TAU:
		roll -= TAU


# --- аэродинамика --------------------------------------------------------------

## Один шаг воздушной физики: гравитация, подъёмная сила, сопротивление, поворот на крене.
func _air_step(delta: float) -> void:
	var speed := velocity.length()
	var b := Basis.from_euler(Vector3(pitch, yaw, roll), EULER_ORDER_YXZ)
	var fwd := -b.z
	var up := b.y

	velocity.y -= _gravity * delta

	var lift_acc := 0.0
	if speed > 0.5:
		var vdir := velocity / speed
		var v_fwd := maxf(velocity.dot(fwd), 0.0)

		# угол атаки: насколько нос задран относительно направления движения
		var aoa := asin(clampf(-vdir.dot(up), -1.0, 1.0))
		var aoa_ref := deg_to_rad(data.aoa_ref_deg)
		var stall := deg_to_rad(data.stall_aoa_deg)
		var cl_max := 1.0 + stall / aoa_ref
		var cl := 1.0 + aoa / aoa_ref
		var stall_factor := 0.0
		if aoa > stall:
			# срыв потока: подъёмная сила падает, сопротивление растёт
			stall_factor = clampf((aoa - stall) / 0.25, 0.0, 1.0)
			cl = lerpf(cl_max, 0.35, stall_factor)
		cl = clampf(cl, -0.3, cl_max)

		# подъёмная сила всегда перпендикулярна движению, поэтому энергию не добавляет
		var ratio := (v_fwd / data.glide_speed) * (v_fwd / data.glide_speed)
		lift_acc = minf(_gravity * cl * ratio, _gravity * data.max_lift_g)
		var lift_dir := up - vdir * up.dot(vdir)
		if lift_dir.length() > 0.05:
			velocity += lift_dir.normalized() * lift_acc * delta

		# сопротивление: растёт с квадратом скорости, резко выше glide_speed,
		# при резких манёврах (индуктивное) и при срыве
		var over := maxf(speed / data.glide_speed - 1.0, 0.0)
		var d := data.drag * speed * speed * (1.0 + data.overspeed_drag * over * over)
		d *= 1.0 + data.induced_drag * pow(maxf(cl - 1.0, 0.0), 2.0)
		d *= 1.0 + stall_factor * 3.0
		if intent.brake:
			d *= data.air_brake
		velocity -= vdir * minf(d * delta, speed)

	# восходящие потоки
	if updraft.is_valid():
		var w: float = updraft.call(global_position)
		if w > 0.0 and velocity.y < 7.0:
			velocity.y += w * delta

	# скорость по курсу выравнивается по носу (без потери скорости), а нос
	# поворачивается вслед за горизонтальной составляющей подъёмной силы на крене
	var hs := Vector2(velocity.x, velocity.z).length()
	if hs > 2.0:
		var heading := atan2(-velocity.x, -velocity.z)
		heading += wrapf(yaw - heading, -PI, PI) * (1.0 - exp(-data.align_side * delta))
		velocity.x = -sin(heading) * hs
		velocity.z = -cos(heading) * hs
		yaw += lift_acc * sin(roll) / maxf(hs, 4.0) * data.turn_gain * delta

	velocity = velocity.limit_length(data.glide_speed * 2.6)


func _flight_basis() -> Basis:
	return Basis.from_euler(Vector3(pitch, yaw, 0.0), EULER_ORDER_YXZ)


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
		Mode.GROUND:
			target_l = 1.35
			target_r = 1.35
		Mode.AUTO:
			if intent.nose_down:
				# сложенные крылья: пикирование
				target_l = 1.2
				target_r = 1.2
			elif flap_level > 0.1:
				target_l = sin(_time * 11.0) * 0.8 * minf(flap_level + 0.3, 1.0)
				target_r = target_l
			else:
				target_l = 0.12 + 0.08 * sin(_time * 2.0)
				target_r = target_l
		Mode.FALL:
			target_l = -0.5
			target_r = -0.5
		Mode.WINGS:
			target_l = wing_l * 0.95
			target_r = wing_r * 0.95
		Mode.STUN:
			target_l = sin(_time * 17.0) * 0.6
			target_r = -target_l
	var k := 1.0 - exp(-14.0 * delta)
	_wing_visual = Vector2(
		lerpf(_wing_visual.x, target_l, k),
		lerpf(_wing_visual.y, target_r, k))
	_model.set_wings(_wing_visual.x, _wing_visual.y)
