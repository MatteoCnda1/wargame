class_name BladeTrace
extends RefCounted
## Plays one weapon swing of a FakeUnit with the timings and the weapon trace of the simulation
## (UnitCombat in the simulation branch), and reports what the blade hit. Used by the tests and the
## probes: the visual's blade has to reach a mannequin standing 1.0-1.5 m away.
##
## Sim rules reproduced here (docs/TECH.md §5.1):
##  - entering a state sets state_ticks = 0; each following tick adds one first;
##  - state_progress = (state_ticks + 1) / duration at the end of the tick;
##  - at the start of a tick that begins in ACTIVE, three rays are cast on the hitbox layer from the
##    previous to the current guard, tip, and along the blade (guard to tip), with hit_from_inside;
##    the "previous" points are those of the end of the previous tick (recorded when ACTIVE starts);
##  - one hit per target per swing. The visual then advances its pose at the end of the tick.
## The arming sword: light windup [10, 10, 14], active [6, 6, 7]; a heavy attack starts as light
## windup 1, is held, and is upgraded at tick 18 to a heavy windup of 24 ticks and 9 active ticks.

const LIGHT_WINDUP: Array[int] = [10, 10, 14]
const LIGHT_ACTIVE: Array[int] = [6, 6, 7]
const HEAVY_UPGRADE_TICK: int = 18
const HEAVY_WINDUP: int = 24
const HEAVY_ACTIVE: int = 9

var attacker: FakeUnit
var visual: Node
var space: PhysicsDirectSpaceState3D
## Zones hit during the swing, in order (Unit.Zone values), and the tick of each.
var zones_hit: Array[int] = []
var hit_ticks: Array[int] = []
## Distance travelled by the tip between two traces (m), largest of the swing.
var max_tip_step: float = 0.0
var use_samples: bool = false
var _prev_guard: Vector3
var _prev_tip: Vector3
var _hit_owners: Dictionary = {}


func _init(attacker_unit: FakeUnit, attacker_visual: Node) -> void:
	attacker = attacker_unit
	visual = attacker_visual


## Plays `kind` (0 light, 1 heavy) with `combo`; calls `on_tick` (optional Callable(tick, state)) at
## every tick end. Returns the zone of the first hit, or -1.
func swing(kind: int, combo: int, on_tick: Callable = Callable()) -> int:
	space = attacker.get_world_3d().direct_space_state
	zones_hit.clear()
	hit_ticks.clear()
	_hit_owners.clear()
	var S: Dictionary = {"WINDUP": 1, "ACTIVE": 2, "RECOVERY": 3}
	var windup: int = LIGHT_WINDUP[combo]
	var active: int = LIGHT_ACTIVE[combo]
	var state: int = S["WINDUP"]
	var state_ticks: int = 0
	var duration: int = windup
	var heavy: bool = kind == 1
	var tick: int = 0
	attacker.combat.attack_kind = 0
	attacker.combat.combo_index = combo
	_set_state(state)
	attacker.attack_started.emit(0, combo)
	attacker.combat.state_progress = minf(1.0, 1.0 / float(duration))
	_tick_visual()
	var ended: bool = false
	while not ended and tick < 200:
		tick += 1
		state_ticks += 1
		if state == S["ACTIVE"]:
			_trace(tick)
		# State machine (the parts that matter to the pose).
		match state:
			1: # WINDUP
				if heavy:
					if attacker.combat.attack_kind == 0 and state_ticks >= HEAVY_UPGRADE_TICK:
						attacker.combat.attack_kind = 1
						attacker.combat.combo_index = 0
						state_ticks = 0
						duration = HEAVY_WINDUP
						attacker.attack_upgraded.emit(1)
					elif attacker.combat.attack_kind == 1 and state_ticks >= HEAVY_WINDUP:
						state = S["ACTIVE"]
						state_ticks = 0
						duration = HEAVY_ACTIVE
						_set_state(state)
						_record()
				elif state_ticks >= duration:
					state = S["ACTIVE"]
					state_ticks = 0
					duration = active
					_set_state(state)
					_record()
			2: # ACTIVE
				if state_ticks >= duration:
					state = S["RECOVERY"]
					state_ticks = 0
					duration = 16
					_set_state(state)
			3:
				if state_ticks >= duration:
					ended = true
		attacker.combat.state_progress = minf(1.0, float(state_ticks + 1) / float(maxi(1, duration)))
		_tick_visual()
		if on_tick.is_valid():
			on_tick.call(tick, state)
	_set_state(0)
	attacker.combat.state_progress = 0.0
	_tick_visual()
	return zones_hit[0] if not zones_hit.is_empty() else -1


func _set_state(state: int) -> void:
	attacker.combat.state = state as Unit.CombatState
	attacker.combat_state_changed.emit(state)


func _tick_visual() -> void:
	attacker.simulate_tick()


func _record() -> void:
	var points: Array = visual.call("weapon_trace_points")
	_prev_guard = (points[0] as Node3D).global_position
	_prev_tip = (points[1] as Node3D).global_position


func _trace(tick: int) -> void:
	var points: Array = visual.call("weapon_trace_points")
	var guard: Vector3 = (points[0] as Node3D).global_position
	var tip: Vector3 = (points[1] as Node3D).global_position
	max_tip_step = maxf(max_tip_step, tip.distance_to(_prev_tip))
	var exclude: Array[RID] = []
	var chain: Array[Array] = [[_prev_guard, _prev_tip]]
	if use_samples and visual.has_method("weapon_blade_samples"):
		# Same call as the simulation (rules.trace_substeps = 4: three blades between two ticks).
		var blades: PackedVector3Array = visual.call("weapon_blade_samples", 3)
		for i: int in blades.size() / 2:
			chain.append([blades[i * 2], blades[i * 2 + 1]])
	chain.append([guard, tip])
	for i: int in range(1, chain.size()):
		var prev: Array = chain[i - 1]
		var cur: Array = chain[i]
		_cast(prev[1], cur[1], exclude, tick)
		_cast(prev[0], cur[0], exclude, tick)
		_cast(cur[0], cur[1], exclude, tick)
	_prev_guard = guard
	_prev_tip = tip


func _cast(from: Vector3, to: Vector3, exclude: Array[RID], tick: int) -> void:
	if from.distance_squared_to(to) < 0.000001:
		return
	var query := PhysicsRayQueryParameters3D.create(from, to, Hitbox.LAYER_VALUE)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.hit_from_inside = true
	query.exclude = exclude
	for attempt: int in 8:
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty():
			return
		var collider: Object = hit["collider"]
		var owner_unit: Variant = collider.get(&"unit")
		var key: int = owner_unit.get_instance_id() if owner_unit != null else collider.get_instance_id()
		if not _hit_owners.has(key):
			_hit_owners[key] = true
			zones_hit.append(int(collider.get(&"zone")))
			hit_ticks.append(tick)
			return
		exclude.append(hit["rid"])
		query.exclude = exclude
