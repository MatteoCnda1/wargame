class_name UnitCombat
extends Node
## The combat state machine of a unit, its weapon traces and the reception of hits.
##
## Tick semantics (all durations are exact numbers of ticks):
##  - entering a state sets `state_ticks = 0`; every following tick adds one first;
##  - a state of duration D is therefore observed at the end of exactly D ticks, and left during
##    the D-th tick after the one that entered it;
##  - `state_progress` is (state_ticks + 1) / D at the end of a tick, so it reaches 1.0 on the last tick.

var unit: Unit
var rules: DamageRules
## What a blow, a parry and a rebound push (game/data/combat/hit_reaction_rules.tres).
var reactions: HitReactionRules

var state: Unit.CombatState = Unit.CombatState.IDLE
var state_ticks: int = 0
var state_progress: float = 0.0
var attack_kind: Unit.AttackKind = Unit.AttackKind.LIGHT
var combo_index: int = 0
## Dodge direction (look frame), snapped to one of 4 directions.
var dodge_direction: Vector2 = Vector2.ZERO
## Dodge direction in world space, locked at the start of the dodge.
var dodge_world_direction: Vector3 = Vector3.ZERO

var _next_combo: int = 0
var _chain_ticks_left: int = 0
var _attack_held: bool = false
var _hold_ticks: int = 0
var _pending_attack_age: int = -1
var _pending_dodge_age: int = -1
var _pending_dodge_direction: Vector2 = Vector2.ZERO
var _stagger_duration: int = 1
## State imposed by a hit (BLOCK_IMPACT or STAGGERED), applied at the start of the victim's next
## own tick so that its duration does not depend on the order in which units are processed.
var _reaction: int = -1
## Instance ids of the units already hit by the current swing (one hit per target and swing).
var _hit_set: Dictionary = {}

# Blade of the swing, in world space, as the visual left it at the end of a tick (see capture_blade).
var _cur_valid: bool = false
var _cur_guard: Vector3 = Vector3.ZERO
var _cur_tip: Vector3 = Vector3.ZERO
## Intermediate blades between the previous tick's pose and the current one, as given by the
## visual's optional weapon_blade_samples(): [guard, tip] pairs, oldest first. Empty = interpolate.
var _cur_samples: PackedVector3Array = PackedVector3Array()
## The blade the last trace ended on (the start of the next one).
var _swing_valid: bool = false
var _swing_guard: Vector3 = Vector3.ZERO
var _swing_tip: Vector3 = Vector3.ZERO
var _swing_first_trace: bool = false
var _warned_no_trace: bool = false

# Scratch objects of the trace, reused every tick.
var _query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
## Attacker to impact point, against the scenery only (walls, trees, terrain).
var _scenery_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _candidates: Dictionary = {}
var _ray_order: int = 0

const _TIME_EPSILON: float = 0.00001
const _MIN_RAY_LENGTH_SQ: float = 0.000001


func setup(owner_unit: Unit) -> void:
	unit = owner_unit
	if rules == null:
		rules = load("res://game/data/combat/damage_rules.tres") as DamageRules
	if reactions == null:
		reactions = load("res://game/data/combat/hit_reaction_rules.tres") as HitReactionRules
	_query.collision_mask = Hitbox.LAYER_VALUE
	_query.collide_with_areas = true
	_query.collide_with_bodies = false
	_query.hit_from_inside = true
	_scenery_query.collide_with_areas = false
	_scenery_query.collide_with_bodies = true


func reset() -> void:
	state = Unit.CombatState.IDLE
	state_ticks = 0
	state_progress = 0.0
	attack_kind = Unit.AttackKind.LIGHT
	combo_index = 0
	dodge_direction = Vector2.ZERO
	dodge_world_direction = Vector3.ZERO
	_next_combo = 0
	_chain_ticks_left = 0
	_attack_held = false
	_hold_ticks = 0
	_pending_attack_age = -1
	_pending_dodge_age = -1
	_reaction = -1
	_hit_set.clear()
	_cur_valid = false
	_swing_valid = false
	_cur_samples = PackedVector3Array()
	unit.combat_state_changed.emit(state)


## The controller was swapped: held inputs of the old controller are released.
func release_inputs() -> void:
	_attack_held = false
	_pending_attack_age = -1
	_pending_dodge_age = -1


func is_blocking() -> bool:
	return state == Unit.CombatState.BLOCKING or state == Unit.CombatState.BLOCK_IMPACT


func is_invulnerable() -> bool:
	if state != Unit.CombatState.DODGING:
		return false
	var stats := unit.stats
	return state_ticks >= stats.dodge_iframe_start and state_ticks < stats.dodge_iframe_start + stats.dodge_iframe_ticks


# --- Tick -------------------------------------------------------------------------------------

func tick(cmd: UnitCommand) -> void:
	if state == Unit.CombatState.DEAD:
		return
	if _reaction >= 0:
		_apply_reaction()
	else:
		state_ticks += 1
	if unit.equipment.weapon == null and (state == Unit.CombatState.WINDUP or state == Unit.CombatState.ACTIVE \
			or state == Unit.CombatState.RECOVERY):
		_drop_swing() # the weapon went away in mid-swing (dropped, taken): there is nothing left to swing
	if state == Unit.CombatState.ACTIVE:
		_trace_weapon()
	_register_inputs(cmd)
	_process_state(cmd)
	_update_progress()


## The unit lost its weapon during a swing: the swing ends, the combo is forgotten, the unit is idle.
func _drop_swing() -> void:
	_clear_combo()
	_pending_attack_age = -1
	_swing_valid = false
	_cur_valid = false
	_set_state(Unit.CombatState.IDLE)


func _apply_reaction() -> void:
	# A reaction is only set by receive_hit(), at the end of a round, and the victim's state does not
	# change before its next own tick: a BLOCK_IMPACT is always applied while the shield is still up.
	var reaction := _reaction as Unit.CombatState
	_reaction = -1
	_set_state(reaction)


func _register_inputs(cmd: UnitCommand) -> void:
	var buffer := unit.stats.input_buffer_ticks
	if cmd.attack_pressed:
		_attack_held = true
		_pending_attack_age = 0
	elif _pending_attack_age >= 0:
		_pending_attack_age += 1
		if _pending_attack_age > buffer:
			_pending_attack_age = -1
	if cmd.attack_released:
		_attack_held = false
	if cmd.dodge:
		_pending_dodge_age = 0
		_pending_dodge_direction = cmd.dodge_direction
	elif _pending_dodge_age >= 0:
		_pending_dodge_age += 1
		if _pending_dodge_age > buffer:
			_pending_dodge_age = -1


func _process_state(cmd: UnitCommand) -> void:
	var weapon := unit.equipment.weapon
	match state:
		Unit.CombatState.IDLE:
			_process_idle(cmd)
		Unit.CombatState.WINDUP:
			_process_windup(weapon)
		Unit.CombatState.ACTIVE:
			if state_ticks >= weapon.active_ticks(attack_kind, combo_index):
				_set_state(Unit.CombatState.RECOVERY)
		Unit.CombatState.RECOVERY:
			_process_recovery(cmd, weapon)
		Unit.CombatState.BLOCKING:
			if _try_pending_dodge():
				return
			if _pending_attack_age >= 0 and _try_start_attack(0):
				return
			if not cmd.block or not unit.ranged.allows_melee():
				_to_idle(cmd)
		Unit.CombatState.BLOCK_IMPACT:
			var shield := unit.equipment.shield
			if state_ticks >= (shield.impact_ticks if shield != null else 1):
				if cmd.block and shield != null:
					_set_state(Unit.CombatState.BLOCKING)
					state_ticks = shield.raise_ticks # still raised
					_update_progress()
				else:
					_to_idle(cmd)
		Unit.CombatState.DODGING:
			if state_ticks >= unit.stats.dodge_ticks:
				_to_idle(cmd)
		Unit.CombatState.STAGGERED:
			if state_ticks >= _stagger_duration:
				_to_idle(cmd)


func _process_idle(cmd: UnitCommand) -> void:
	if state_ticks > 0 and _chain_ticks_left > 0:
		_chain_ticks_left -= 1
		if _chain_ticks_left == 0:
			_next_combo = 0
	if _try_pending_dodge():
		return
	if _pending_attack_age >= 0 and _try_start_attack(_next_combo):
		return
	if cmd.block and unit.equipment.shield != null and unit.ranged.allows_melee():
		_set_state(Unit.CombatState.BLOCKING)


func _process_windup(weapon: WeaponData) -> void:
	if _attack_held:
		_hold_ticks += 1
	if attack_kind == Unit.AttackKind.LIGHT:
		if _attack_held and _hold_ticks >= weapon.heavy_hold_threshold_ticks:
			if unit.stamina.exhausted:
				_attack_held = false # too tired to charge: the swing is released as a light one
			else:
				_upgrade_to_heavy(weapon)
				return
		if not _attack_held and state_ticks >= weapon.windup_ticks(attack_kind, combo_index):
			_enter_active()
	else:
		var charge := weapon.windup_ticks(attack_kind, combo_index)
		if state_ticks >= charge and (not _attack_held or state_ticks >= charge + weapon.heavy_max_hold_ticks):
			_enter_active()


func _process_recovery(cmd: UnitCommand, weapon: WeaponData) -> void:
	if _try_pending_dodge():
		return
	var duration := weapon.recovery_ticks(attack_kind, combo_index)
	if _pending_attack_age >= 0 and attack_kind == Unit.AttackKind.LIGHT \
			and combo_index < weapon.combo_count() - 1 \
			and state_ticks >= duration - weapon.combo_window_ticks:
		if _try_start_attack(combo_index + 1):
			return
	if state_ticks >= duration:
		if attack_kind == Unit.AttackKind.LIGHT and combo_index < weapon.combo_count() - 1:
			_next_combo = combo_index + 1
			_chain_ticks_left = weapon.combo_window_ticks
		else:
			_next_combo = 0
			_chain_ticks_left = 0
		_to_idle(cmd)


## Goes back to IDLE and lets the unit react in the same tick (pending press, block held).
func _to_idle(cmd: UnitCommand) -> void:
	_set_state(Unit.CombatState.IDLE)
	_process_idle(cmd)


# --- Starting actions --------------------------------------------------------------------------

func _try_start_attack(combo: int) -> bool:
	var weapon := unit.equipment.weapon
	if weapon == null or not unit.ranged.allows_melee():
		_pending_attack_age = -1
		return false
	if unit.is_airborne and not unit.stats.attack_in_air:
		return false # the press stays buffered: it is used when the unit lands, if soon enough
	if not unit.stamina.can_spend():
		_pending_attack_age = -1 # too tired: the press is lost
		return false
	_pending_attack_age = -1
	_hold_ticks = 0
	attack_kind = Unit.AttackKind.LIGHT
	combo_index = clampi(combo, 0, weapon.combo_count() - 1)
	unit.stamina.consume(weapon.stamina_cost(combo_index) * unit.equipment.stamina_cost_mult())
	_set_state(Unit.CombatState.WINDUP)
	unit.attack_started.emit(attack_kind, combo_index)
	return true


func _upgrade_to_heavy(weapon: WeaponData) -> void:
	attack_kind = Unit.AttackKind.HEAVY
	combo_index = 0
	state_ticks = 0 # the heavy charge restarts from the raised pose of the light windup
	unit.stamina.consume(weapon.heavy_extra_stamina_cost * unit.equipment.stamina_cost_mult())
	_update_progress()
	unit.attack_upgraded.emit(attack_kind)


func _enter_active() -> void:
	_set_state(Unit.CombatState.ACTIVE)
	_hit_set.clear()
	# The swing starts from the blade as the previous tick left it.
	_swing_valid = _cur_valid
	_swing_guard = _cur_guard
	_swing_tip = _cur_tip
	_swing_first_trace = true
	if not _cur_valid and not _warned_no_trace:
		_warned_no_trace = true
		if Unit.report_setup_errors:
			push_error("Unit %d attacks but its visual gives fewer than 2 weapon_trace_points(): the swing can never hit anything." % unit.unit_id)


func _try_pending_dodge() -> bool:
	if _pending_dodge_age < 0:
		return false
	if unit.is_airborne and not unit.stats.dodge_in_air:
		return false
	if not unit.stamina.can_spend():
		_pending_dodge_age = -1
		return false
	_pending_dodge_age = -1
	var wanted := _pending_dodge_direction
	if wanted.length() < 0.1:
		dodge_direction = Vector2(0.0, -1.0)
	elif absf(wanted.x) > absf(wanted.y):
		dodge_direction = Vector2(signf(wanted.x), 0.0)
	else:
		dodge_direction = Vector2(0.0, signf(wanted.y))
	dodge_world_direction = Basis(Vector3.UP, unit.look_yaw) * Vector3(dodge_direction.x, 0.0, -dodge_direction.y)
	unit.stamina.consume(unit.stats.dodge_cost * unit.equipment.stamina_cost_mult())
	_clear_combo()
	_set_state(Unit.CombatState.DODGING)
	return true


func _clear_combo() -> void:
	_next_combo = 0
	_chain_ticks_left = 0
	_attack_held = false


func _set_state(new_state: Unit.CombatState) -> void:
	state = new_state
	state_ticks = 0
	_update_progress()
	unit.combat_state_changed.emit(state)


func _update_progress() -> void:
	if state == Unit.CombatState.IDLE:
		state_progress = 0.0
		return
	var duration := 0
	var weapon := unit.equipment.weapon
	match state:
		Unit.CombatState.WINDUP:
			duration = weapon.windup_ticks(attack_kind, combo_index)
		Unit.CombatState.ACTIVE:
			duration = weapon.active_ticks(attack_kind, combo_index)
		Unit.CombatState.RECOVERY:
			duration = weapon.recovery_ticks(attack_kind, combo_index)
		Unit.CombatState.BLOCKING:
			duration = unit.equipment.shield.raise_ticks if unit.equipment.shield != null else 1
		Unit.CombatState.BLOCK_IMPACT:
			duration = unit.equipment.shield.impact_ticks if unit.equipment.shield != null else 1
		Unit.CombatState.DODGING:
			duration = unit.stats.dodge_ticks
		Unit.CombatState.STAGGERED:
			duration = _stagger_duration
		Unit.CombatState.DEAD:
			state_progress = 1.0
			return
		_:
			state_progress = 0.0
			return
	state_progress = minf(1.0, float(state_ticks + 1) / float(maxi(1, duration)))


# --- Weapon traces (TECH 2.3) -----------------------------------------------------------------

## Remembers the blade as the visual left it at the end of this tick. Called by the unit after
## advance_pose(), only while a swing is being prepared or performed. The trace of the next tick
## reads these world positions: the pose AND the facing of the previous tick, which is also the
## state the hitboxes have in the physics server at that moment.
func capture_blade() -> void:
	if state != Unit.CombatState.WINDUP and state != Unit.CombatState.ACTIVE:
		_cur_valid = false
		return
	var points := unit.weapon_trace_points()
	if points.size() < 2:
		_cur_valid = false
		return
	_cur_guard = points[0].global_position
	_cur_tip = points[1].global_position
	_cur_valid = true
	_cur_samples = PackedVector3Array()
	if state == Unit.CombatState.ACTIVE and rules.trace_substeps > 1:
		_cur_samples = unit.weapon_blade_samples(rules.trace_substeps - 1)


## Sweeps the blade from where the last trace ended to where the visual left it. Called at the
## start of a tick while the state is still ACTIVE. Hits are only queued: the CombatResolver applies
## them once every unit has traced (docs/TECH.md 2.3, 5.1).
func _trace_weapon() -> void:
	if not _cur_valid:
		_swing_valid = false
		return
	if _swing_valid:
		_sweep()
	_swing_guard = _cur_guard
	_swing_tip = _cur_tip
	_swing_valid = true
	_swing_first_trace = false


## Tests the blade at `substeps + 1` instants (the two ends of the tick plus the intermediate
## blades), at `trace_points_per_blade` points each: one ray per point and sub-step (its path), and
## one along every blade. The first thing the blade really crosses wins, not the first ray that
## reports something.
func _sweep() -> void:
	var steps := maxi(1, rules.trace_substeps)
	var count := maxi(2, rules.trace_points_per_blade)
	var guards := PackedVector3Array()
	var tips := PackedVector3Array()
	guards.resize(steps + 1)
	tips.resize(steps + 1)
	guards[0] = _swing_guard
	tips[0] = _swing_tip
	guards[steps] = _cur_guard
	tips[steps] = _cur_tip
	var provided := _cur_samples.size() >= (steps - 1) * 2
	for i: int in range(1, steps):
		if provided:
			guards[i] = _cur_samples[(i - 1) * 2]
			tips[i] = _cur_samples[(i - 1) * 2 + 1]
		else:
			var blade := interpolate_blade(_swing_guard, _swing_tip, _cur_guard, _cur_tip, float(i) / float(steps))
			guards[i] = blade[0]
			tips[i] = blade[1]
	var space := unit.get_world_3d().direct_space_state
	_candidates.clear()
	_ray_order = 0
	var span := 1.0 / float(steps)
	for i: int in steps:
		# The tip leads the blow: its path is offered first, so it wins a tie.
		for j: int in range(count - 1, -1, -1):
			var weight := float(j) / float(count - 1)
			_cast_ray(space, guards[i].lerp(tips[i], weight), guards[i + 1].lerp(tips[i + 1], weight), float(i) * span, span)
	for i: int in range(0 if _swing_first_trace else 1, steps + 1):
		_cast_ray(space, guards[i], tips[i], float(i) * span, 0.0)
	if _candidates.is_empty():
		return
	var motion := tips[steps] - tips[0]
	var ids := _candidates.keys()
	ids.sort()
	for id: int in ids:
		var candidate: Array = _candidates[id]
		var hitbox: Hitbox = candidate[2]
		if _scenery_between(space, candidate[3] as Vector3):
			# The blade went through a wall or a trunk to get there: no blow. The target stays
			# hittable for the rest of the swing, should the blade find a way round.
			continue
		_hit_set[id] = true
		_queue_hit(hitbox, candidate[3] as Vector3, motion)


## True when scenery lies between the attacker's shoulders and the point the blade touched.
func _scenery_between(space: PhysicsDirectSpaceState3D, point: Vector3) -> bool:
	if rules.scenery_mask == 0:
		return false
	var from := unit.global_position + Vector3.UP * rules.scenery_ray_height
	var back := from - point
	var length := back.length()
	_scenery_query.from = from
	# Stops a little before the point (DamageRules.scenery_ray_margin); a point closer than that is not blocked.
	_scenery_query.to = point + back * (minf(rules.scenery_ray_margin, length) / length) if length > 0.0001 else point
	_scenery_query.collision_mask = rules.scenery_mask
	return not space.intersect_ray(_scenery_query).is_empty()


## A blade between two poses: the guard slides, the blade direction turns along the shortest arc.
## Used when the visual does not provide its own intermediate blades. Returns [guard, tip].
static func interpolate_blade(guard_a: Vector3, tip_a: Vector3, guard_b: Vector3, tip_b: Vector3, weight: float) -> Array[Vector3]:
	var guard := guard_a.lerp(guard_b, weight)
	var axis_a := tip_a - guard_a
	var axis_b := tip_b - guard_b
	var length := lerpf(axis_a.length(), axis_b.length(), weight)
	var direction := axis_a.normalized().slerp(axis_b.normalized(), weight) if axis_a.length_squared() > 0.000001 and axis_b.length_squared() > 0.000001 \
			else axis_a.lerp(axis_b, weight).normalized()
	return [guard, guard + direction * length]


func _cast_ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, time_start: float, time_span: float) -> void:
	var length_squared := from.distance_squared_to(to)
	if length_squared < _MIN_RAY_LENGTH_SQ:
		return
	var length := sqrt(length_squared)
	var order := _ray_order
	_ray_order += 1
	_query.from = from
	_query.to = to
	var excluded: Array[RID] = unit.hitboxes.rids()
	var owns_excluded := false
	for attempt: int in rules.trace_max_targets_per_ray:
		_query.exclude = excluded
		var hit := space.intersect_ray(_query)
		if hit.is_empty():
			return
		if not owns_excluded:
			excluded = excluded.duplicate()
			owns_excluded = true
		var hitbox := hit.get("collider") as Hitbox
		if hitbox == null or hitbox.unit == null:
			excluded.append(hit.get("rid", RID()))
			continue
		var target := hitbox.unit
		var id := target.get_instance_id()
		if not _hit_set.has(id):
			var point := hit.get("position", to) as Vector3
			var time := time_start + from.distance_to(point) / length * time_span
			_offer(id, time, order, hitbox, point)
		# Keep looking along the same ray for other units behind this one.
		excluded.append_array(target.hitboxes.rids())


## Keeps, per target, the hitbox the blade reached first (earliest time; the lowest ray order on a tie).
func _offer(target_id: int, time: float, order: int, hitbox: Hitbox, point: Vector3) -> void:
	var best: Array = _candidates.get(target_id, [])
	if best.is_empty() or time < float(best[0]) - _TIME_EPSILON \
			or (absf(time - float(best[0])) <= _TIME_EPSILON and order < int(best[1])):
		_candidates[target_id] = [time, order, hitbox, point]


func _queue_hit(hitbox: Hitbox, point: Vector3, motion: Vector3) -> void:
	var target := hitbox.unit
	if target == null or target.combat.state == Unit.CombatState.DEAD:
		return
	var direction := motion.normalized()
	if direction.length_squared() < 0.5:
		direction = (target.global_position - unit.global_position).normalized()
	var hit := CombatResolver.PendingHit.new()
	hit.attacker = unit
	hit.target = target
	hit.zone = hitbox.zone
	hit.point = point
	hit.direction = direction
	hit.kind = attack_kind
	hit.combo = combo_index
	hit.weapon = unit.equipment.weapon
	CombatResolver.queue_hit(hit)


# --- Receiving hits ----------------------------------------------------------------------------

## Applies a hit on this unit now. Returns the resolved HitInfo, or null when nothing landed (dead
## target, dodge invulnerability). The weapon traces do not call this directly: they queue the
## blow and the CombatResolver applies it at the end of the tick.
func receive_hit(attacker: Unit, zone: int, point: Vector3, direction: Vector3,
		kind: int, combo: int, weapon: WeaponData) -> HitInfo:
	if state == Unit.CombatState.DEAD or weapon == null:
		return null
	if is_invulnerable():
		return null
	var shield := unit.equipment.shield
	var blocking := _blocks_attacker(attacker, shield)
	var result := DamageModel.compute(weapon, rules, unit.equipment.armor, shield, kind, combo, zone, blocking)
	var info := HitInfo.new()
	info.tick = CombatResolver.tick
	info.attacker = attacker
	info.target = unit
	info.zone = zone
	info.damage_type = result.damage_type
	info.damage = result.damage
	info.point = point
	info.direction = direction
	info.blocked = result.blocked
	info.attack_kind = kind
	info.combo_index = combo
	info.friendly = attacker != null and attacker.army_id == unit.army_id

	if result.blocked:
		unit.stamina.consume(result.block_stamina_cost * unit.equipment.stamina_cost_mult())
		if unit.stamina.value <= 0.0:
			info.block_broken = true
	info.damage_applied = unit.health.apply_damage(result.damage)
	info.lethal = not unit.health.is_alive()

	if info.lethal:
		_die(info)
		return info
	if result.blocked:
		if info.block_broken:
			_stagger(rules.block_break_stagger_ticks)
		elif _reaction != Unit.CombatState.STAGGERED:
			_reaction = Unit.CombatState.BLOCK_IMPACT
		_push_after_parry(info)
		unit.blocked.emit(info)
	else:
		if kind == Unit.AttackKind.HEAVY and rules.heavy_staggers and state != Unit.CombatState.DODGING:
			_stagger(rules.stagger_ticks)
		elif kind == Unit.AttackKind.LIGHT and reactions.light_stun_ticks > 0 and state != Unit.CombatState.DODGING:
			_stagger(reactions.light_stun_ticks)
		_push_after_hit(info)
	unit.hit_received.emit(info)
	return info


## An arrow or a bolt of `shot` reached the hit zone `zone` of this unit at `point`, flying along `direction` at `speed`
## m/s. Same outcome as a blow (health, armour, death, reaction), without a guard: a shield in the way stopped it
## before (ProjectileSystem). `shooter` is null when it is gone. Returns null when nothing landed (dead target, dodge
## invulnerability, a projectile too slow to hurt).
func receive_projectile(shot: ProjectileSystem.Shot, shooter: Unit, zone: int, point: Vector3, direction: Vector3, speed: float) -> HitInfo:
	if state == Unit.CombatState.DEAD or is_invulnerable():
		return null
	var result := DamageModel.compute_projectile(shot.data, speed, rules, unit.equipment.armor, zone)
	if result.damage <= 0.0:
		return null
	var info := HitInfo.new()
	info.tick = CombatResolver.tick
	info.attacker = shooter
	info.target = unit
	info.zone = zone
	info.damage_type = result.damage_type
	info.damage = result.damage
	info.point = point
	info.direction = direction
	info.attack_kind = shot.data.attack_kind
	info.friendly = shot.owner_army_id == unit.army_id
	info.projectile = true
	info.impact_speed = speed
	info.shot_uid = shot.uid
	info.damage_applied = unit.health.apply_damage(result.damage)
	info.lethal = not unit.health.is_alive()
	if info.lethal:
		_die(info)
		return info
	if shot.data.stagger_ticks > 0 and state != Unit.CombatState.DODGING:
		_stagger(shot.data.stagger_ticks)
	var flat := Vector2(direction.x, direction.z)
	if shot.data.shove_speed > 0.0 and flat.length_squared() > 0.0001:
		unit.locomotion.add_shove(flat.normalized() * shot.data.shove_speed * reactions.zone_mult(zone))
	unit.hit_received.emit(info)
	return info


## A projectile landed in the solid shield of this unit: it stops there. The bearer pays a little stamina, and a guard
## that runs out of it breaks.
func receive_shield_projectile(shot: ProjectileSystem.Shot, point: Vector3, direction: Vector3) -> void:
	if state == Unit.CombatState.DEAD:
		return
	# The shield stops the arrow wherever it is touched, raised, carried or slung; only a guard pays stamina for it.
	if is_blocking():
		unit.stamina.consume(shot.data.shield_stamina_cost * unit.equipment.stamina_cost_mult())
	var info := HitInfo.new()
	info.tick = CombatResolver.tick
	info.target = unit
	info.zone = Unit.Zone.ARMS
	info.damage_type = Unit.DamageType.PIERCE
	info.point = point
	info.direction = direction
	info.blocked = true
	info.attack_kind = shot.data.attack_kind
	info.friendly = shot.owner_army_id == unit.army_id
	info.projectile = true
	info.shot_uid = shot.uid
	if unit.stamina.value <= 0.0 and is_blocking():
		info.block_broken = true
		_stagger(rules.block_break_stagger_ticks)
	unit.blocked.emit(info)


## The shield of this unit met another at speed (UnitContacts). It pays stamina; a raised shield feels the
## shock (BLOCK_IMPACT, the arm is pushed back) and, with no stamina left, the guard breaks. Called in the
## end-of-round resolution, so the reaction starts at the unit's next tick like the one of a blow.
func receive_clash(stamina_cost: float, _strength: float) -> void:
	if state == Unit.CombatState.DEAD:
		return
	unit.stamina.consume(stamina_cost * unit.equipment.stamina_cost_mult())
	if unit.stamina.value <= 0.0 and is_blocking():
		_stagger(rules.block_break_stagger_ticks)
	elif state == Unit.CombatState.BLOCKING and state_ticks >= unit.equipment.shield.raise_ticks \
			and _reaction != Unit.CombatState.STAGGERED:
		_reaction = Unit.CombatState.BLOCK_IMPACT


## The small physical answer to a blow that went through: the victim is shoved away from the attacker, harder for a
## heavy blow and a blow to the body than to the arm. A shove, not a state: it moves the capsule over a few ticks
## (UnitLocomotion.shove) and the world still stops it.
func _push_after_hit(info: HitInfo) -> void:
	var speed := reactions.shove_heavy if info.attack_kind == Unit.AttackKind.HEAVY else reactions.shove_light
	_shove_away_from(info, unit, speed * reactions.zone_mult(info.zone))


## A parried blow pushes the one who parries (a step back for a heavy one, more when the guard breaks) and bounces the
## attacker, whose blade stops on the shield.
func _push_after_parry(info: HitInfo) -> void:
	var heavy := info.attack_kind == Unit.AttackKind.HEAVY
	var speed := reactions.guard_break_shove if info.block_broken \
			else (reactions.parry_shove_heavy if heavy else reactions.parry_shove_light)
	_shove_away_from(info, unit, speed)
	if info.attacker != null and is_instance_valid(info.attacker) and info.attacker != unit:
		var rebound := reactions.rebound_heavy if heavy else reactions.rebound_light
		_shove_away_from(info, info.attacker, rebound, -1.0)


## Shoves `who` along the line from the attacker to the victim (turned a little towards the way the blade went), by
## `speed` m/s. `side` is -1 for the attacker (pushed the other way). Does nothing without an attacker or a speed.
func _shove_away_from(info: HitInfo, who: Unit, speed: float, side: float = 1.0) -> void:
	if speed <= 0.0 or info.attacker == null or not is_instance_valid(info.attacker):
		return
	var away := unit.global_position - info.attacker.global_position
	away.y = 0.0
	var blade := info.direction
	blade.y = 0.0
	var push := Vector3.ZERO
	if away.length_squared() > 0.0001:
		push = away.normalized()
	if blade.length_squared() > 0.0001:
		push += blade.normalized() * reactions.blade_weight
	if push.length_squared() < 0.0001:
		return
	push = push.normalized() * (speed * side)
	who.locomotion.add_shove(Vector2(push.x, push.z))


func _blocks_attacker(attacker: Unit, shield: ShieldData) -> bool:
	if shield == null or attacker == null or not is_blocking():
		return false
	if state == Unit.CombatState.BLOCKING and state_ticks < shield.raise_ticks:
		return false
	var to_attacker := attacker.global_position - unit.global_position
	to_attacker.y = 0.0
	if to_attacker.length_squared() < 0.0001:
		return true
	var facing := Basis(Vector3.UP, unit.look_yaw) * Vector3.FORWARD
	return facing.angle_to(to_attacker.normalized()) <= deg_to_rad(shield.block_arc_degrees * 0.5)


func _stagger(ticks: int) -> void:
	_stagger_duration = maxi(1, ticks)
	_clear_combo()
	_pending_attack_age = -1
	_pending_dodge_age = -1
	_reaction = Unit.CombatState.STAGGERED


## Kills the unit. `info` may be null (script or environment death).
func kill(info: HitInfo = null) -> void:
	if state == Unit.CombatState.DEAD:
		return
	unit.health.apply_damage(unit.health.value)
	_die(info)


## Signal order on a lethal blow (target side): health_changed, combat_state_changed(DEAD), then
## blocked (when the blow was parried), hit_received and finally died. The attacker's hit_landed
## follows. A death without a blow (`kill()`) emits health_changed, combat_state_changed(DEAD), died(null).
func _die(info: HitInfo) -> void:
	_reaction = -1
	_clear_combo()
	_pending_attack_age = -1
	_pending_dodge_age = -1
	_set_state(Unit.CombatState.DEAD)
	unit.hitboxes.set_enabled(false)
	unit.collision_layer = 0
	unit.ranged.on_died() # a drawn bow or a winch in progress is let go (and the sounds that go with them stop)
	if info != null:
		if info.blocked:
			unit.blocked.emit(info)
		unit.hit_received.emit(info)
	unit.died.emit(info)
