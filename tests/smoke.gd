extends SceneTree
## Дымовой тест без окна:
##   godot --headless --fixed-fps 60 --path . --script res://tests/smoke.gd
## Проходит сценарий: стоим -> идём -> взлетаем взмахами -> автополёт -> крен одним крылом.

class ScriptedController:
	extends BirdController
	var frame := 0
	var bird: Bird
	func poll(intent: BirdIntent) -> void:
		frame += 1
		intent.aim_yaw = 0.0
		intent.aim_pitch = CameraRig.NEUTRAL_PITCH
		intent.move = Vector2.ZERO
		intent.run = false
		intent.jump = false
		intent.wings = false
		intent.wing_left = false
		intent.wing_right = false
		intent.mouse_delta = Vector2.ZERO
		if frame > 60 and frame <= 120:
			intent.move = Vector2(0, 1)
			intent.run = true
		elif frame > 150 and frame <= 330:
			# Ctrl зажат: серия взмахов (3 тика вниз по 25 px, 3 тика вверх)
			intent.wings = true
			var phase := (frame - 150) % 8
			if phase < 3:
				intent.mouse_delta = Vector2(0, 25)
			elif phase < 6:
				intent.mouse_delta = Vector2(0, -25)
		elif frame > 330 and frame <= 480:
			pass # автополёт
		elif frame > 480 and frame <= 600:
			intent.wings = true
			intent.wing_left = true
			var phase2 := (frame - 480) % 8
			if phase2 < 3:
				intent.mouse_delta = Vector2(0, 25)
			elif phase2 < 6:
				intent.mouse_delta = Vector2(0, -25)

var main_node: Node3D
var ctrl := ScriptedController.new()
var frames := 0


func _initialize() -> void:
	main_node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_node)


func _process(_delta: float) -> bool:
	frames += 1
	if frames == 2:
		var bird: Bird = main_node.bird
		ctrl.bird = bird
		if "eagle" in OS.get_cmdline_user_args():
			main_node._select_bird(1)
		bird.controller = ctrl
		print("TREES/ROCKS built, spawn=", main_node.world.spawn_position())
	if frames > 2 and frames % 30 == 0:
		var b: Bird = main_node.bird
		print("f%d mode=%s pos=(%.1f, %.1f, %.1f) speed=%.1f roll=%.2f yaw=%.2f pitch=%.2f" % [
			ctrl.frame, Bird.MODE_NAMES[b.mode], b.global_position.x, b.global_position.y,
			b.global_position.z, b.velocity.length(), b.roll, b.yaw, b.pitch])
	return frames > 640
