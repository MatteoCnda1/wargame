extends SceneTree
## Where does a blow meet the guard made with the sword alone (docs/TECH.md 5.13)? A fighter with no shield raises the guard of the weapon's `.tres`
## (`parry_grip`, `parry_axis`); the other swings each blow of the arming sword (the three light ones, the heavy one) from 1.2 to 1.8 m, off the line by
## -0.3, 0 and +0.3 m. Real units, real baked blades. For each swing: where it was met on the blade of the guard (strong, middle, weak) or whether it
## reached the body first.
##
##   godot --headless --path . --script res://tools/measure_parry_ward.gd                      (the pose of the `.tres`: a table)
##   godot --headless --path . --script res://tools/measure_parry_ward.gd -- search            (a coordinate search of a better pose)
##   godot --headless --path . --script res://tools/measure_parry_ward.gd -- pose gx gy gz ax ay az   (the table of one pose)
##
## Letters of the table: S the guard met the blow at its strong, M at its middle, W at its weak, B the blow reached the body (the guard did not
## meet it first), . nothing (a miss).

const DISTANCES: Array[float] = [1.2, 1.4, 1.6, 1.8]
const SHIFTS: Array[float] = [-0.3, 0.0, 0.3]
const BLOWS: Array[String] = ["light 1", "light 2", "light 3", "heavy"]
const LETTERS: String = "SMWB."

var _fixture: Phase2Fixture
var _lane: int = 0
var _weapon: WeaponData


## A defender that keeps the guard up, turned towards the attacker.
class Guarder:
	extends UnitController

	func produce(_unit: Unit, tick: int) -> UnitCommand:
		var cmd := UnitCommand.new()
		cmd.tick = tick
		cmd.look_yaw = PI
		cmd.block = true
		return cmd


func _initialize() -> void:
	await process_frame
	_fixture = Phase2Fixture.new()
	await _fixture.setup(self)
	var args := OS.get_cmdline_user_args()
	var scene := (load("res://game/data/combat/arming_sword.tres") as WeaponData)
	_weapon = scene
	if args.has("pose"):
		var v := PackedFloat64Array()
		for i: int in 6:
			v.append(float(args[args.find("pose") + 1 + i]))
		_weapon.parry_grip = Vector3(v[0], v[1], v[2])
		_weapon.parry_axis = Vector3(v[3], v[4], v[5]).normalized()
	if args.has("reach"):
		for x: float in [0.15, 0.25, 0.35]:
			for y: float in [1.05, 1.2, 1.35, 1.5]:
				for z: float in [-0.2, -0.3, -0.4, -0.5]:
					_weapon.parry_grip = Vector3(x, y, z)
					var error := _ward_error()
					print("REACH %.2f %.2f %.2f: %.0f cm / %.0f cm" % [x, y, z, error[0] * 100.0, error[1] * 100.0])
	elif args.has("search"):
		_search()
	else:
		print("pose grip %s axis %s" % [_weapon.parry_grip, _weapon.parry_axis.normalized()])
		_table(true)
	quit()


## One swing: the letter of what happened (see the header).
func _swing(blow: int, distance: float, shift: float) -> String:
	_lane += 1
	var tough := UnitStats.new()
	tough.max_health = 1.0e9
	var origin := Vector3(-2000.0 + float(_lane % 40) * 20.0, 0.0, 0.0)
	var script := ScriptedController.new()
	script.attack(2, 40 if blow == 3 else 1)
	var attacker := UnitSpawner.spawn(_fixture.root, origin, 0.0, 10, 0, script, 0, false, tough, UnitSpawner.UNIT_SCENE)
	var target := UnitSpawner.spawn(_fixture.root, origin + Vector3(shift, 0.0, -distance), PI, 11, 1, Guarder.new(), 0, false, tough, UnitSpawner.UNIT_SCENE)
	attacker.equipment.shield = null
	target.equipment.shield = null
	if blow in [1, 2]:
		attacker.combat._next_combo = blow
	var outcome := "."
	var units: Array[Unit] = [attacker, target]
	for tick: int in 90:
		_fixture.step(units, 1)
		for contact: BladeContact in MeleeSweep.blade_contacts:
			if contact.attacker == attacker and outcome == ".":
				outcome = "SMW"[contact.part_target]
		if outcome == "." and target.health.max_value - target.health_value > 0.0:
			outcome = "B"
		if outcome != "." and tick > 30:
			break
	attacker.free()
	target.free()
	CombatResolver.reset()
	return outcome


## How far the drawn sword is from the blade of the simulation in the guard: [guard error, tip error] (m), the larger over a few ticks once raised. The arm
## has a length: a ward the hand cannot reach is drawn short of it.
func _ward_error() -> Array:
	_lane += 1
	var tough := UnitStats.new()
	tough.max_health = 1.0e9
	var origin := Vector3(-2000.0 + float(_lane % 40) * 20.0, 0.0, 0.0)
	var unit := UnitSpawner.spawn(_fixture.root, origin, 0.0, 12, 0, Guarder.new(), 0, false, tough, UnitSpawner.UNIT_SCENE)
	unit.equipment.shield = null
	var trace: Array[Node3D] = (unit.visual as UnitVisual).weapon_trace_points()
	var units: Array[Unit] = [unit]
	var worst := [0.0, 0.0]
	for tick: int in 40:
		_fixture.step(units, 1)
		if tick >= 25:
			var local := unit.global_transform.affine_inverse()
			var axis := _weapon.parry_axis.normalized()
			var want_guard := _weapon.parry_grip + axis * _weapon.grip_length
			var want_tip := _weapon.parry_grip + axis * (_weapon.grip_length + _weapon.blade_length)
			worst[0] = maxf(worst[0], (local * trace[0].global_position).distance_to(want_guard))
			worst[1] = maxf(worst[1], (local * trace[1].global_position).distance_to(want_tip))
	unit.free()
	CombatResolver.reset()
	return worst


## The score of the pose in the weapon: a meeting at the strong or the middle counts 1, at the weak 0.3, the body or a miss 0 (over distances, shifts, blows);
## the share of the swings that reach the body is counted against it. Returns [score, body count, rows].
func _table(show: bool) -> Array:
	var score := 0.0
	var bodies := 0
	var rows: Array[String] = []
	for blow: int in BLOWS.size():
		var line := "%-8s" % BLOWS[blow]
		for shift: float in SHIFTS:
			line += " |"
			for distance: float in DISTANCES:
				var letter := _swing(blow, distance, shift)
				line += letter
				match letter:
					"S", "M":
						score += 1.0
					"W":
						score += 0.3
					"B":
						bodies += 1
		rows.append(line)
	if show:
		print("          shift -0.3 | 0 | +0.3, distances %s" % [DISTANCES])
		for line: String in rows:
			print(line)
		print("score %.1f of %d, %d reached the body" % [score, BLOWS.size() * SHIFTS.size() * DISTANCES.size(), bodies])
		var error := _ward_error()
		print("the drawn sword is %.0f cm (guard) and %.0f cm (tip) from the blade of the simulation" % [error[0] * 100.0, error[1] * 100.0])
	return [score, bodies, rows]


## One pass of a coordinate search from the pose of the weapon (or of `pose ...`) at the step `step ...`: tries a move of each coordinate of the hand and
## of the direction of the blade, keeps the best. A process creates and frees about 100 units per table, and the engine aborts after about 5 500 units
## created and freed in one process (TECH 5.13, lot `unit-churn-crash`): so one pass (13 tables) per process; `tools/search_parry_ward.sh` loops.
## Prints `BEST gx gy gz ax ay az score body` and whether it moved.
func _search() -> void:
	var args := OS.get_cmdline_user_args()
	var step := 0.15
	if args.has("step"):
		step = float(args[args.find("step") + 1])
	var best_grip := _weapon.parry_grip
	var best_axis := _weapon.parry_axis.normalized()
	var best: Array = _table(false)
	var start_value: float = float(best[0]) - 0.3 * float(best[1])
	var moves: Array[Array] = []
	for axis_index: int in 3:
		for sign_value: float in [-1.0, 1.0]:
			var grip := best_grip
			grip[axis_index] += sign_value * step
			if not (grip.x < 0.1 or grip.x > 0.5 or grip.y < 1.0 or grip.y > 1.5 or grip.z < -0.3 or grip.z > -0.1): # the hand a fighter reaches there (beyond 0.3 m ahead of the body the arm is out: the drawn sword falls short)
				moves.append([grip, best_axis])
			var dir := best_axis
			dir[axis_index] += sign_value * step * 2.0
			moves.append([best_grip, dir.normalized()])
	for move: Array in moves:
		_weapon.parry_grip = move[0]
		_weapon.parry_axis = move[1]
		var result := _table(false)
		if float(result[0]) - 0.3 * float(result[1]) > float(best[0]) - 0.3 * float(best[1]) + 0.01:
			var error := _ward_error() # a ward the hand cannot reach is drawn short of the blade of the simulation: out
			if maxf(error[0], error[1]) > 0.04:
				continue
			best = result
			best_grip = move[0]
			best_axis = move[1]
	var moved := float(best[0]) - 0.3 * float(best[1]) > start_value + 0.01
	print("BEST %f %f %f %f %f %f %.1f %d %s" % [best_grip.x, best_grip.y, best_grip.z, best_axis.x, best_axis.y, best_axis.z, best[0], best[1], "moved" if moved else "same"])
