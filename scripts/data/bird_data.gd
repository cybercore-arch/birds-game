class_name BirdData
extends Resource
## Все различия между птицами лежат здесь. Новая птица = новый .tres файл
## в res://data/birds/, код менять не нужно.
## Все числа можно крутить на лету: F1 в игре, потом C копирует значения в буфер.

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
@export var flap_stamina_cost := 14.0       ## расход в секунду при полной силе ручных взмахов
@export var auto_flap_stamina_cost := 7.0   ## расход в секунду при работе авто-взмахов
@export var stamina_regen_glide := 8.0      ## восстановление в секунду при планировании
@export var stamina_regen_ground := 25.0
@export var exhausted_recover := 0.3        ## после полного истощения взмахи вернутся при этой доле выносливости

@export_group("Аэродинамика")
@export var glide_speed := 17.0             ## скорость, на которой при нейтральных крыльях подъёмная сила равна весу
@export var min_flight_speed := 8.5         ## ниже этой скорости птица считается сорвавшейся (режим падения)
@export var glide_ratio := 9.0              ## качество планирования на glide_speed: сколько метров вперёд на метр высоты
@export var trim_aoa_deg := 5.7             ## угол атаки, на который нос сам выходит при нейтральных крыльях
@export var cl0 := 0.35                     ## подъёмная сила при нулевом угле атаки
@export var cl_slope := 4.2                 ## прирост подъёмной силы на радиан угла атаки
@export var stall_aoa_deg := 17.0           ## угол атаки срыва потока
@export var max_lift_g := 3.0               ## предел перегрузки
@export var overspeed_start := 1.2          ## с какой скорости (в долях glide_speed) воздух начинает резко держать
@export var overspeed_drag := 10.0          ## насколько резко растёт сопротивление выше этой скорости
@export var side_force := 1.5               ## сила, гасящая боковое скольжение

@export_group("Крылья: раскрытие (W/S)")
@export var spread_neutral := 0.6           ## положение крыльев без нажатий: 0 сложены, 1 раскрыты
@export var spread_rate := 2.5              ## как быстро крылья раскрываются и складываются
@export var spread_pitch_shift := 0.42      ## на сколько радиан раскрытие сдвигает угол атаки (нос вверх / вниз)
@export var fold_lift := 0.25               ## доля подъёмной силы при сложенных крыльях
@export var open_lift := 1.25               ## и при полностью раскрытых
@export var fold_drag := 0.4                ## доля сопротивления при сложенных крыльях
@export var open_drag := 2.2                ## и при раскрытых (воздушный тормоз)

@export_group("Устойчивость и повороты")
@export var pitch_stability := 22.0         ## насколько сильно нос тянется по потоку воздуха
@export var pitch_damping := 7.0            ## гашение качки носом
@export var yaw_stability := 12.0           ## то же по курсу (флюгер)
@export var yaw_damping := 5.0
@export var rudder_power := 3.0             ## подруливание A/D в режиме крыльев
@export var roll_authority := 6.0           ## как быстро крен догоняет команду
@export var roll_rate_per_px := 0.0012      ## рад/с крена на каждый пиксель/с движения мыши по X
@export var max_roll_rate := 2.4
@export var max_roll_deg := 70.0
@export var roll_return := 0.4              ## возврат крена к нулю без ввода в режиме крыльев, рад/с на рад

@export_group("Ручные крылья (Ctrl)")
@export var max_flap_accel := 15.0          ## предельное ускорение от взмахов, м/с^2
@export var full_flap_px_per_sec := 600.0   ## скорость мыши вниз, дающая полную силу взмаха
@export var flap_lift_ratio := 0.6          ## какая доля взмаха идёт вверх (больше g/max_flap_accel: умеет зависать)
@export var flap_thrust_ratio := 0.9        ## какая доля взмаха идёт вперёд
@export var flap_speed_falloff := 1.6       ## взмахи перестают разгонять на скорости glide_speed * это число
@export var roll_flap_rate := 2.2           ## дополнительный крен от разницы взмахов левого и правого крыла

@export_group("Автополёт")
@export var cruise_speed := 19.0            ## скорость, которую держат авто-взмахи
@export var auto_flap_thrust := 4.5         ## максимальная тяга авто-взмахов, м/с^2
@export var auto_climb_assist := 0.5        ## насколько авто-взмахи помогают набирать высоту
@export var auto_max_pitch_deg := 45.0      ## предельный угол набора высоты по взгляду камеры
@export var assist_path_gain := 0.9         ## насколько сильно стабилизатор тянет к нужному углу набора высоты
@export var assist_turn_gain := 1.4         ## резкость выхода на курс камеры
@export var assist_turn_rate_deg := 85.0    ## предел желаемой скорости поворота
@export var assist_roll_gain := 2.5         ## как быстро стабилизатор выставляет нужный крен
