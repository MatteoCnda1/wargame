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
var _hit_set: Dictionary = {}
var _trace_valid: bool = false
var _prev_guard: Vector3 = Vector3.ZERO
var _prev_tip: Vector3 = Vector3.ZERO


func setup(owner_unit: Unit) -> void:
	unit = owner_unit
	if rules == null:
		rules = load("res://game/data/combat/damage_rules.tres") as DamageRules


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
	_trace_valid = false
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
	if state == Unit.CombatState.ACTIVE:
		_trace_weapon()
	_register_inputs(cmd)
	_process_state(cmd)
	_update_progress()


func _apply_reaction() -> void:
	var reaction := _reaction as Unit.CombatState
	_reaction = -1
	if reaction == Unit.CombatState.BLOCK_IMPACT and not is_blocking():
		state_ticks += 1 # the shield went down in the meantime: nothing to absorb
		return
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
			if not cmd.block:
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
	if cmd.block and unit.equipment.shield != null:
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
	if weapon == null:
		_pending_attack_age = -1
		return false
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
	unit.attack_started.emit(attack_kind, combo_index)


func _enter_active() -> void:
	_set_state(Unit.CombatState.ACTIVE)
	_hit_set.clear()
	_record_trace_points()


func _try_pending_dodge() -> bool:
	if _pending_dodge_age < 0:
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

func _record_trace_points() -> void:
	var points := unit.weapon_trace_points()
	if points.size() < 2:
		_trace_valid = false
		return
	_prev_guard = points[0].global_position
	_prev_tip = points[1].global_position
	_trace_valid = true


## Casts rays from the previous to the current guard and tip, plus along the blade, against the
## hitboxes layer only. Called at the start of a tick while the state is still ACTIVE, so the
## swept pose is the one the visual produced at the end of the previous tick.
func _trace_weapon() -> void:
	var points := unit.weapon_trace_points()
	if points.size() < 2:
		return
	var guard := points[0].global_position
	var tip := points[1].global_position
	if _trace_valid:
		var motion := tip - _prev_tip
		var exclude: Array[RID] = unit.hitboxes.rids().duplicate()
		var space := unit.get_world_3d().direct_space_state
		_cast_segment(space, _prev_tip, tip, motion, exclude)
		_cast_segment(space, _prev_guard, guard, motion, exclude)
		_cast_segment(space, guard, tip, motion, exclude)
	_prev_guard = guard
	_prev_tip = tip
	_trace_valid = true


func _cast_segment(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, motion: Vector3, exclude: Array[RID]) -> void:
	if from.distance_squared_to(to) < 0.000001:
		return
	var query := PhysicsRayQueryParameters3D.create(from, to, Hitbox.LAYER_VALUE)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.hit_from_inside = true
	query.exclude = exclude
	for attempt: int in 4:
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return
		var hitbox := hit.get("collider") as Hitbox
		if hitbox == null or hitbox.unit == null:
			exclude.append(hit.get("rid", RID()))
			query.exclude = exclude
			continue
		var target := hitbox.unit
		if not _hit_set.has(target.unit_id):
			_hit_set[target.unit_id] = true
			_resolve_hit(target, hitbox, hit.get("position", to) as Vector3, motion)
		# Keep looking along the same ray for other targets behind this one.
		exclude.append_array(target.hitboxes.rids())
		query.exclude = exclude


func _resolve_hit(target: Unit, hitbox: Hitbox, point: Vector3, motion: Vector3) -> void:
	if target.combat.state == Unit.CombatState.DEAD:
		return
	var direction := motion.normalized()
	if direction.length_squared() < 0.5:
		direction = (target.global_position - unit.global_position).normalized()
	var info := target.combat.receive_hit(unit, hitbox.zone, point, direction, attack_kind, combo_index, unit.equipment.weapon)
	if info != null:
		unit.hit_landed.emit(info)


# --- Receiving hits ----------------------------------------------------------------------------

## Applies a hit on this unit. Returns the resolved HitInfo, or null when nothing landed
## (dead target, dodge invulnerability).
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
	info.tick = unit.sim_tick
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

	if result.blocked:
		unit.stamina.consume(result.block_stamina_cost * unit.equipment.stamina_cost_mult())
		if unit.stamina.value <= 0.0:
			info.block_broken = true
	unit.health.apply_damage(result.damage)
	info.lethal = not unit.health.is_alive()

	if info.lethal:
		_die(info)
		return info
	if result.blocked:
		if info.block_broken:
			_stagger(rules.block_break_stagger_ticks)
		elif _reaction != Unit.CombatState.STAGGERED:
			_reaction = Unit.CombatState.BLOCK_IMPACT
		unit.blocked.emit(info)
	elif kind == Unit.AttackKind.HEAVY and rules.heavy_staggers and state != Unit.CombatState.DODGING:
		_stagger(rules.stagger_ticks)
	unit.hit_received.emit(info)
	return info


func _blocks_attacker(attacker: Unit, shield: ShieldData) -> bool:
	if shield == null or not is_blocking():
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


func _die(info: HitInfo) -> void:
	_reaction = -1
	_clear_combo()
	_pending_attack_age = -1
	_pending_dodge_age = -1
	_set_state(Unit.CombatState.DEAD)
	unit.hitboxes.set_enabled(false)
	unit.collision_layer = 0
	if info != null:
		unit.hit_received.emit(info)
	unit.died.emit(info)
