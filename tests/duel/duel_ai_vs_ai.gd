extends Node3D
## Duel AI against duel AI, for off-screen captures and for watching how the AI fights.
## A spectator camera circles the fighters; when one of them dies, both are put back on their
## feet after a short pause, with the next seeds, so the scene can run for as long as needed.
##   flock /tmp/wargame-gpu.lock env RESOLUTION=1280x720 tools/render_offscreen.sh capture res://tests/duel/duel_ai_vs_ai.tscn <dir> 900 30

const RESET_PAUSE_TICKS: int = 150
const SPAWN_A: Vector3 = Vector3(0.0, 0.0, 4.0)
const SPAWN_B: Vector3 = Vector3(0.0, 0.0, -4.0)

@export_enum("easy", "normal", "hard") var difficulty_a: int = 2
@export_enum("easy", "normal", "hard") var difficulty_b: int = 1
## Replaces the second AI by a relentless attacker (light swings, every 4th a held heavy feint):
## shows how the first AI answers attacks, dodges and feints (see duel_ai_showcase.tscn).
@export var scripted_attacker: bool = false
@export var base_seed: int = 7
## Both fighters without a shield: the swords parry and bind each other (docs/TECH.md 5.11, `duel_ai_swords.tscn`).
@export var sword_only: bool = false
## Radians per second around the fighters (0 = fixed side view).
@export var orbit_speed: float = 0.1
@export var camera_distance: float = 4.6
@export var camera_height: float = 1.7

@onready var duel: DuelGreybox = $Duel

var camera: Camera3D
var _fighters: Array[Unit] = []
var _controllers: Array[DuelAIController] = []
var _round: int = 0
var _dead_ticks: int = 0
var _angle: float = 0.9
var _hud_hint: Label


func _ready() -> void:
	_fighters = [duel.player, duel.dummy]
	if sword_only:
		for unit: Unit in _fighters:
			unit.equipment.shield = null
			(unit.visual as UnitVisual).show_shield = false
			((unit.visual as UnitVisual).get("_shield_node") as Node3D).visible = false
	duel.dummy.global_transform = Transform3D(Basis(Vector3.UP, PI), SPAWN_B)
	duel.dummy.look_yaw = PI
	for i: int in 2:
		var controller := DuelAIController.new()
		controller.difficulty = load("res://game/data/ai/duel_ai_%s.tres" % DuelGreybox.DIFFICULTIES[difficulty_a if i == 0 else difficulty_b]) as DuelAIDifficulty
		controller.rng_seed = base_seed * 100 + i
		_controllers.append(controller)
	duel.player.set_controller(_controllers[0])
	var second: UnitController = _controllers[1]
	if scripted_attacker:
		var attacker := DuelAttackLoopController.new()
		attacker.period = 55
		attacker.heavy_every = 4
		attacker.heavy_feint_ticks = 26
		attacker.target = duel.player
		second = attacker
		for unit: Unit in _fighters:
			unit.health.max_value = 1.0e6
			unit.health.reset()
	var old := duel.dummy.set_controller(second)
	if old != null:
		old.free()
	if scripted_attacker:
		_controllers[1].free()
		_controllers.remove_at(1)
	camera = Camera3D.new()
	camera.fov = 58.0
	camera.far = 400.0
	add_child(camera)
	camera.current = true
	_update_camera(0.0)


func _physics_process(_delta: float) -> void:
	if scripted_attacker:
		return
	if _fighters[0].is_dead or _fighters[1].is_dead:
		_dead_ticks += 1
		if _dead_ticks >= RESET_PAUSE_TICKS:
			_next_round()
	else:
		_dead_ticks = 0


func _next_round() -> void:
	_round += 1
	_dead_ticks = 0
	_fighters[0].respawn(Transform3D(Basis.IDENTITY, SPAWN_A))
	_fighters[1].respawn(Transform3D(Basis(Vector3.UP, PI), SPAWN_B))
	for i: int in _controllers.size():
		_controllers[i].reseed(base_seed * 100 + i + _round * 17)
	print("Round ", _round + 1)


func _process(delta: float) -> void:
	_angle += orbit_speed * delta
	_update_camera(delta)


func _update_camera(_delta: float) -> void:
	var a := _fighters[0].global_position
	var b := _fighters[1].global_position
	var middle := (a + b) * 0.5 + Vector3(0.0, 1.1, 0.0)
	# Stay on the side of the fight (perpendicular to the line between the fighters), so both
	# bodies and the blades stay readable.
	var line := b - a
	line.y = 0.0
	var side := Vector3(-line.z, 0.0, line.x).normalized() if line.length() > 0.1 else Vector3.RIGHT
	var offset := side.rotated(Vector3.UP, sin(_angle) * 0.9) * camera_distance
	camera.global_position = middle + offset + Vector3(0.0, camera_height, 0.0)
	camera.look_at(middle, Vector3.UP)
