class_name BirdData
extends Resource
## Все различия между птицами лежат здесь. Новая птица = новый .tres файл
## в res://data/birds/, код менять не нужно.
## Все числа можно крутить на лету: F1 в игре, потом C копирует значения в буфер.

@export var display_name := "Птица"
@export_enum("Самолёт", "Вертолёт") var flight_model := 0  ## 0 - аркадный самолёт, 1 - вертолёт (прямое управление)

@export_group("Внешний вид")
@export var size := 1.0                     ## множитель размера модели (1.0 = ~0.9 м в длину)
@export var body_color := Color(0.5, 0.35, 0.2)
@export var head_color := Color(0.5, 0.35, 0.2)
@export var wing_color := Color(0.4, 0.28, 0.16)
@export var beak_color := Color(0.9, 0.7, 0.2)
@export var wing_span := 1.0                ## длина крыла относительно тела
@export var beak_length := 1.0
@export var tail_length := 1.0

@export_group("Земля")
@export var walk_speed := 3.0
@export var run_speed := 6.0
@export var ground_accel := 30.0
@export var jump_velocity := 4.0

@export_group("Здоровье и выносливость")
@export var max_health := 100.0
@export var crash_speed := 14.0             ## удар о препятствие быстрее этого (м/с) ранит и оглушает
@export var crash_damage := 4.0             ## урон за каждый м/с сверх crash_speed
@export var stamina_max := 100.0
@export var flap_stamina_cost := 14.0       ## расход в секунду: взмахи (взлёт и зажатый Ctrl в воздухе)
@export var sprint_stamina_cost := 6.0      ## расход в секунду при разгоне на W
@export var dash_stamina_cost := 12.0       ## расход на один рывок в сторону
@export var burst_stamina_cost := 15.0      ## расход на один рывок вперёд (Shift)
@export var stamina_regen_glide := 8.0      ## восстановление в секунду в полёте
@export var stamina_regen_ground := 25.0
@export var exhausted_recover := 0.3        ## после полного истощения силы вернутся при этой доле выносливости

@export_group("Скорость")
@export var min_flight_speed := 8.0         ## ниже этой скорости птица сорвалась в падение
@export var brake_speed := 9.0              ## скорость при торможении на S
@export var cruise_speed := 18.0            ## скорость, когда ничего не нажато
@export var max_speed := 28.0               ## разгон на W
@export var flap_boost_speed := 24.0        ## скорость при зажатом Ctrl в воздухе (взмахи)
@export var max_dive_speed := 42.0          ## предел скорости в пикировании
@export var speed_response := 1.6           ## как быстро скорость догоняет желаемую (1/с)
@export var slope_accel := 28.0             ## пике разгоняет, набор высоты тормозит (м/с^2 при вертикальном движении)

@export_group("Повороты")
@export var turn_rate_deg := 150.0          ## предельная скорость поворота к взгляду камеры, градусов в секунду
@export var turn_response := 9.0            ## резкость выхода на направление камеры
@export var pitch_gain := 1.3               ## угол набора/снижения на градус взгляда камеры вверх/вниз
@export var max_climb_deg := 55.0           ## предельный угол набора высоты на полной скорости
@export var max_dive_deg := 80.0
@export var bank_per_turn := 0.5            ## крен (рад) на каждый рад/с поворота
@export var max_bank_deg := 60.0

@export_group("Рывки")
@export var dash_distance := 6.5            ## Q/E: смещение в сторону, м
@export var dash_time := 0.7                ## длительность рывка в сторону, с (плавный разгон и торможение)
@export var dash_cooldown := 1.0
@export var burst_speed := 12.0             ## Shift в воздухе: прибавка скорости вперёд, затухает
@export var burst_time := 0.9               ## за сколько секунд прибавка затухает
@export var burst_cooldown := 2.0

@export_group("Взмахи (Ctrl на земле и в воздухе)")
@export var max_flap_accel := 24.0          ## ускорение от взмахов, м/с^2
@export var flap_lift_ratio := 0.85         ## доля, идущая вверх (больше g/max_flap_accel: умеет зависать)
@export var flap_thrust_ratio := 0.9        ## доля, идущая вперёд
@export var flap_speed_falloff := 1.6       ## взмахи перестают разгонять на скорости min_flight_speed * это число * 2

@export_group("Вертолётный полёт (flight_model = 1)")
@export var heli_speed := 11.0              ## WASD относительно камеры
@export var heli_sprint_speed := 19.0       ## с Shift (тратит выносливость)
@export var heli_climb_speed := 7.0         ## Space вверх, Ctrl вниз
@export var heli_accel := 16.0              ## разгон и торможение, м/с^2
@export var heli_turn_rate_deg := 260.0     ## поворот носа к камере
@export var heli_tilt := 0.45               ## наклон корпуса от скорости, рад
@export var heli_sprint_stamina_cost := 10.0
