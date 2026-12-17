class_name CombatResolver
extends Node
## End-of-tick resolution of weapon hits, so the result never depends on the order in which units
## are processed (the scene tree order, or later the order in which armies were created).
##
## A tick has two phases:
##  1. detection: every unit ticks, then `end_tick()` sweeps the baked blade of every unit whose blow is ACTIVE against the hit
##     volumes and the shield of the units near it, as they are at the end of this same round (MeleeSweep), and queues what it
##     touched. Nothing about any victim changes in this phase, so the order in which the units ticked does not matter;
##  2. resolution: `end_tick()` applies the queue in a stable order
##     (attacker `unit_id`, target `unit_id`, instance ids, detection sequence): damage, stamina,
##     reactions and signals. Two units striking each other in the same tick both land their blow,
##     and both can die.
##
## Who calls `end_tick()`:
##  - the game: this node, created on demand under the tree root, with the latest physics priority,
##    runs after every unit of the physics frame;
##  - hand-stepped tests: Phase2Fixture.step() after the last unit of the round;
##  - fallback for code that steps units by hand without calling it: a unit that ticks a second
##    time before `end_tick()` was called starts a new round, so the previous one is closed first
##    (hits resolve one round late at worst).

## A blow detected in the detection phase, waiting for the resolution phase.
class PendingHit extends RefCounted:
	var attacker: Unit
	var target: Unit
	var zone: int = 0
	var point: Vector3 = Vector3.ZERO
	var direction: Vector3 = Vector3.FORWARD
	var kind: int = 0
	var combo: int = 0
	var weapon: WeaponData
	var sequence: int = 0
	## 1: the blade was stopped by the solid shield of the target, 0: it reached the body (MeleeSweep).
	var shield_stop: int = 0
	var thrust: bool = false
	var flat: bool = false
	## The share of its damage this blow keeps (a parry carried away took some of it).
	var force_mult: float = 1.0
	## Not a blow on a body: two blades met (docs/TECH.md 5.13). `attacker` is the one whose sweep found it, `target` the one it met.
	var clash: BladeContact


## Global simulation tick: the number of rounds closed so far. `HitInfo.tick` carries it.
static var tick: int = 0
## Incremented by new_game(): a unit whose last tick belongs to an older game counts as not yet ticked.
static var game_epoch: int = 0
## Tick of the last blow or arrow that reached an enemy, anywhere in the battle (-1: none yet). Written by the
## Favor of whoever struck or was struck; reset by new_game(). Deterministic, and carried by UnitFavor.to_dict().
static var last_blow_tick: int = -1
## Microseconds spent in end_tick() while Unit.profiling is on (benches).
static var profile_usec: int = 0

static var _queue: Array[PendingHit] = []
## The binds that are alive, in the order they were made (docs/TECH.md 5.13).
static var _binds: Array[Bind] = []
static var _sequence: int = 0
static var _node: CombatResolver


## Makes sure the physics-frame driver exists in `scene_tree`. Called by every unit on entering the tree.
static func ensure(scene_tree: SceneTree) -> void:
	ProjectileSystem.ensure(scene_tree)
	if _node != null and is_instance_valid(_node):
		return
	_node = CombatResolver.new()
	_node.name = "CombatResolver"
	# Larger = later: after every unit (priority 0) of the same physics frame.
	_node.process_physics_priority = 1000000
	scene_tree.root.add_child.call_deferred(_node)


## Called at the start of every unit tick (fallback round detection, see the header).
static func begin_unit_tick(unit: Unit) -> void:
	# One integer per unit instead of a set: this runs for every unit, every tick.
	if unit.round_seen == tick:
		end_tick()
	unit.round_seen = tick


static func queue_hit(hit: PendingHit) -> void:
	_sequence += 1
	hit.sequence = _sequence
	_queue.append(hit)


## Closes the current round: resolves the queued hits and moves the global tick forward.
static func end_tick() -> void:
	var started_usec := Time.get_ticks_usec() if Unit.profiling else 0
	MeleeSweep.detect()
	if not _queue.is_empty():
		var hits: Array[PendingHit] = []
		for hit: PendingHit in _queue:
			# A unit freed since the blow was detected: the comparator only sees live units.
			if is_instance_valid(hit.attacker) and is_instance_valid(hit.target):
				hits.append(hit)
		_queue = []
		hits.sort_custom(_before)
		for hit: PendingHit in hits:
			if hit.clash != null:
				hit.target.combat.receive_blade_clash(hit.clash)
				continue
			var info := hit.target.combat.receive_hit(hit.attacker, hit.zone, hit.point, hit.direction, hit.kind, hit.combo, hit.weapon, hit.shield_stop, hit.thrust, hit.flat, hit.force_mult)
			if info != null:
				hit.attacker.hit_landed.emit(info)
	_step_binds()
	ProjectileSystem.end_round()
	UnitContacts.solve()
	tick += 1
	if Unit.profiling:
		profile_usec += Time.get_ticks_usec() - started_usec


static func add_bind(bind: Bind) -> void:
	_binds.append(bind)


static func bind_count() -> int:
	return _binds.size()


## Ages the binds of the round and resolves the ones that are ready, in the order they were made. A bind that lost a fighter (dead, staggered by
## a third blow, freed) ends at once. Called in the resolution of the round, after every unit has ticked and every blow has been applied.
static func _step_binds() -> void:
	if _binds.is_empty():
		return
	var rules := MeleeSweep._rules()
	var alive: Array[Bind] = []
	for bind: Bind in _binds:
		if bind.ended:
			continue
		if not is_instance_valid(bind.a) or not is_instance_valid(bind.b):
			bind.ended = true
			continue
		if bind.born == tick:
			alive.append(bind) # made in this very round: the fighters enter it at their next tick
			continue
		bind.age += 1
		bind.ticks_left -= 1
		var broken := false
		for fighter: Unit in [bind.a, bind.b]:
			var combat := fighter.combat
			# Still bound (or about to be) and nobody is dead or about to be knocked out of it.
			if combat.bind != bind or combat.state == Unit.CombatState.DEAD or combat._reaction == Unit.CombatState.STAGGERED \
					or (combat.state != Unit.CombatState.BOUND and combat._reaction != Unit.CombatState.BOUND):
				broken = true
		if broken:
			bind.ended = true
			for fighter: Unit in [bind.a, bind.b]:
				if is_instance_valid(fighter) and fighter.combat.bind == bind:
					fighter.combat.leave_bind(Bind.Result.STAND, bind.other(fighter))
			continue
		if not bind.ready(rules):
			alive.append(bind)
			continue
		bind.ended = true
		var results := Bind.results(bind.choice_a, bind.choice_b, bind.power_of(bind.a, rules), bind.power_of(bind.b, rules), rules)
		# A force that did not win (the other held, or they tied) costs more.
		for index: int in 2:
			var fighter: Unit = bind.a if index == 0 else bind.b
			var chose := bind.choice_a if index == 0 else bind.choice_b
			if chose == Bind.Choice.FORCE and (results[index] == Bind.Result.PUSHED or results[index] == Bind.Result.PUSHED_HARD):
				fighter.stamina.consume(rules.failed_force_stamina * fighter.equipment.stamina_cost_mult())
		bind.a.combat.leave_bind(results[0], bind.b)
		bind.b.combat.leave_bind(results[1], bind.a)
	_binds = alive


## Starts a new game: the global tick goes back to zero and nothing is pending. Call it when a match
## begins, before its units tick: `HitInfo.tick` (and what is seeded from it, such as the way a unit
## dies) then repeats from one game to the next instead of depending on how long the program has run.
static func new_game() -> void:
	_queue.clear()
	_binds.clear()
	_sequence = 0
	UnitContacts.reset()
	ProjectileSystem.reset()
	tick = 0
	last_blow_tick = -1
	game_epoch += 1 # units that already ticked in the previous game count as not yet ticked


## Forgets everything pending (tests that free their units between scenarios).
static func reset() -> void:
	_queue.clear()
	_binds.clear()
	UnitContacts.reset()
	ProjectileSystem.reset()
	tick += 1 # every unit counts as not yet ticked in the new round


static func pending_count() -> int:
	return _queue.size()


static func _before(a: PendingHit, b: PendingHit) -> bool:
	# The meetings of blades first, then the blows on bodies: whether a bind forms must not depend on whose blow on a body (or whose unit id) comes first
	# in the same round (a fighter hit in the very round his blade met the other is bound, and the hit that follows frees him).
	if (a.clash != null) != (b.clash != null):
		return a.clash != null
	if a.attacker.unit_id != b.attacker.unit_id:
		return a.attacker.unit_id < b.attacker.unit_id
	if a.target.unit_id != b.target.unit_id:
		return a.target.unit_id < b.target.unit_id
	var attacker_a := a.attacker.get_instance_id()
	var attacker_b := b.attacker.get_instance_id()
	if attacker_a != attacker_b:
		return attacker_a < attacker_b
	var target_a := a.target.get_instance_id()
	var target_b := b.target.get_instance_id()
	if target_a != target_b:
		return target_a < target_b
	return a.sequence < b.sequence


func _physics_process(_delta: float) -> void:
	end_tick()
