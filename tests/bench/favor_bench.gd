extends SceneTree
## Micro-bench of the Favor (docs/TECH.md 5.7): what one event, one tick call, one sample and one kill cost, with 150 units
## in the world. The Favor works on events, so the cost per game tick is (events per tick) x (cost per event) plus the
## tick call of every unit; the figures printed are per call, in microseconds, and the same projected on a tick of the
## fighting bench (about 0.65 hit per tick for 150 units, tests/bench/duel_ai_bench.gd).
##   godot --headless --path . --script res://tests/bench/favor_bench.gd -- greybox
const UNIT_COUNT: int = 150
const EVENTS: int = 20000
const ROUNDS: int = 3600

var _root: Node3D


func _initialize() -> void:
	await process_frame
	var scene := BenchUnitKind.scene_from_args(OS.get_cmdline_user_args())
	if scene == null:
		quit(2)
		return
	CombatResolver.new_game()
	_root = Node3D.new()
	root.add_child(_root)
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	var units: Array[Unit] = []
	for i: int in UNIT_COUNT:
		var position := Vector3(float(i % 15) * 1.5, 0.0, float(i / 15) * 1.5)
		units.append(UnitSpawner.spawn(_root, position, 0.0, 1000 + i, i % 2, null, 0, false, stats, scene))
	await physics_frame
	# 1. The tick call, over many rounds, so the samples happen as they do in a game (no fight: the idle sample).
	var started := Time.get_ticks_usec()
	for round_index: int in ROUNDS:
		CombatResolver.tick += 1
		for unit: Unit in units:
			unit.favor.tick()
	var tick_usec := float(Time.get_ticks_usec() - started)
	print("Favor bench (%d %s units, %d events)" % [UNIT_COUNT, BenchUnitKind.name_of(scene), EVENTS])
	print("  tick() call, idle fighters   : %.3f us per call  (%.3f ms per game tick for %d units)" % [
		tick_usec / float(ROUNDS * UNIT_COUNT), tick_usec / float(ROUNDS) / 1000.0, UNIT_COUNT])
	# 2. A blow that lands: both sides' handlers (attacker hit_landed, victim hit_received), 75 pairs.
	var infos: Array[HitInfo] = []
	for i: int in 75:
		var info := HitInfo.new()
		info.attacker = units[i * 2]
		info.target = units[i * 2 + 1]
		info.damage = 10.0
		info.damage_applied = 10.0
		info.zone = Unit.Zone.TORSO
		infos.append(info)
	started = Time.get_ticks_usec()
	for n: int in EVENTS:
		var info := infos[n % 75]
		info.tick = CombatResolver.tick + n / 75
		info.attacker.hit_landed.emit(info)
		info.target.hit_received.emit(info)
	var event_usec := float(Time.get_ticks_usec() - started)
	# The same emissions with the Favor handlers disconnected: what the loop and the signals cost on their own.
	for unit: Unit in units:
		unit.hit_landed.disconnect(unit.favor._on_hit_landed)
		unit.hit_received.disconnect(unit.favor._on_hit_received)
	started = Time.get_ticks_usec()
	for n: int in EVENTS:
		var info := infos[n % 75]
		info.attacker.hit_landed.emit(info)
		info.target.hit_received.emit(info)
	var empty_usec := float(Time.get_ticks_usec() - started)
	print("  a landed blow (2 handlers)   : %.3f us per blow, %.3f us of them the emission alone" % [event_usec / float(EVENTS), empty_usec / float(EVENTS)])
	print("  at 0.65 blows per tick       : %.4f ms per game tick" % [(event_usec - empty_usec) / float(EVENTS) * 0.65 / 1000.0])
	# 3. A kill: the reward and the look around (a scan of the 150 units).
	for unit: Unit in units:
		unit.hit_landed.connect(unit.favor._on_hit_landed)
		unit.hit_received.connect(unit.favor._on_hit_received)
	var victims: Array[Unit] = []
	for i: int in 2000:
		victims.append(units[(i * 2 + 1) % UNIT_COUNT])
	started = Time.get_ticks_usec()
	for n: int in 2000:
		var info := HitInfo.new()
		info.attacker = units[(n * 2) % UNIT_COUNT]
		info.target = victims[n]
		info.lethal = true
		info.damage_applied = 10.0
		info.tick = CombatResolver.tick + 100000 + n * 4000 # far apart: nothing is on cooldown
		info.attacker.favor._kill(info)
	var kill_usec := float(Time.get_ticks_usec() - started)
	print("  a kill (gear, scan of %d)   : %.3f us per kill" % [UNIT_COUNT, kill_usec / 2000.0])
	print("done")
	quit(0)
