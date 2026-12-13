extends Node3D
## Scripted first person demo, for off-screen captures and the shield measurement: the player stands
## (shield at rest), walks a few steps, swings three light blows and a heavy one, then raises the shield (parry)
## while the opponent swings at it. Mannequins on both sides.
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/first_person_demo.tscn <dir> 720 30

const OPPONENT_Z: float = 3.2

## Only the rest pose, then a parry and a blow: to tune the view (first_person_tune.tscn).
@export var short: bool = false

@onready var duel: DuelGreybox = $Duel

var _tick: int = 0


func _ready() -> void:
	var player := duel.player
	var opponent := duel.dummy
	player.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 6.0))
	opponent.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, OPPONENT_Z))
	opponent.look_yaw = PI
	opponent.health.max_value = 1.0e5
	opponent.health.reset()
	opponent.set_controller(_opponent_script()).free()
	player.set_controller(_player_script())
	duel.rig.set_mode(UnitCameraRig.Mode.FIRST_PERSON)


func _player_script() -> ScriptedController:
	if short:
		return ScriptedController.new().look(0, 0.0, 0.0).stop(0).block(60, true).block(110, false).attack(125)
	return ScriptedController.new() \
		.look(0, 0.0, 0.0) \
		.stop(0) \
		.run(60, false).move(60, Vector2(0.0, 1.0)) \
		.stop(85) \
		.attack(190).attack(222).attack(254) \
		.attack(310, 30) \
		.block(400, true).block(520, false) \
		.dodge(560, Vector2(-1.0, 0.0))


func _opponent_script() -> ScriptedController:
	return ScriptedController.new() \
		.attack(430).attack(470).attack(505)
