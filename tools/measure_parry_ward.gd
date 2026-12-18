extends SceneTree
## Where does a blow meet the guard made with the sword alone (docs/TECH.md 5.13)? A fighter with no shield raises the guard of the weapon's `.tres`
## (`parry_grip`, `parry_axis`); the other swings each blow of the arming sword (the three light ones, the heavy one) from 1.2 to 1.8 m, off the line by
## -0.3, 0 and +0.3 m. Real units, real baked blades. For each swing: where it was met on the blade of the guard (strong, middle, weak) or whether it
## reached the body first.
##
##   godot --headless --path . --script res://tools/measure_parry_ward.gd                      (the pose of the `.tres`: a table)
##   godot --headless --path . --script res://tools/measure_parry_ward.gd -- search            (a coordinate search of a better pose)
##   godot --headless --path . --script res://tools/measure_parry_ward.gd -- pose gx gy gz ax ay az   (the table of one pose)
##   godot --headless --path . --script res://tools/measure_parry_ward.gd -- random SEED COUNT   (COUNT poses drawn at random: a hand and a direction of the blade)
##   godot --headless --path . --script res://tools/measure_parry_ward.gd -- grid FIRST COUNT   (the candidates FIRST..FIRST+COUNT of a grid of hands and blade directions)
##
## Cells of the table: the letter of the place of the guard that met the blow (S strong, M middle, W weak) and what became of it: `h` the guard held (the
## blades bound, no wound), `x` the guard was carried away or the blow was not stopped (the body was wounded); `B ` the blow reached the body without
## meeting the guard; `. ` nothing (a miss). `lever` is the leverage of the guard at the meeting (1 at the strong, 0.35 at the weak).

const DISTANCES: Array[float] = [1.2, 1.4, 1.6, 1.8]
const SHIFTS: Array[float] = [-0.3, 0.0, 0.3]
const BLOWS: Array[String] = ["light 1", "light 2", "light 3", "heavy"]

var _fixture: Phase2Fixture
var _lane: int = 0
var _weapon: WeaponData
## What a table swings: the blows, the distances, the shifts (the whole table by default; `focus` is the range of the fights, the light 1 being the one that passes under).
var _blows: Array[int] = [0, 1, 2, 3]
var _distances: Array[float] = DISTANCES
var _shifts: Array[float] = SHIFTS
var _weighted: bool = false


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
	if args.has("focus"):
		_blows = [1, 2, 3]
		_distances = [1.0, 1.2, 1.4]
		_shifts = [-0.15, 0.0, 0.15]
	elif args.has("grid") or args.has("search") or args.has("random") or args.has("weighted"):
		# What the search maximises: the three blows that can be met, the distances of the fights, a blow aimed at the target (shift 0) counting three times
		# as much as one that is a hand's breadth (0.3 m) off.
		_blows = [1, 2, 3]
		_distances = [1.0, 1.2, 1.4, 1.6]
		_shifts = [-0.3, -0.15, 0.0, 0.15, 0.3]
		_weighted = true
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
	elif args.has("random"):
		_random(int(args[args.find("random") + 1]), int(args[args.find("random") + 2]))
	elif args.has("grid"):
		_grid(int(args[args.find("grid") + 1]), int(args[args.find("grid") + 2]))
	else:
		print("pose grip %s axis %s" % [_weapon.parry_grip, _weapon.parry_axis.normalized()])
		_table(true)
		if args.has("detail"):
			for blow: int in BLOWS.size():
				for distance: float in [1.0, 1.2, 1.4, 1.5]:
					var d := _swing_detail(blow, distance, 0.0)
					print("%-8s at %.1f m: %s guard lever %.2f, blow lever %.2f, damage %.1f" % [BLOWS[blow], distance, d[0], d[1], d[2], d[3]])
	quit()


## One swing: the cell of what happened (see the header), and its detail: [cell, lever of the guard, lever of the blow, damage to the target].
func _swing_detail(blow: int, distance: float, shift: float) -> Array:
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
	var place := ""
	var lever_guard := 0.0
	var lever_blow := 0.0
	var damage := 0.0
	var met_at := -1
	var units: Array[Unit] = [attacker, target]
	for tick: int in 120:
		_fixture.step(units, 1)
		for contact: BladeContact in MeleeSweep.blade_contacts:
			if contact.attacker == attacker and place == "":
				place = "SMW"[contact.part_target]
				lever_guard = contact.lever_target
				lever_blow = contact.lever_attacker
				met_at = tick
		damage = target.health.max_value - target.health_value
		# The blow that goes on after a guard carried away lands within a dozen ticks of the meeting: the swing is followed 30 ticks after it.
		if place != "" and tick > met_at + 30:
			break
		if place == "" and damage > 0.0 and tick > 60:
			break
	var cell := ". "
	if place != "":
		cell = place + ("x" if damage > 0.0 else "h")
	elif damage > 0.0:
		cell = "B "
	attacker.free()
	target.free()
	CombatResolver.reset()
	return [cell, lever_guard, lever_blow, damage]


func _swing(blow: int, distance: float, shift: float) -> String:
	return _swing_detail(blow, distance, shift)[0]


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


## The score of the pose in the weapon, by what became of the blow: held at the strong 1, held at the middle 0.8, held at the weak 0.5; carried away
## (the body is wounded after the meeting) 0, however it was met; the body reached without a meeting, or a miss, 0 (over distances, shifts, blows); every
## swing that wounds the body counts 0.3 against it. Returns [score, wounded count, rows].
func _table(show: bool) -> Array:
	var score := 0.0
	var bodies := 0
	var rows: Array[String] = []
	for blow: int in _blows:
		var line := "%-8s" % BLOWS[blow]
		for shift: float in _shifts:
			line += " |"
			for distance: float in _distances:
				var letter := _swing(blow, distance, shift)
				line += letter
				var weight := 1.0
				if _weighted:
					weight = 0.5 if absf(shift) > 0.2 else (3.0 if absf(shift) < 0.05 else 1.0)
				match letter:
					"Sh":
						score += weight
					"Mh":
						score += 0.8 * weight
					"Wh":
						score += 0.5 * weight
				if letter.ends_with("x") or letter == "B ":
					bodies += 1
		rows.append(line)
	if show:
		print("          shifts %s, distances %s" % [_shifts, _distances])
		for line: String in rows:
			print(line)
		print("score %.1f of %d, %d wounded the body" % [score, _blows.size() * _shifts.size() * _distances.size(), bodies])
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
			if not (grip.x < -0.1 or grip.x > 0.5 or grip.y < 1.0 or grip.y > 1.9 or grip.z < -0.3 or grip.z > -0.05): # the hand a fighter reaches there (beyond 0.3 m ahead of the body the arm is out: the drawn sword falls short)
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


## The candidate poses of the grid: a hand (x, y, z in the frame of the unit) and a direction of the blade (turn away from the line ahead, in degrees, and pitch).
func _candidates() -> Array[Array]:
	var out: Array[Array] = []
	for hand: Vector3 in [Vector3(0.3, 1.3, -0.3), Vector3(0.3, 1.6, -0.2), Vector3(0.2, 1.7, -0.15), Vector3(0.1, 1.8, -0.1), Vector3(0.3, 1.8, -0.1), Vector3(0.0, 1.7, -0.2)]:
		for turn: float in [-60.0, -30.0, 0.0, 30.0, 60.0, 90.0]:
			for pitch: float in [-60.0, -30.0, 0.0, 25.0, 50.0]:
				var t := deg_to_rad(turn)
				var p := deg_to_rad(pitch)
				out.append([hand, Vector3(sin(t) * cos(p), sin(p), -cos(t) * cos(p))])
	return out


## Scores `count` candidates from `first` (one process holds about 40 tables, see `_search`): `GRID index gx gy gz ax ay az score wounded drawn-error-cm`.
func _grid(first: int, count: int) -> void:
	var all := _candidates()
	for i: int in range(first, mini(first + count, all.size())):
		_weapon.parry_grip = all[i][0]
		_weapon.parry_axis = all[i][1]
		var result := _table(false)
		var error := _ward_error()
		print("GRID %d %.3f %.3f %.3f %.4f %.4f %.4f %.1f %d %.1f" % [i, _weapon.parry_grip.x, _weapon.parry_grip.y, _weapon.parry_grip.z, _weapon.parry_axis.x, _weapon.parry_axis.y, _weapon.parry_axis.z, result[0], result[1], maxf(error[0], error[1]) * 100.0])


## `count` random poses (a hand a fighter can reach, a blade that points anywhere ahead of him), same output as `_grid`.
func _random(seed_value: int, count: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in count:
		_weapon.parry_grip = Vector3(rng.randf_range(0.0, 0.4), rng.randf_range(1.1, 1.9), rng.randf_range(-0.3, -0.05))
		var axis := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.9, 1.0), rng.randf_range(-1.0, 0.1))
		_weapon.parry_axis = axis.normalized()
		var result := _table(false)
		var error := _ward_error()
		print("GRID %d %.3f %.3f %.3f %.4f %.4f %.4f %.1f %d %.1f" % [i, _weapon.parry_grip.x, _weapon.parry_grip.y, _weapon.parry_grip.z, _weapon.parry_axis.x, _weapon.parry_axis.y, _weapon.parry_axis.z, result[0], result[1], maxf(error[0], error[1]) * 100.0])
