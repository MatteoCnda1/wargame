extends DemoStage
## A scripted fighter (stand-in for the player) against the duel AI, both mannequins: about 20 s from
## the third person camera, then about 15 s from the first person one. Health is high, so the fight
## goes on; a fighter who still dies is put back on its feet after a pause.
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/player_vs_ai.tscn <dir> 1050 30

const SWITCH_TICK: int = 1200
const RESPAWN_TICKS: int = 150

var _player: Unit
var _enemy: Unit
var _rig: UnitCameraRig
var _dead_ticks: int = 0


func _ready() -> void:
	super()
	var duelist := ScriptedDuelist.new()
	_player = spawn(Vector3(0.0, 0.0, 4.0), 0.0, 1, 0, duelist, 600.0)
	var ai := DuelAIController.new()
	ai.difficulty = load("res://game/data/ai/duel_ai_normal.tres") as DuelAIDifficulty
	ai.rng_seed = 701
	_enemy = spawn(Vector3(0.0, 0.0, -2.0), PI, 2, 1, ai, 600.0)
	duelist.target = _enemy
	_rig = UnitCameraRig.new()
	_rig.target = _player
	add_child(_rig)
	_rig.camera.current = true


func _physics_process(delta: float) -> void:
	super(delta)
	if tick() == SWITCH_TICK:
		_rig.set_mode(UnitCameraRig.Mode.FIRST_PERSON)
	caption("%s   you %d   opponent %d" % ["THIRD PERSON" if _rig.mode == UnitCameraRig.Mode.THIRD_PERSON else "FIRST PERSON", int(_player.health_value), int(_enemy.health_value)])
	if tick() % 300 == 0:
		print("tick %d: you %d, opponent %d, states %s / %s" % [tick(), int(_player.health_value), int(_enemy.health_value), Unit.CombatState.keys()[_player.combat_state], Unit.CombatState.keys()[_enemy.combat_state]])
	if _player.is_dead or _enemy.is_dead:
		_dead_ticks += 1
		if _dead_ticks >= RESPAWN_TICKS:
			_dead_ticks = 0
			_player.respawn(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 4.0)))
			_enemy.respawn(Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, -2.0)))
