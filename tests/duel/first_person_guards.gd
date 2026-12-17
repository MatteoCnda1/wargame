extends DemoStage
## First person guard review: the player holds the shield up against an attacking AI (hard), at contact
## range. The guard comes from the environment variable FP_GUARD: `edge` (the default: the upper edge of the
## shield just under the eyes, look over the rim) or `high` (the shield in front of the face). FP_OVERDRAW=0 switches the overdrawn
## shield off (what the game drew before).
##   FP_GUARD=high flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/first_person_guards.tscn 360 <dir> guard_high 30 3
const GUARDS: Dictionary = {
	"edge": "res://game/data/visual/first_person_view.tres",
	"high": "res://game/data/visual/first_person_view_high.tres",
}

var _player: Unit
var _enemy: Unit
var _rig: UnitCameraRig
var _guard: String = "edge"
var _parried: int = 0
var _hit: int = 0


## Faces the enemy, walks up to contact range and keeps the shield up.
class Guardian extends UnitController:
	var target: Unit

	func produce(unit: Unit, tick: int) -> UnitCommand:
		var cmd := UnitCommand.new()
		cmd.tick = tick
		cmd.look_yaw = unit.look_yaw
		if target == null or target.is_dead:
			return cmd
		var off := target.global_position - unit.global_position
		var distance := Vector2(off.x, off.z).length()
		if distance > 0.01:
			cmd.look_yaw = atan2(-off.x, -off.z)
		cmd.block = true
		if distance > 1.25 and unit.combat_state != Unit.CombatState.BLOCK_IMPACT:
			cmd.move = Vector2(0.0, 1.0)
			cmd.run = false
		return cmd


func _ready() -> void:
	super()
	CombatResolver.new_game()
	_guard = OS.get_environment("FP_GUARD") if GUARDS.has(OS.get_environment("FP_GUARD")) else "edge"
	var guardian := Guardian.new()
	# FP_SHIELD=heater: the player carries the ecu (pointed shield) instead of the round one.
	var stats: UnitStats = load("res://game/data/units/infantry_scutcheon_stats.tres") as UnitStats if OS.get_environment("FP_SHIELD") == "heater" else null
	_player = spawn(Vector3(0.0, 0.0, 3.0), 0.0, 1, 0, guardian, 1.0e6, stats)
	var ai := DuelAIController.new()
	ai.difficulty = load("res://game/data/ai/duel_ai_hard.tres") as DuelAIDifficulty
	ai.rng_seed = 4242
	_enemy = spawn(Vector3(0.0, 0.0, -1.0), PI, 2, 1, ai, 1.0e6)
	ai.set_target(_player)
	guardian.target = _enemy
	_rig = UnitCameraRig.new()
	_rig.target = _player
	add_child(_rig)
	_rig.camera.current = true
	_rig.set_mode(UnitCameraRig.Mode.FIRST_PERSON)
	var visual := _player.visual as UnitVisual
	visual.first_person_view = load(GUARDS[_guard]) as FirstPersonView
	if OS.get_environment("FP_OVERDRAW") == "0":
		visual.tuning = visual.tuning.duplicate()
		visual.tuning.own_shield_overdraw = false
		visual.set_first_person(true)
	_player.blocked.connect(func(_info: HitInfo) -> void: _parried += 1)
	_player.hit_received.connect(func(info: HitInfo) -> void: _hit += 0 if info.blocked else 1)


func _physics_process(delta: float) -> void:
	super(delta)
	caption("%s, guard: %s%s   parried %d   hit %d   distance %.2f m" % ["ecu" if OS.get_environment("FP_SHIELD") == "heater" else "rondache", _guard, "" if OS.get_environment("FP_OVERDRAW") != "0" else " (shield depth-tested)", _parried, _hit, _player.global_position.distance_to(_enemy.global_position)])
	if tick() % 120 == 0:
		print("tick %d: guard %s, parried %d, hit %d, distance %.2f" % [tick(), _guard, _parried, _hit, _player.global_position.distance_to(_enemy.global_position)])
