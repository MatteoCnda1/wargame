extends Node3D
## Scripted demo of the greybox duel, for off-screen captures (no human input).
## The player unit is driven by a ScriptedController: walk, run, sprint, a 3-hit chain, a heavy
## attack, block, dodge. The opponent (also scripted) swings back. The camera switches from
## third to first person halfway.
##   tools/render_offscreen.sh capture res://tests/duel/duel_demo.tscn <dir> 350 30

const SWITCH_TICK: int = 350
const OPPONENT_Z: float = -14.0

@onready var duel: DuelGreybox = $Duel

var _tick: int = 0


func _ready() -> void:
	var player := duel.player
	var opponent := duel.dummy
	opponent.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, OPPONENT_Z))
	opponent.look_yaw = PI
	opponent.health.max_value = 400.0
	opponent.health.reset()
	opponent.set_controller(_opponent_script()).free()
	player.set_controller(_player_script())


func _physics_process(_delta: float) -> void:
	_tick += 1
	if _tick == SWITCH_TICK:
		duel.rig.set_mode(UnitCameraRig.Mode.FIRST_PERSON)


func _player_script() -> ScriptedController:
	return ScriptedController.new() \
		.look(0, 0.0, 0.0) \
		.run(0, false).move(0, Vector2(0.0, 1.0)) \
		.run(90, true) \
		.sprint(160, true).sprint(259, false).stop(260) \
		.attack(275).attack(301).attack(327) \
		.attack(392, 30) \
		.block(485, true).block(578, false) \
		.dodge(603, Vector2(1.0, 0.0)) \
		.attack(650)


func _opponent_script() -> ScriptedController:
	return ScriptedController.new() \
		.attack(500).attack(540) \
		.attack(600) \
		.block(640, true)
