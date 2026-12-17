extends DemoStage
## Weapons in hand (phase 2b): the modelled sword and shields on the mannequins, seen from outside.
##   WIH_CASE=duel  an AI duel, rondache against ecu (the pointed shield), filmed from the side and from the corner;
##   WIH_CASE=crowd 150 soldiers (both shields), the three levels of detail by distance, the camera flying over them;
##   WIH_CASE=hands two soldiers standing, one with each shield, the camera close on the fists (guard and rest).
##   WIH_CASE=arm   one soldier (WIH_SHIELD=heater|round) through every pose (rest, walk, run, crouch, guard, blows, dodge, jump), the camera on the shield arm;
##   WIH_CASE=walk  one soldier (WIH_SHIELD=heater|round) walking, running, sidestepping, turning and stopping, filmed from behind, from the front and from the side;
##   WIH_CASE=hard  one soldier (WIH_SHIELD=heater|round) in front of a dummy: a chain of blows, a heavy blow, the four dodges, a jump and its landing, crouching and standing up;
##   WIH_CASE=heavy one heavy blow on a dummy seen from the side (WIH_SCALE=drift: the soldier's node scale has drifted by a millionth, as after a long fight), repeated every 120 ticks;
##   WIH_CASE=backblow six soldiers who hold their guard up (ecu, rondache, sword alone; the attacker on the shield side and on the sword side), hit in the back;
##   WIH_CASE=back the two kinds of shield slung on the back (a bow in the hands).
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/weapons_in_hand_demo.tscn <frames> <dir> <name> 30 4

const ROUND_STATS := "res://game/data/units/infantry_stats.tres"
const HEATER_STATS := "res://game/data/units/infantry_scutcheon_stats.tres"

var _case: String = "duel"
var _round: Unit
var _heater: Unit
var _crowd: Array[Unit] = []
var _victims: Array[Unit] = []
var _results: Array[String] = []
var _hurt: int = 0
var _parried: int = 0


## Raises the shield, holds, lowers it: shows the hand on the handle from rest to guard.
class Poser extends UnitController:
	func produce(unit: Unit, tick: int) -> UnitCommand:
		var cmd := UnitCommand.new()
		cmd.tick = tick
		cmd.look_yaw = unit.look_yaw
		cmd.block = (tick / 90) % 2 == 1
		return cmd


func _ready() -> void:
	super()
	_case = OS.get_environment("WIH_CASE") if OS.get_environment("WIH_CASE") != "" else "duel"
	match _case:
		"duel":
			_round = _spawn_duelist(Vector3(-1.1, 0.0, 0.0), -PI * 0.5, 1, 0, ROUND_STATS, 7)
			_heater = _spawn_duelist(Vector3(1.1, 0.0, 0.0), PI * 0.5, 2, 1, HEATER_STATS, 8)
			(_round.controller as DuelAIController).set_target(_heater)
			(_heater.controller as DuelAIController).set_target(_round)
		"hands":
			_round = spawn(Vector3(-0.8, 0.0, 0.0), 0.0, 1, 0, Poser.new(), 1.0e6, load(ROUND_STATS) as UnitStats)
			_heater = spawn(Vector3(0.8, 0.0, 0.0), 0.0, 2, 1, Poser.new(), 1.0e6, load(HEATER_STATS) as UnitStats)
		"arm":
			var script := ScriptedController.new().look(0, 0.0).stop(0)
			script.move(60, Vector2(0, 1)).run(120, true).sprint(180, true).sprint(240, false).run(240, false).stop(260)
			script.crouch(300, true).move(340, Vector2(0, 1)).stop(400).crouch(420, false)
			script.block(450, true).move(480, Vector2(0, 1)).stop(520).block(540, false)
			script.attack(560).attack(620, 30).attack(700, 60).attack(800).dodge(900).jump(960)
			script.move(1000, Vector2(1, 0)).move(1040, Vector2(-1, 0)).move(1080, Vector2(0, -1)).stop(1120)
			var path: String = HEATER_STATS if OS.get_environment("WIH_SHIELD") != "round" else ROUND_STATS
			_round = spawn(Vector3.ZERO, 0.0, 1, 0, script, 1.0e6, load(path) as UnitStats)
		"walk":
			# Behind (walk, run), in front (walk, run), on the shield side (walk, run), then behind again: sidestep, about-turn, stop.
			var script := ScriptedController.new().look(0, 0.0).stop(0)
			script.move(60, Vector2(0, 1)).run(150, true).stop(240).run(240, false)
			script.move(270, Vector2(0, 1)).run(360, true).stop(450).run(450, false)
			script.move(480, Vector2(0, 1)).run(570, true).stop(660).run(660, false)
			script.move(690, Vector2(1, 0)).move(720, Vector2(-1, 0)).stop(750)
			script.move(760, Vector2(0, 1)).look(780, 1.5).look(820, -1.5).look(860, 0.0).stop(870)
			var path: String = HEATER_STATS if OS.get_environment("WIH_SHIELD") != "round" else ROUND_STATS
			_round = spawn(Vector3.ZERO, 0.0, 1, 0, script, 1.0e6, load(path) as UnitStats)
		"hard":
			var script := ScriptedController.new().look(0, 0.0).stop(0)
			script.attack(30).attack(66).attack(102).attack(170, 40)
			script.dodge(300, Vector2(0, 1)).dodge(380, Vector2(0, -1)).dodge(460, Vector2(-1, 0)).dodge(540, Vector2(1, 0))
			script.jump(640).crouch(760, true).crouch(840, false)
			var path: String = HEATER_STATS if OS.get_environment("WIH_SHIELD") != "round" else ROUND_STATS
			_round = spawn(Vector3.ZERO, 0.0, 1, 0, script, 1.0e6, load(path) as UnitStats)
			_heater = spawn(Vector3(0.0, 0.0, -0.9), PI, 2, 1, DummyController.new(), 1.0e6, load(ROUND_STATS) as UnitStats)
		"heavy":
			var script := ScriptedController.new().look(0, 0.0).attack(20, 40).attack(140, 40).attack(260, 40)
			_round = spawn(Vector3.ZERO, 0.0, 1, 0, script, 1.0e6, load(ROUND_STATS) as UnitStats)
			_heater = spawn(Vector3(0.0, 0.0, -0.9), PI, 2, 1, DummyController.new(), 1.0e6, load(ROUND_STATS) as UnitStats)
			if OS.get_environment("WIH_SCALE") == "drift":
				_round.scale = Vector3(0.999994, 1.0, 0.999994)
		"backblow":
			_build_back_blows()
		"crowd":
			_build_crowd()


func _spawn_duelist(at: Vector3, yaw: float, id: int, army: int, stats_path: String, seed_value: int) -> Unit:
	var ai := DuelAIController.new()
	ai.difficulty = load("res://game/data/ai/duel_ai_hard.tres") as DuelAIDifficulty
	ai.rng_seed = seed_value
	return spawn(at, yaw, id, army, ai, 1.0e6, load(stats_path) as UnitStats)


## Six pairs: the victim faces -z with his guard up, the attacker is behind him, 40 degrees off his back, on his left (shield side) or his right
## (sword side), and strikes again and again, light and heavy.
func _build_back_blows() -> void:
	var kinds: Array = [[HEATER_STATS, true, "ecu"], [ROUND_STATS, true, "rondache"], [ROUND_STATS, false, "sword alone"]]
	var index: int = 0
	for kind: Array in kinds:
		for left: bool in [true, false]:
			var at := Vector3(float(index % 3) * 2.6 - 2.6, 0.0, -float(index / 3) * 4.0)
			var behind := at + Vector3((-1.0 if left else 1.0) * sin(deg_to_rad(40.0)), 0.0, cos(deg_to_rad(40.0))) * 0.9
			var victim := spawn(at, 0.0, 10 + index * 2, 1, ScriptedController.new().look(0, 0.0).block(0, true), 1.0e6, load(kind[0]) as UnitStats)
			if not kind[1]:
				victim.equipment.shield = null
			var script := ScriptedController.new().look(0, 0.0)
			for k: int in 6:
				script.attack(30 + k * 110, 1 if k % 2 == 0 else 40)
			var attacker := spawn(behind, yaw_towards(behind, at), 11 + index * 2, 0, script, 1.0e6, load(ROUND_STATS) as UnitStats)
			attacker.set_meta(&"label", "%s, %s" % [kind[2], "shield side" if left else "sword side"])
			victim.set_meta(&"label", attacker.get_meta(&"label"))
			var slot: int = index
			victim.hit_received.connect(func(info: HitInfo) -> void:
				_results.append("%s: %s %.0f" % [victim.get_meta(&"label"), "PARRIED" if info.blocked else "hit", info.damage])
				if info.blocked:
					_parried += 1
				else:
					_hurt += 1
				if _results.size() > 1:
					_results.remove_at(0))
			_victims.append(victim)
			index += 1


func _build_crowd() -> void:
	var difficulty := load("res://game/data/ai/duel_ai_normal.tres") as DuelAIDifficulty
	for i: int in 75:
		var column: int = i % 15
		var row: int = i / 15
		var origin := Vector3(float(column) * 3.2 - 22.0, 0.0, -float(row) * 9.0 + 6.0)
		for side: int in 2:
			var ai := DuelAIController.new()
			ai.difficulty = difficulty
			ai.rng_seed = 100 + i * 2 + side
			var path: String = ROUND_STATS if (i + side) % 2 == 0 else HEATER_STATS
			var unit := spawn(origin + Vector3(0.0, 0.0, 2.0 if side == 0 else -2.0), 0.0 if side == 0 else PI, 1000 + i * 2 + side, side, ai, 1.0e6, load(path) as UnitStats)
			_crowd.append(unit)
	for i: int in 75:
		(_crowd[i * 2].controller as DuelAIController).set_target(_crowd[i * 2 + 1])
		(_crowd[i * 2 + 1].controller as DuelAIController).set_target(_crowd[i * 2])


func _physics_process(delta: float) -> void:
	super(delta)
	match _case:
		"duel":
			var mid: Vector3 = (_round.global_position + _heater.global_position) * 0.5 + Vector3(0.0, 1.0, 0.0)
			var phase: int = (tick() / 240) % 2
			if phase == 0:
				look_camera(mid + Vector3(0.0, 0.5, 4.2), mid)
			else:
				look_camera(mid + Vector3(-2.6, 0.7, 2.8), mid)
			caption("rondache (left)  against  ecu (right)")
		"hands":
			var close: bool = (tick() / 180) % 2 == 0
			if close:
				look_camera(Vector3(0.0, 1.35, -1.9), Vector3(0.0, 1.15, 0.0))
				caption("seen from the front: the rondache (left) and the ecu (right)")
			else:
				look_camera(Vector3(-1.9, 1.3, 1.2), Vector3(-0.3, 1.1, 0.0))
				caption("seen from behind the shield arm: the fist on the handle")
		"arm":
			# Three views of the shield arm, swapped every second and a half; the camera follows the soldier.
			var at: Vector3 = _round.global_position + Vector3(0.0, 1.15, 0.0)
			var views: Array[Vector3] = [Vector3(-1.3, 0.35, -1.7), Vector3(-2.0, 0.25, 0.0), Vector3(-1.2, 0.3, 1.8)]
			look_camera(at + views[(tick() / 90) % 3], at)
			caption("shield arm: front, side, back (tick %d)" % tick())
		"walk":
			# The camera keeps its place in the frame of the soldier (the left is the shield side).
			var t: int = tick()
			var name: String = "behind"
			var offset := Vector3(-0.7, 0.45, 2.3)
			if t >= 690 and t < 870:
				name = "behind"
			elif t >= 480 and t < 690:
				name = "side, shield side"
				offset = Vector3(-2.3, 0.35, 0.0)
			elif t >= 270 and t < 480:
				name = "front"
				offset = Vector3(-0.9, 0.35, -2.5)
			var body: Transform3D = _round.global_transform
			var at: Vector3 = _round.global_position + Vector3(0.0, 1.1, 0.0)
			var yawed := Basis(Vector3.UP, body.basis.get_euler().y)
			look_camera(at + yawed * offset, at)
			caption("shield arm walking, %s (tick %d)" % [name, t])
		"hard":
			var t_hard: int = tick()
			var focus: Vector3 = _round.global_position + Vector3(0.0, 1.15, 0.0)
			var side := Vector3(1.9, 0.2, 0.5) # the sword side, for the blows
			var part: String = "blows"
			if t_hard >= 270 and t_hard < 600:
				side = Vector3(-1.6, 0.25, -1.5)
				part = "dodges"
			elif t_hard >= 600 and t_hard < 740:
				side = Vector3(-2.0, 0.2, 0.4)
				part = "jump and landing"
			elif t_hard >= 740:
				side = Vector3(-1.5, 0.1, -1.6)
				part = "crouch and standing up"
			look_camera(focus + side, focus)
			caption("%s (tick %d)" % [part, t_hard])
		"heavy":
			var from: Vector3 = _round.global_position + Vector3(2.0, 1.2, -0.3)
			look_camera(from, _round.global_position + Vector3(0.0, 1.35, -0.6))
			caption("heavy blow, side view, %s (tick %d)" % ["scale drifted" if OS.get_environment("WIH_SCALE") == "drift" else "new unit", tick()])
		"backblow":
			look_camera(Vector3(0.0, 3.0, 6.0), Vector3(0.0, 1.0, -2.0))
			caption("blows in the back of soldiers who parry:  %d hit, %d parried   (last: %s)" % [_hurt, _parried, _results[0] if not _results.is_empty() else "-"])
		"crowd":
			var t: float = float(tick()) / 600.0
			# The camera crosses the crowd low, then climbs: the weapons of the near soldiers are LOD 0, the far ones LOD 1 and 2 (visibility ranges).
			var along: float = minf(t * 1.25, 1.0)
			var from := Vector3(-18.0 + 36.0 * along, 1.8 + 3.0 * along + 22.0 * maxf(t - 0.8, 0.0) * 5.0, 20.0 - 48.0 * along)
			look_camera(from, Vector3(from.x * 0.4, 1.0, from.z - 14.0))
			caption("150 soldiers, rondaches and ecus: the weapons change level of detail with the distance")
