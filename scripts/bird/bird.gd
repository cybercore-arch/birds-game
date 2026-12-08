class_name Bird
extends CharacterBody3D
## Птица. Режимы:
##   GROUND - ходьба и бег по земле
##   WINGS  - зажат Ctrl: ручное управление крыльями (мышь = взмахи и крен)
##   AUTO   - в воздухе без Ctrl: автополёт (стабилизатор держит курс камеры, планирует, авто-взмахи)
##   FALL   - в воздухе без скорости: срыв, птица падает носом по потоку, пока не разгонится
##   STUN   - оглушена после удара о препятствие
##
## Полёт - упрощённая настоящая аэродинамика. Состояние: ориентация (orient), угловая
## скорость в осях тела (ang) и скорость (velocity). Управление создаёт моменты, а не
## выставляет углы. Подъёмная сила зависит от угла атаки и квадрата скорости, сопротивление
## растёт с подъёмной силой (индуктивное) и со скоростью, при большом угле атаки наступает срыв.
## Разгоняют только высота (пикирование) и взмахи, поэтому "бесплатной" скорости нет.
## Игровые условности: крылья раскрываются и складываются на W/S, нос сам тянется по потоку,
## крен и поворот скоординированы, на ограничениях стоят мягкие пределы.
##
## Оси тела: -Z вперёд, +Y вверх, +X вправо. Угловая скорость ang: x - тангаж (+ нос вверх),
## y - рыскание (+ влево), z - крен (+ левый крен, правое крыло вверх).

signal mode_changed(new_mode: int)
signal crashed(impact: float)
signal died

enum Mode { GROUND, WINGS, AUTO, FALL, STUN }

const MODE_NAMES := ["Земля", "Крылья", "Автополёт", "Падение", "Оглушён"]
const NEUTRAL_AIM := -0.2 ## совпадает с CameraRig.NEUTRAL_PITCH

@export var data: BirdData
@export var controller: BirdController

var intent := BirdIntent.new()
var mode: int = Mode.GROUND

var orient := Basis.IDENTITY   ## ориентация тела (в полёте главная)
var ang := Vector3.ZERO        ## угловая скорость в осях тела, рад/с
var yaw := 0.0                 ## производные от orient (для камеры, HUD, тестов); roll > 0 - левый крен
var pitch := 0.0
var roll := 0.0
var wing_l := 0.0              ## положение левого крыла в ручном режиме: -1 вверх ... +1 вниз
var wing_r := 0.0
var spread := 0.6              ## раскрытие крыльев: 0 сложены ... 1 раскрыты

# телеметрия (для HUD и панели настройки)
var aoa := 0.0
var beta := 0.0
var load_g := 1.0
var stalled := false
var lift_acc := 0.0
var drag_acc := 0.0

var health := 100.0
var stamina := 100.0
var exhausted := false         ## выносливость кончилась: взмахи почти не работают, пока не отдохнёт
var auto_flap := true          ## авто-взмахи в автополёте (F)
var flap_level := 0.0          ## сила взмахов в этом тике, 0..1 (для анимации и HUD)
var stun_time := 0.0
var dead := false
var updraft := Callable()      ## func(pos: Vector3) -> float: восходящий поток, м/с^2

var _model: BirdModel
var _shape: CollisionShape3D
var _time := 0.0
var _flap_l := 0.0
var _flap_r := 0.0
var _spent := 0.0
var _spin := Vector3.ZERO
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
	spread = data.spread_neutral


func teleport(pos: Vector3, new_yaw: float) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	yaw = new_yaw
	pitch = 0.0
	roll = 0.0
	orient = Basis.from_euler(Vector3(pitch, yaw, roll), EULER_ORDER_YXZ)
	basis = orient
	ang = Vector3.ZERO
	_spin = Vector3.ZERO
	stun_time = 0.0
	dead = false
	health = data.max_health
	stamina = data.stamina_max
	exhausted = false
	spread = data.spread_neutral
	_flap_l = 0.0
	_flap_r = 0.0
	_set_mode(Mode.GROUND)


## Поставить птицу в воздух с заданным курсом, тангажом и скоростью (тесты, респавн в полёте).
func launch(pos: Vector3, new_yaw: float, new_pitch: float, vel: Vector3) -> void:
	global_position = pos
	yaw = new_yaw
	pitch = new_pitch
	roll = 0.0
	orient = Basis.from_euler(Vector3(pitch, yaw, roll), EULER_ORDER_YXZ)
	basis = orient
	ang = Vector3.ZERO
	velocity = vel


func forward() -> Vector3:
	return -orient.z


func speed_ms() -> float:
	return velocity.length()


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

	basis = orient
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
	spread = move_toward(spread, 0.15, data.spread_rate * delta)
	_level_on_ground(delta)


## На земле ориентация собирается из углов: нос и крен плавно выравниваются.
func _level_on_ground(delta: float) -> void:
	pitch = lerpf(pitch, 0.0, 1.0 - exp(-8.0 * delta))
	roll = lerpf(roll, 0.0, 1.0 - exp(-8.0 * delta))
	ang = Vector3.ZERO
	orient = Basis.from_euler(Vector3(pitch, yaw, roll), EULER_ORDER_YXZ)


# --- ручное управление крыльями ----------------------------------------------

func _wings(delta: float) -> void:
	var fwd := forward()
	var up := orient.y
	var speed := velocity.length()
	var dx := intent.mouse_delta.x
	var dy := intent.mouse_delta.y

	# W/S: раскрыть или сложить крылья
	var spread_target := data.spread_neutral
	if intent.move.y > 0.0:
		spread_target = 1.0
	elif intent.move.y < 0.0:
		spread_target = 0.0
	spread = move_toward(spread, spread_target, data.spread_rate * delta)

	if is_on_floor() and intent.jump:
		velocity.y = data.jump_velocity

	# Какие крылья слушаются мыши: оба, либо только выбранное (ЛКМ/Q, ПКМ/E)
	var use_l := true
	var use_r := true
	if intent.wing_left != intent.wing_right:
		use_l = intent.wing_left
		use_r = intent.wing_right

	# Сила взмаха = скорость движения мыши вниз (вверх - просто подъём крыла без тяги).
	# Инерция крыла: сила быстро нарастает на ударе и медленно спадает,
	# поэтому серия взмахов даёт ровную тягу, а не рваную.
	var stroke := clampf(maxf(dy, 0.0) / delta / data.full_flap_px_per_sec, 0.0, 1.0)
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

	if is_on_floor():
		# разбег по земле: трение слабое, чтобы можно было взлететь
		yaw -= (dx * 0.003 + intent.move.x * 1.2 * delta)
		_level_on_ground(delta)
		var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(Vector3.ZERO, data.ground_accel * 0.15 * delta)
		velocity.x = horizontal.x
		velocity.z = horizontal.z
		velocity.y -= _gravity * delta
		return

	# крен: мышь по X задаёт скорость крена, разница взмахов добавляет свой
	var p_cmd := 0.0
	if absf(dx) > 0.0:
		p_cmd = -clampf(dx / delta * data.roll_rate_per_px, -data.max_roll_rate, data.max_roll_rate)
	else:
		p_cmd = -roll * data.roll_return
	p_cmd += -(_flap_l - _flap_r) * data.roll_flap_rate

	# угол атаки, к которому тянется нос: раскрытие крыльев сдвигает его вверх (W) или вниз (S)
	var alpha_ref := deg_to_rad(data.trim_aoa_deg) + (spread - data.spread_neutral) * data.spread_pitch_shift
	_air_step(delta, alpha_ref, p_cmd, -intent.move.x * data.rudder_power)


# --- автополёт -------------------------------------------------------------------

func _auto(delta: float) -> void:
	var speed := maxf(velocity.length(), 1.0)
	var hs := Vector2(velocity.x, velocity.z).length()
	var gamma := asin(clampf(velocity.y / speed, -1.0, 1.0))

	# W/S тоже складывают и раскрывают крылья (как в ручном режиме)
	var spread_target := data.spread_neutral
	if intent.move.y > 0.0:
		spread_target = 1.0
	elif intent.move.y < 0.0:
		spread_target = 0.0
	spread = move_toward(spread, spread_target, data.spread_rate * delta)

	# Куда хотим лететь по вертикали: взгляд камеры, W чуть вверх, S круто вниз.
	var max_path := deg_to_rad(data.auto_max_pitch_deg)
	var path_target := clampf(intent.aim_pitch - NEUTRAL_AIM, -max_path, max_path)
	path_target += 0.3 * maxf(intent.move.y, 0.0) + 0.7 * minf(intent.move.y, 0.0)
	path_target = clampf(path_target, -1.2, max_path)
	# Скорость важнее высоты: если она упала ниже скорости лучшего планирования,
	# птица опускает нос и снижается, а не тянет вверх и не срывается.
	var hold_speed := data.glide_speed * 0.95
	path_target -= clampf((hold_speed - speed) * 0.12, 0.0, 0.8)

	# Поворот к направлению камеры: нужная угловая скорость превращается в крен
	var heading := yaw
	if hs > 3.0:
		heading = atan2(-velocity.x, -velocity.z)
	var yaw_error := wrapf(intent.aim_yaw - heading, -PI, PI)
	var omega_max := deg_to_rad(data.assist_turn_rate_deg)
	var omega_wanted := clampf(yaw_error * data.assist_turn_gain, -omega_max, omega_max)
	var roll_limit := deg_to_rad(data.max_roll_deg) * 0.85
	var bank_cmd := clampf(atan(omega_wanted * maxf(hs, 5.0) / _gravity), -roll_limit, roll_limit)
	var p_cmd := clampf((bank_cmd - roll) * data.assist_roll_gain, -data.max_roll_rate, data.max_roll_rate)

	# Угол атаки: сначала нужный для баланса веса, затем поправка за отклонение траектории.
	var cosr := maxf(cos(roll), 0.45)
	var cl_trim := data.cl0 + data.cl_slope * deg_to_rad(data.trim_aoa_deg)
	var ratio := maxf(pow(speed / data.glide_speed, 2.0), 0.05)
	var cl_need := cl_trim * cos(gamma) / cosr / ratio
	var a_ff := (cl_need - data.cl0) / data.cl_slope
	var alpha_ref := a_ff + data.assist_path_gain * (path_target - gamma)
	alpha_ref = clampf(alpha_ref, -0.2, deg_to_rad(data.stall_aoa_deg) * 0.75)

	# Авто-взмахи: тянут до крейсерской скорости и помогают набирать высоту.
	# Тяга падает с ростом скорости, поэтому выше крейсера разгоняет только пикирование.
	if auto_flap and not exhausted:
		var speed_need := clampf((data.cruise_speed - speed) * 0.6, 0.0, 1.0)
		var climb_need := clampf(path_target * 3.0, 0.0, 1.0) * data.auto_climb_assist
		var frac := maxf(speed_need, climb_need)
		var eff := clampf(1.0 - speed / (data.cruise_speed * 1.35), 0.0, 1.0)
		velocity += forward() * frac * data.auto_flap_thrust * eff * delta
		flap_level = frac
		_spent += frac * data.auto_flap_stamina_cost * delta

	_air_step(delta, alpha_ref, p_cmd, 0.0)


# --- срыв и оглушение --------------------------------------------------------------

func _fall(delta: float) -> void:
	# Нет скорости - нет управления: нос тянется по потоку (вниз), птица разгоняется
	# в пикировании и возвращается в автополёт.
	spread = move_toward(spread, 0.5, data.spread_rate * delta)
	var alpha_ref := deg_to_rad(data.trim_aoa_deg)
	_air_step(delta, alpha_ref, -roll * 2.5, 0.0, true)


func _stun(delta: float) -> void:
	# кувырок: никакого управления, только гравитация и сопротивление
	_spin = _spin.move_toward(Vector3.ZERO, 2.0 * delta)
	ang = _spin
	_rotate_body(delta)
	velocity.y -= _gravity * delta
	var horizontal := Vector3(velocity.x, 0.0, velocity.z) * exp(-0.5 * delta)
	if is_on_floor():
		horizontal = horizontal.move_toward(Vector3.ZERO, data.ground_accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	_sync_euler()


# --- аэродинамика --------------------------------------------------------------

## Раскрытие крыльев -> множитель на подъёмную силу и сопротивление.
func _spread_factor(low: float, high: float) -> float:
	var n := data.spread_neutral
	if spread < n:
		return lerpf(low, 1.0, spread / maxf(n, 0.001))
	return lerpf(1.0, high, (spread - n) / maxf(1.0 - n, 0.001))


## Один шаг воздушной физики.
## alpha_ref - угол атаки, к которому тянется нос; p_cmd - желаемая скорость крена (рад/с, + влево);
## yaw_torque - добавочный момент рыскания (подруливание); recover - включить подтягивание носа по потоку.
func _air_step(delta: float, alpha_ref: float, p_cmd: float, yaw_torque: float, recover := false) -> void:
	var vg := data.glide_speed
	var speed := velocity.length()
	var vb := orient.transposed() * velocity
	var vf := -vb.z

	var aoa_now := 0.0
	var beta_now := 0.0
	if speed > 0.5:
		aoa_now = atan2(-vb.y, maxf(vf, 0.0))
		beta_now = atan2(vb.x, maxf(vf, 0.0))
	# при малой скорости воздушные моменты затухают
	var aero_w := clampf(vf / (0.4 * vg), 0.0, 1.0)
	var f_air := clampf(pow(maxf(vf, 0.0) / vg, 2.0), 0.12, 2.5)
	var damp := sqrt(f_air)

	# Скоординированный вираж: на крене нос должен идти по дуге, и это не считается качкой.
	var bank := roll
	var hs_v := maxf(vf, 6.0)
	var omega_vert := _gravity * tan(clampf(bank, -1.2, 1.2)) / hs_v
	var coord := Vector3(omega_vert * sin(bank), omega_vert * cos(bank), 0.0)

	var torque := Vector3.ZERO
	torque.x = -data.pitch_stability * f_air * (aoa_now - alpha_ref) * aero_w - data.pitch_damping * damp * (ang.x - coord.x)
	torque.y = -data.yaw_stability * f_air * beta_now * aero_w - data.yaw_damping * damp * (ang.y - coord.y) + yaw_torque
	if recover:
		torque += _recover_torque() * (1.0 - aero_w)
	ang += torque * delta

	# крен: первый порядок к желаемой скорости, мягкий предел по углу
	var max_bank := deg_to_rad(data.max_roll_deg)
	var p := p_cmd
	if bank > max_bank and p > 0.0:
		p = -(bank - max_bank) * 3.0
	elif bank < -max_bank and p < 0.0:
		p = -(bank + max_bank) * 3.0
	ang.z = lerpf(ang.z, p, 1.0 - exp(-data.roll_authority * delta))
	ang.x = clampf(ang.x, -5.0, 5.0)
	ang.y = clampf(ang.y, -4.0, 4.0)
	ang.z = clampf(ang.z, -4.0, 4.0)

	_rotate_body(delta)

	# силы считаем уже по новой ориентации
	vb = orient.transposed() * velocity
	vf = -vb.z
	speed = velocity.length()
	velocity.y -= _gravity * delta

	lift_acc = 0.0
	drag_acc = 0.0
	stalled = false
	if speed > 0.5:
		var vdir := velocity / speed
		aoa = atan2(-vb.y, maxf(vf, 0.0))
		beta = atan2(vb.x, maxf(vf, 0.0))
		var facing := clampf(vf / speed, 0.0, 1.0)

		var stall := deg_to_rad(data.stall_aoa_deg)
		var cl_max := data.cl0 + data.cl_slope * stall
		var cl := 0.0
		var stall_f := 0.0
		if aoa > stall:
			# срыв потока: подъёмная сила падает, сопротивление растёт
			stall_f = clampf((aoa - stall) / 0.25, 0.0, 1.0)
			cl = lerpf(cl_max, 0.45, stall_f)
			stalled = true
		else:
			cl = maxf(data.cl0 + data.cl_slope * aoa, data.cl0 - data.cl_slope * stall)
		cl *= _spread_factor(data.fold_lift, data.open_lift) * facing

		# масштаб подобран так, чтобы на glide_speed и trim_aoa подъёмная сила равнялась весу
		var cl_trim := data.cl0 + data.cl_slope * deg_to_rad(data.trim_aoa_deg)
		var k_l := _gravity / (cl_trim * vg * vg)
		var l := minf(k_l * cl * speed * speed, _gravity * data.max_lift_g)
		lift_acc = l
		var lift_dir := orient.x.cross(vdir)
		if lift_dir.length() > 0.05:
			velocity += lift_dir.normalized() * l * delta

		# сопротивление: параболическая поляра, на glide_speed даёт качество glide_ratio
		var cd_trim := cl_trim / data.glide_ratio
		var cd0 := 0.5 * cd_trim
		var k_i := 0.5 * cd_trim / (cl_trim * cl_trim)
		var cd := cd0 + k_i * cl * cl + stall_f * 0.35
		cd *= _spread_factor(data.fold_drag, data.open_drag)
		var over := maxf(speed / vg - data.overspeed_start, 0.0)
		cd *= 1.0 + data.overspeed_drag * over * over
		var d := k_l * cd * speed * speed
		drag_acc = d
		velocity -= vdir * minf(d * delta, speed)

		# боковая сила гасит скольжение (скорость выравнивается по носу)
		var side := orient.x * orient.x.dot(velocity)
		velocity -= side * (1.0 - exp(-data.side_force * f_air * delta)) * facing

	load_g = lift_acc / _gravity

	# восходящие потоки
	if updraft.is_valid():
		var w: float = updraft.call(global_position)
		if w > 0.0 and velocity.y < 7.0:
			velocity.y += w * delta

	velocity = velocity.limit_length(vg * 3.2)
	_sync_euler()


## Подтягивание носа к вектору скорости (с уклоном вниз): работает, когда скорости не хватает
## для воздушных моментов (срыв, падение хвостом вперёд).
func _recover_torque() -> Vector3:
	var target := (velocity + Vector3.DOWN * 3.0).normalized()
	var f := forward()
	var axis_w := f.cross(target)
	var axis_b := orient.transposed() * axis_w
	if f.dot(target) < -0.9 and axis_w.length() < 0.3:
		axis_b = Vector3(1.0, 0.0, 0.0)
	axis_b.z = 0.0
	return axis_b * 7.0


func _rotate_body(delta: float) -> void:
	var w := ang.length()
	if w > 0.0001:
		orient = (orient * Basis(ang / w, w * delta)).orthonormalized()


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
			if flap_level > 0.1:
				target_l = sin(_time * 11.0) * 0.8 * minf(flap_level + 0.3, 1.0)
				target_r = target_l
			else:
				target_l = 0.05 * sin(_time * 2.0)
				target_r = target_l
		Mode.WINGS:
			target_l = wing_l * 0.95
			target_r = wing_r * 0.95
		Mode.STUN:
			target_l = sin(_time * 17.0) * 0.6
			target_r = -target_l
		Mode.FALL:
			target_l = sin(_time * 14.0) * 0.5
			target_r = target_l
	_model.pose(target_l, target_r, spread, mode == Mode.GROUND, delta)
