extends Node3D
## Точка входа: собирает мир, птицу, контроллер игрока, камеру и HUD.

const BIRD_FILES := [
	"res://data/birds/hummingbird.tres",
	"res://data/birds/eagle.tres",
]
const BOUNDS := 330.0
const RESPAWN_DELAY := 1.5

var world: World
var bird: Bird
var rig: CameraRig
var player: PlayerController

var _respawning := false
var _birds: Array[BirdData] = []   ## рабочие копии (панель F1 меняет их, а не файлы)
var _streaks: WindStreaks


func _ready() -> void:
	world = World.new()
	add_child(world)

	for path in BIRD_FILES:
		var copy: BirdData = (load(path) as BirdData).duplicate()
		copy.set_meta("source_path", path)
		_birds.append(copy)

	bird = Bird.new()
	bird.data = _birds[0]
	bird.updraft = world.updraft_at
	bird.died.connect(_on_bird_died)
	add_child(bird)

	rig = CameraRig.new()
	add_child(rig)

	player = PlayerController.new()
	player.camera_rig = rig
	add_child(player)
	bird.controller = player
	player.bird = bird

	var hud := Hud.new()
	hud.bird = bird
	add_child(hud)

	var tuner := Tuner.new()
	tuner.bird = bird
	add_child(tuner)

	_streaks = WindStreaks.new()
	_streaks.target = bird
	add_child(_streaks)

	_select_bird(0)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_1:
				_select_bird(0)
			KEY_2:
				_select_bird(1)
			KEY_R:
				_respawn()


func _physics_process(_delta: float) -> void:
	if bird.global_position.y < -80.0 or Vector2(bird.global_position.x, bird.global_position.z).length() > BOUNDS:
		_respawn()


func _select_bird(index: int) -> void:
	bird.apply_data(_birds[index])
	rig.distance = clampf(bird.data.size * bird.data.wing_span * 1.9, 2.4, 12.0)
	rig.look_height = bird.data.size * 0.6
	rig.set_target(bird)
	_respawn()


func _respawn() -> void:
	_respawning = false
	bird.teleport(world.spawn_position(), 0.0)
	rig.yaw = 0.0
	rig.pitch = CameraRig.NEUTRAL_PITCH


func _on_bird_died() -> void:
	if _respawning:
		return
	_respawning = true
	await get_tree().create_timer(RESPAWN_DELAY).timeout
	if _respawning:
		_respawn()
