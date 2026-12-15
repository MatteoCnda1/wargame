extends SceneTree
## Plays the AI-against-AI duel headless for a fixed number of ticks and writes one line per tick
## (positions, look, health, stamina, combat state of both fighters, with full float precision) plus a
## running SHA-256. Run it on two machines (Linux and Windows) and compare the files: the first line
## that differs is the first tick where the simulation diverged (ROADMAP phase 3, task 6).
##   godot --headless --fixed-fps 60 --audio-driver Dummy --path . --script res://tools/determinism_trace.gd -- <out.txt> [ticks] [seed] [scene]
## Every unit alive in the scene is written, by unit_id, with its ranged state (state, tension, arrows left), and so is every
## projectile in the air (number, position and velocity) and the number stuck: a scene with archers
## (res://tests/duel/duel_ranged.tscn) traces the arrows as well, and, for the units that hold a bow or a crossbow, the stance (`stance_turn`) and the
## position and yaw of the solid of their shield.

const SCENE: String = "res://tests/duel/duel_ai_vs_ai.tscn"

var _scene: Node
var _tick: int = 0
var _ticks: int = 3600
var _running: String = ""
var _file: FileAccess


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <out.txt> [ticks] [seed]")
		quit(2)
		return
	_file = FileAccess.open(args[0], FileAccess.WRITE)
	if _file == null:
		push_error("cannot write %s" % args[0])
		quit(2)
		return
	if args.size() > 1:
		_ticks = int(args[1])
	_scene = (load(args[3] if args.size() > 3 else SCENE) as PackedScene).instantiate()
	_scene.set("orbit_speed", 0.0)
	if args.size() > 2:
		_scene.set("base_seed", int(args[2]))
	root.add_child(_scene)
	physics_frame.connect(_on_physics_frame)


func _on_physics_frame() -> void:
	_tick += 1
	var parts := PackedStringArray()
	var units: Array[Unit] = []
	for unit: Unit in UnitContacts.units():
		if is_instance_valid(unit):
			units.append(unit)
	units.sort_custom(func(a: Unit, b: Unit) -> bool: return a.unit_id < b.unit_id)
	for unit: Unit in units:
		var p := unit.global_position
		parts.append("%d:%s,%s,%s|%s|%s|%s|%d,%d|%d,%s,%d" % [unit.unit_id, _f(p.x), _f(p.y), _f(p.z), _f(unit.look_yaw),
			_f(unit.health.value), _f(unit.stamina.value), unit.combat.state, unit.combat.state_ticks,
			unit.ranged.state, _f(unit.ranged.tension), unit.ranged.ammo_left()])
		if unit.equipment.slot != Unit.WeaponSlot.SWORD or unit.ranged.stance_turn > 0.0:
			# Units with a bow or a crossbow in the hands (or still turned): the stance (the angle of the trunk) and the solid of the
			# shield, which follows it. A unit that keeps the sword all along keeps the line of before (the digest of the sword duel
			# does not move).
			var solid := unit.solid
			parts[parts.size() - 1] += "|T%s,%s,%s,%s,%s" % [_f(unit.ranged.stance_turn), _f(solid.position.x), _f(solid.position.y), _f(solid.position.z), _f(solid.yaw_degrees)]
	var shots := PackedStringArray()
	for shot: ProjectileSystem.Shot in ProjectileSystem.flying:
		shots.append("%d:%s,%s,%s|%s,%s,%s" % [shot.uid, _f(shot.position.x), _f(shot.position.y), _f(shot.position.z),
			_f(shot.velocity.x), _f(shot.velocity.y), _f(shot.velocity.z)])
	parts.append("P%d,S%d[%s]" % [ProjectileSystem.flying.size(), ProjectileSystem.stuck.size(), ";".join(shots)])
	var line := "%d %s" % [_tick, ";".join(parts)]
	_running = (_running + line).sha256_text()
	_file.store_line(line)
	if _tick % 600 == 0 or _tick == _ticks:
		print("tick %d %s" % [_tick, _running.substr(0, 16)])
	if _tick >= _ticks:
		_file.store_line("final %s" % _running)
		_file.close()
		quit(0)


## Readable value plus its exact 64-bit pattern, so the files differ at the first bit that differs.
func _f(value: float) -> String:
	return "%.6f~%s" % [value, PackedFloat64Array([value]).to_byte_array().hex_encode()]
