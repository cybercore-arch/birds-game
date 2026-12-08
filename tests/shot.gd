extends SceneTree
## Снимок кадров (нужен xvfb):
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-method gl_compatibility --rendering-driver opengl3 --path . --script res://tests/shot.gd -- /папка [eagle]
## Кадры: ground, flight, dive, turn (png).

class Pilot:
	extends BirdController
	var turn := false
	var dive := false
	func poll(intent: BirdIntent) -> void:
		intent.move = Vector2(0, -1) if dive else Vector2.ZERO
		intent.jump = false
		intent.wings = false
		intent.mouse_delta = Vector2.ZERO
		intent.toggle_auto_flap = false
		intent.aim_yaw = 1.2 if turn else 0.0
		intent.aim_pitch = CameraRig.NEUTRAL_PITCH

var main_node: Node3D
var pilot := Pilot.new()
var frames := 0
var out_dir := "/tmp"
var bird_index := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	if "eagle" in args:
		bird_index = 1
	main_node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_node)


func _process(_delta: float) -> bool:
	frames += 1
	var b: Bird = main_node.bird
	if frames == 2:
		main_node._select_bird(bird_index)
		b.controller = pilot
		b.auto_flap = true
	if frames == 8:
		_save("ground")
	if frames == 10:
		b.launch(Vector3(150, 100, 160), 0.0, 0.0, Vector3(0, 0, -b.data.cruise_speed))
	if frames == 90:
		_save("flight")
		pilot.dive = true
	if frames == 170:
		_save("dive")
		pilot.dive = false
		pilot.turn = true
	if frames == 230:
		_save("turn")
	return frames > 232


func _save(shot: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png("%s/%s_%d.png" % [out_dir, shot, bird_index])
	print("saved ", shot, " ", img.get_size())
