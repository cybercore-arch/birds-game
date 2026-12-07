class_name BirdData
extends Resource
## Все различия между птицами лежат здесь. Новая птица = новый .tres файл
## в res://data/birds/, код менять не нужно.

@export var display_name := "Птица"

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
@export var flap_stamina_cost := 22.0       ## расход в секунду при полной силе ручных взмахов
@export var auto_flap_stamina_cost := 7.0   ## расход в секунду при работе авто-взмахов
@export var stamina_regen_glide := 7.0      ## восстановление в секунду при планировании
@export var stamina_regen_ground := 25.0
@export var exhausted_recover := 0.3        ## после полного истощения взмахи вернутся при этой доле выносливости

@export_group("Аэродинамика")
@export var glide_speed := 16.0             ## скорость, на которой подъёмная сила равна весу при ровных крыльях
@export var min_flight_speed := 8.0         ## ниже этой скорости птица срывается (режим падения)
@export var drag := 0.0035                  ## сопротивление воздуха (квадратичное)
@export var overspeed_drag := 3.0           ## дополнительное сопротивление выше glide_speed: не даёт разгоняться вечно
@export var induced_drag := 1.5             ## цена резких виражей и подъёмов
@export var aoa_ref_deg := 20.0             ## угол атаки, на котором подъёмная сила удваивается
@export var stall_aoa_deg := 28.0           ## угол атаки срыва потока
@export var max_lift_g := 2.6               ## предел перегрузки
@export var align_side := 2.0               ## как быстро скорость выравнивается по носу по курсу
@export var turn_gain := 1.0                ## множитель скорости поворота на крене
@export var air_brake := 2.5                ## во сколько раз растёт сопротивление при торможении (S)

@export_group("Крылья (Ctrl)")
@export var max_flap_accel := 16.0          ## предельное ускорение от взмахов, м/с^2
@export var full_flap_px_per_sec := 600.0   ## скорость мыши вниз, дающая полную силу взмаха
@export var flap_lift_ratio := 1.0          ## какая доля взмаха идёт вверх
@export var flap_thrust_ratio := 0.7        ## какая доля взмаха идёт вперёд
@export var flap_speed_falloff := 1.6       ## взмахи перестают разгонять на скорости glide_speed * это число
@export var roll_mouse_sens := 0.004        ## рад крена на пиксель по оси X
@export var roll_flap_rate := 2.5           ## рад/с крена от разницы взмахов левого и правого крыла
@export var max_roll_deg := 65.0
@export var roll_response := 6.0
@export var roll_return := 0.5              ## рад/с: возврат крена к нулю без ввода
@export var pitch_rate_deg := 70.0          ## скорость подъёма/опускания носа (Space / Shift)
@export var stability := 0.8                ## как быстро нос сам выравнивается по потоку, если нос не трогать
@export var key_yaw_rate_deg := 40.0        ## подруливание A/D

@export_group("Автополёт")
@export var cruise_speed := 18.0            ## скорость, которую держат авто-взмахи
@export var boost_speed := 7.0              ## прибавка к скорости при удержании W (дорого по выносливости)
@export var auto_flap_thrust := 5.0         ## максимальная тяга авто-взмахов, м/с^2
@export var auto_turn_rate_deg := 110.0     ## предел желаемой угловой скорости поворота
@export var auto_pitch_response := 3.0
@export var auto_max_pitch_deg := 50.0      ## предельный угол набора высоты / пикирования
@export var auto_climb_assist := 0.5        ## насколько сильно авто-взмахи помогают набирать высоту
