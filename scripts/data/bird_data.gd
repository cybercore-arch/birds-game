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

@export_group("Полёт: скорости")
@export var glide_speed := 16.0             ## скорость, на которой подъёмная сила равна весу
@export var min_flight_speed := 7.0         ## ниже этой скорости птица срывается и падает
@export var cruise_speed := 18.0            ## стартовая скорость автополёта
@export var max_speed := 34.0
@export var thrust_accel := 16.0            ## ускорение автополёта
@export var brake_accel := 12.0
@export var drag := 0.003                   ## сопротивление воздуха (квадратичное)
@export var align_side := 4.0               ## как быстро гасится боковое скольжение
@export var align_up := 1.0                 ## как быстро скорость выравнивается по носу (ручной режим)

@export_group("Крылья (Ctrl)")
@export var flap_power := 0.03              ## м/с импульса на пиксель движения мыши вниз
@export var flap_lift_ratio := 1.0          ## какая доля взмаха идёт вверх
@export var flap_thrust_ratio := 0.7        ## какая доля взмаха идёт вперёд
@export var max_flap_per_tick := 90.0       ## ограничение рывка мыши (пикселей за тик)
@export var roll_mouse_sens := 0.006        ## рад крена на пиксель по оси X
@export var roll_flap_gain := 0.004         ## крен от разницы взмахов левого и правого крыла
@export var max_roll_deg := 65.0
@export var roll_response := 6.0
@export var roll_return := 0.6              ## рад/с: возврат крена к нулю без ввода
@export var bank_turn_rate := 1.6           ## рад/с поворота при крене 90°
@export var pitch_rate_deg := 70.0
@export var key_yaw_rate_deg := 40.0

@export_group("Автополёт")
@export var auto_turn_rate_deg := 100.0
@export var auto_pitch_response := 3.0
@export var auto_max_pitch_deg := 50.0
