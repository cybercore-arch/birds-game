class_name BirdIntent
extends RefCounted
## Что хочет сделать птица в этом тике. Заполняется контроллером
## (игрок, бот, сеть), птица про клавиатуру ничего не знает.

var move := Vector2.ZERO        ## x: вправо(+)/влево(-), y: вперёд(+)/назад(-)
var run := false
var jump := false               ## нажатие за этот тик
var wings := false              ## режим крыльев (Ctrl)
var wing_left := false          ## управлять только левым крылом
var wing_right := false         ## управлять только правым крылом
var mouse_delta := Vector2.ZERO ## движение мыши за тик (только в режиме крыльев)
var aim_yaw := 0.0              ## куда смотрит камера (для земли и автополёта)
var aim_pitch := 0.0
