extends SceneTree
## Plays a melee of duel AIs headless and writes what the Favor did: one line per gain or loss (tick, unit, army, reason,
## delta, total), the tiers, the deaths, then a summary (per reason, per fighter, time to each tier). To tune the
## scale of game/data/combat/favor_rules.tres (docs/TECH.md 5.7) and to log a game.
##   godot --headless --fixed-fps 60 --audio-driver Dummy --path . --script res://tools/favor_battle_sim.gd -- <out.log> [per_side=25] [ticks=36000] [seed=1] [difficulty=normal] [rules.tres]
## The fight stops at `ticks` or when one army has no survivor left (the winners then stand about: the away rule shows).
## Units are greybox (the simulation is what is measured); armour is drawn per fighter from the seed.

const ARMORS: Array[String] = [
	"", "res://game/data/combat/gambeson.tres", "res://game/data/combat/mail.tres",
	"res://game/data/combat/plate_partial.tres", "res://game/data/combat/plate_full.tres",
]
const ARMOR_WEIGHTS: Array[float] = [0.15, 0.35, 0.30, 0.15, 0.05]
const ROW_WIDTH: int = 10
const SPACING: Vector2 = Vector2(1.8, 2.0)
const LINE_DISTANCE: float = 40.0
## After the last enemy fell, how long the winners are watched (ticks): enough to show the away rule.
const AFTERMATH_TICKS: int = 4000

var _file: FileAccess
var _units: Array[Unit] = []
var _ticks: int = 36000
var _tick: int = 0
var _ended_at: int = -1
var _per_reason: Dictionary = {}
var _tier_first: Dictionary = {}
var _deaths: Array = []
var _root: Node3D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <out.log> [per_side] [ticks] [seed] [difficulty] [rules.tres]")
		quit(2)
		return
	_file = FileAccess.open(args[0], FileAccess.WRITE)
	if _file == null:
		push_error("cannot write %s" % args[0])
		quit(2)
		return
	var per_side: int = int(args[1]) if args.size() > 1 else 25
	_ticks = int(args[2]) if args.size() > 2 else 36000
	var seed_value: int = int(args[3]) if args.size() > 3 else 1
	var difficulty_name: String = args[4] if args.size() > 4 else "normal"
	var rules: FavorRules = load(args[5]) as FavorRules if args.size() > 5 else null
	await process_frame
	CombatResolver.new_game()
	_root = Node3D.new()
	root.add_child(_root)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 1.0, 400.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	_root.add_child(floor_body)
	var difficulty := load("res://game/data/ai/duel_ai_%s.tres" % difficulty_name) as DuelAIDifficulty
	var dice := RandomNumberGenerator.new()
	dice.seed = seed_value
	for army: int in 2:
		for i: int in per_side:
			var column := i % ROW_WIDTH
			var row := i / ROW_WIDTH
			var x := (float(column) - float(ROW_WIDTH - 1) * 0.5) * SPACING.x
			var z := (LINE_DISTANCE * 0.5 + float(row) * SPACING.y) * (1.0 if army == 0 else -1.0)
			var controller := DuelAIController.new()
			controller.difficulty = difficulty
			var unit_id := army * 1000 + i + 1
			controller.rng_seed = seed_value * 100000 + unit_id
			var unit := UnitSpawner.spawn(_root, Vector3(x, 0.0, z), 0.0 if army == 0 else PI, unit_id, army, controller, 0, true, null, UnitSpawner.GREYBOX_SCENE)
			var armor_path := ARMORS[_draw(dice)]
			unit.equipment.armor = load(armor_path) as ArmorData if armor_path != "" else null
			if rules != null:
				unit.favor.rules = rules
			unit.favor_changed.connect(_on_favor_changed.bind(unit))
			unit.favor_tier_reached.connect(_on_tier.bind(unit))
			unit.died.connect(_on_died.bind(unit))
			_units.append(unit)
	_file.store_line("# favor_battle_sim per_side=%d ticks=%d seed=%d difficulty=%s rules=%s" % [per_side, _ticks, seed_value, difficulty_name, args[5] if args.size() > 5 else "default"])
	_file.store_line("# tick unit army reason delta total")
	physics_frame.connect(_on_physics_frame)


func _draw(dice: RandomNumberGenerator) -> int:
	var roll := dice.randf()
	var sum := 0.0
	for i: int in ARMOR_WEIGHTS.size():
		sum += ARMOR_WEIGHTS[i]
		if roll <= sum:
			return i
	return ARMOR_WEIGHTS.size() - 1


func _on_favor_changed(value: float, delta: float, reason: int, unit: Unit) -> void:
	var name := UnitFavor.reason_name(reason)
	_file.store_line("%d %d %d %s %+.2f %.2f" % [CombatResolver.tick, unit.unit_id, unit.army_id, name, delta, value])
	var entry: Array = _per_reason.get(name, [0, 0.0])
	entry[0] += 1
	entry[1] += delta
	_per_reason[name] = entry


func _on_tier(tier: int, value: float, unit: Unit) -> void:
	_file.store_line("%d %d %d TIER %d %.2f" % [CombatResolver.tick, unit.unit_id, unit.army_id, tier, value])
	var list: Array = _tier_first.get(tier, [])
	list.append(CombatResolver.tick)
	_tier_first[tier] = list


func _on_died(_info: HitInfo, unit: Unit) -> void:
	_deaths.append([CombatResolver.tick, unit.unit_id, unit.army_id])
	_file.store_line("%d %d %d DIED" % [CombatResolver.tick, unit.unit_id, unit.army_id])


func _alive(army: int) -> int:
	var count := 0
	for unit: Unit in _units:
		if unit.army_id == army and not unit.is_dead:
			count += 1
	return count


func _on_physics_frame() -> void:
	_tick += 1
	if _ended_at < 0 and (_alive(0) == 0 or _alive(1) == 0):
		_ended_at = _tick
		_file.store_line("# one army is gone at tick %d" % _tick)
	if _tick >= _ticks or (_ended_at >= 0 and _tick >= _ended_at + AFTERMATH_TICKS):
		_finish()


func _finish() -> void:
	physics_frame.disconnect(_on_physics_frame)
	var minutes := float(_tick) / 3600.0
	var fought := float(_ended_at if _ended_at >= 0 else _tick) / 3600.0
	_file.store_line("# SUMMARY: %d ticks (%.1f min), the melee lasted %.1f min, alive: army 0 = %d, army 1 = %d" % [_tick, minutes, fought, _alive(0), _alive(1)])
	var names: Array = _per_reason.keys()
	names.sort()
	for name: String in names:
		var entry: Array = _per_reason[name]
		_file.store_line("# reason %-14s %4d events, total %+8.1f, mean %+.2f" % [name, entry[0], entry[1], entry[1] / maxf(1.0, float(entry[0]))])
	var totals: Array[float] = []
	var tiers: Array[int] = []
	for unit: Unit in _units:
		totals.append(unit.favor.value)
		tiers.append(unit.favor.tier)
	totals.sort()
	var survivors: Array[float] = []
	for unit: Unit in _units:
		if not unit.is_dead:
			survivors.append(unit.favor.value)
	survivors.sort()
	_file.store_line("# final Favor of all %d fighters: min %.1f, median %.1f, p90 %.1f, max %.1f, mean %.1f" % [
		totals.size(), totals[0], totals[totals.size() / 2], totals[int(totals.size() * 0.9)], totals[-1], _mean(totals)])
	if not survivors.is_empty():
		_file.store_line("# final Favor of the %d survivors: min %.1f, median %.1f, max %.1f, mean %.1f" % [
			survivors.size(), survivors[0], survivors[survivors.size() / 2], survivors[-1], _mean(survivors)])
	var tier_counts := {}
	for tier: int in tiers:
		tier_counts[tier] = int(tier_counts.get(tier, 0)) + 1
	var tier_keys: Array = tier_counts.keys()
	tier_keys.sort()
	for tier: int in tier_keys:
		_file.store_line("# %d fighters ended at tier %d" % [tier_counts[tier], tier])
	var first_keys: Array = _tier_first.keys()
	first_keys.sort()
	for tier: int in first_keys:
		var list: Array = _tier_first[tier]
		list.sort()
		_file.store_line("# tier %d reached by %d fighters, the first at %.1f s, the median at %.1f s" % [tier, list.size(), float(list[0]) / 60.0, float(list[list.size() / 2]) / 60.0])
	_file.close()
	print("favor_battle_sim done: %d ticks, melee %.1f min, mean Favor %.1f" % [_tick, fought, _mean(totals)])
	quit(0)


func _mean(values: Array[float]) -> float:
	var sum := 0.0
	for value: float in values:
		sum += value
	return sum / maxf(1.0, float(values.size()))
