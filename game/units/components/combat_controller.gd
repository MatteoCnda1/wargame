class_name UnitCombat
extends Node
## The combat state machine of a unit and the reception of hits. The blade of a blow is swept by MeleeSweep (docs/TECH.md 5.10).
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
## The numbers of the parry with a weapon and of the bind (game/data/combat/parry_rules.tres).
var parry: ParryRules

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
## Instance ids of the units already hit by the current swing (one hit per target and swing); a negative id: a blade already met.
var _hit_set: Dictionary = {}
## The blow of this unit met something (a body, a shield, a blade that held it) and is over: it goes through nothing (docs/TECH.md 5.13).
## Cleared when the next blow becomes active.
var blow_spent: bool = false
## The share of its force the blow still has (a parry that carried it away took some, docs/TECH.md 5.13). Cleared when the next blow becomes active.
var blow_mult: float = 1.0
## The bind this unit is in (docs/TECH.md 5.13), or null.
var bind: Bind
## The blade of the unit with this instance id does not stop the blow that is coming (a won force, a disengagement); 0 for none.
var blade_ignore_id: int = 0
## Ticks the next blow starts ahead in its preparation, from a bind won: applied when the unit leaves the bind.
var _follow_skip: int = 0
var _follow_ignore: int = 0
## Ticks left of the initiative a break gave (docs/TECH.md 5.13): a light blow pressed in this window follows the other with a step, ahead in its
## preparation. 0: none. `_initiative_over` is the instance id of the one who broke.
var initiative_ticks_left: int = 0
var _initiative_over: int = 0

func setup(owner_unit: Unit) -> void:
	unit = owner_unit
	if rules == null:
		rules = load("res://game/data/combat/damage_rules.tres") as DamageRules
	if reactions == null:
		reactions = load("res://game/data/combat/hit_reaction_rules.tres") as HitReactionRules
	if parry == null:
		parry = load("res://game/data/combat/parry_rules.tres") as ParryRules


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
	blow_spent = false
	blow_mult = 1.0
	bind = null
	blade_ignore_id = 0
	_follow_skip = 0
	_follow_ignore = 0
	unit.combat_state_changed.emit(state)


## The controller was swapped: held inputs of the old controller are released.
func release_inputs() -> void:
	_attack_held = false
	_pending_attack_age = -1
	_pending_dodge_age = -1


func is_blocking() -> bool:
	return state == Unit.CombatState.BLOCKING or state == Unit.CombatState.BLOCK_IMPACT


## Whether this unit can put up a guard: with a shield, or with a weapon whose parts stop a blade (docs/TECH.md 5.13).
func can_guard() -> bool:
	if unit.equipment.shield != null:
		return true
	var weapon := unit.equipment.weapon
	return weapon != null and not weapon.parry_segments.is_empty()


## Ticks a guard takes to go up: the shield's, else the weapon's.
func guard_raise_ticks() -> int:
	var shield := unit.equipment.shield
	if shield != null:
		return shield.raise_ticks
	var weapon := unit.equipment.weapon
	return weapon.parry_raise_ticks if weapon != null else 1


## Ticks the guard reacts to a blow it stopped.
func guard_impact_ticks() -> int:
	var shield := unit.equipment.shield
	if shield != null:
		return shield.impact_ticks
	var weapon := unit.equipment.weapon
	return weapon.parry_impact_ticks if weapon != null else 1


func is_invulnerable() -> bool:
	if state != Unit.CombatState.DODGING:
		return false
	var stats := unit.stats
	return state_ticks >= stats.dodge_iframe_start and state_ticks < stats.dodge_iframe_start + stats.dodge_iframe_ticks


# --- Tick -------------------------------------------------------------------------------------

func tick(cmd: UnitCommand) -> void:
	if state == Unit.CombatState.DEAD:
		return
	if initiative_ticks_left > 0:
		initiative_ticks_left -= 1
	if _reaction >= 0:
		_apply_reaction()
	else:
		state_ticks += 1
	if unit.equipment.weapon == null and (state == Unit.CombatState.WINDUP or state == Unit.CombatState.ACTIVE \
			or state == Unit.CombatState.RECOVERY):
		_drop_swing() # the weapon went away in mid-swing (dropped, taken): there is nothing left to swing
	_register_inputs(cmd)
	_process_state(cmd)
	_update_progress()


## The unit lost its weapon during a swing: the swing ends, the combo is forgotten, the unit is idle.
func _drop_swing() -> void:
	_clear_combo()
	_pending_attack_age = -1
	_set_state(Unit.CombatState.IDLE)


func _apply_reaction() -> void:
	# A reaction is only set by receive_hit(), at the end of a round, and the victim's state does not
	# change before its next own tick: a BLOCK_IMPACT is always applied while the shield is still up.
	var reaction := _reaction as Unit.CombatState
	_reaction = -1
	_set_state(reaction)
	if reaction == Unit.CombatState.BOUND:
		_pending_attack_age = -1
		_pending_dodge_age = -1
		_clear_combo()
	elif reaction == Unit.CombatState.IDLE and _follow_skip > 0:
		_start_follow_up()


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
			if state_ticks >= guard_impact_ticks():
				if cmd.block and can_guard():
					_set_state(Unit.CombatState.BLOCKING)
					state_ticks = guard_raise_ticks() # still raised
					_update_progress()
				else:
					_to_idle(cmd)
		Unit.CombatState.DODGING:
			if state_ticks >= unit.stats.dodge_ticks:
				_to_idle(cmd)
		Unit.CombatState.STAGGERED:
			if state_ticks >= _stagger_duration:
				_to_idle(cmd)
		Unit.CombatState.BOUND:
			# The buttons of the blow and of the dodge mean nothing in a bind: its choices are the command's `bind_choice`.
			_pending_attack_age = -1
			_pending_dodge_age = -1
			if bind == null or bind.ended:
				bind = null
				_to_idle(cmd)
			elif cmd.bind_choice != 0:
				bind.commit(unit, cmd.bind_choice, parry)


func _process_idle(cmd: UnitCommand) -> void:
	if state_ticks > 0 and _chain_ticks_left > 0:
		_chain_ticks_left -= 1
		if _chain_ticks_left == 0:
			_next_combo = 0
	if _try_pending_dodge():
		return
	if _pending_attack_age >= 0 and _try_start_attack(_next_combo):
		return
	if cmd.block and can_guard() and unit.ranged.allows_melee():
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
	blade_ignore_id = 0
	attack_kind = Unit.AttackKind.LIGHT
	combo_index = clampi(combo, 0, weapon.combo_count() - 1)
	unit.stamina.consume(weapon.stamina_cost(combo_index) * unit.equipment.stamina_cost_mult())
	_set_state(Unit.CombatState.WINDUP)
	if initiative_ticks_left > 0 and combo == 0:
		_follow_after(weapon)
	unit.attack_started.emit(attack_kind, combo_index)
	return true


## A light blow pressed while the initiative of a break lasts (*Nachreisen*): the fighter steps after the other, the blade of the other no longer stops
## the blow, and it starts ahead in its preparation. The initiative is spent.
func _follow_after(weapon: WeaponData) -> void:
	var over := instance_from_id(_initiative_over) as Unit
	initiative_ticks_left = 0
	_initiative_over = 0
	if over == null or not is_instance_valid(over):
		return
	blade_ignore_id = over.get_instance_id()
	state_ticks = clampi(parry.initiative_skip_ticks, 0, weapon.windup_ticks(attack_kind, combo_index) - 1)
	_step_towards(over, parry.initiative_step)
	_update_progress()


## A step of `speed` m/s towards `other` (the blow that follows a bind steps in: the *Nachreisen*).
func _step_towards(other: Unit, speed: float) -> void:
	var toward := other.global_position - unit.global_position
	toward.y = 0.0
	if toward.length_squared() > 0.0001 and speed > 0.0:
		toward = toward.normalized() * speed
		unit.locomotion.add_shove(Vector2(toward.x, toward.z))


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
	blow_spent = false
	blow_mult = 1.0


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
			duration = guard_raise_ticks()
		Unit.CombatState.BLOCK_IMPACT:
			duration = guard_impact_ticks()
		Unit.CombatState.DODGING:
			duration = unit.stats.dodge_ticks
		Unit.CombatState.STAGGERED:
			duration = _stagger_duration
		Unit.CombatState.BOUND:
			duration = parry.bind_window_ticks
		Unit.CombatState.DEAD:
			state_progress = 1.0
			return
		_:
			state_progress = 0.0
			return
	state_progress = minf(1.0, float(state_ticks + 1) / float(maxi(1, duration)))


# --- Blows (TECH 5.10) --------------------------------------------------------------------------

## Whether the current swing already hit the unit with this instance id (one hit per target and swing).
func has_hit(target_id: int) -> bool:
	return _hit_set.has(target_id)


func mark_hit(target_id: int) -> void:
	_hit_set[target_id] = true


## Whether the current swing already met the blade of the unit with this instance id.
func has_clashed(target_id: int) -> bool:
	return _hit_set.has(-target_id)


func mark_clash(target_id: int) -> void:
	_hit_set[-target_id] = true


# --- Receiving hits ----------------------------------------------------------------------------

## Applies a hit on this unit now. Returns the resolved HitInfo, or null when nothing landed (dead
## target, dodge invulnerability). MeleeSweep does not call this directly: it queues the blow and the
## CombatResolver applies it at the end of the tick.
## `shield_stop`: 1 when the blade was stopped by the solid shield (its geometry, MeleeSweep), 0 when it
## reached the body, -1 when the caller does not know (a script, a test): the guard state and its arc decide then.
## `thrust` and `flat` are the class of the contact (WeaponData).
func receive_hit(attacker: Unit, zone: int, point: Vector3, direction: Vector3,
		kind: int, combo: int, weapon: WeaponData, shield_stop: int = -1, thrust: bool = false, flat: bool = false, force_mult: float = 1.0) -> HitInfo:
	if state == Unit.CombatState.DEAD or weapon == null:
		return null
	if is_invulnerable():
		return null
	var shield := unit.equipment.shield
	var blocking: bool
	var guard_up := true
	if shield_stop < 0:
		blocking = _blocks_attacker(attacker, shield)
	else:
		# The blade met the shield on its way: the shield takes the blow, raised or not (the guard only decides who pays for it).
		blocking = shield_stop == 1 and shield != null
		guard_up = is_blocking() and not (state == Unit.CombatState.BLOCKING and shield != null and state_ticks < shield.raise_ticks)
	var result := DamageModel.compute(weapon, rules, unit.equipment.armor, shield, kind, combo, zone, blocking, thrust, flat)
	result.damage *= clampf(force_mult, 0.0, 1.0)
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
	info.thrust = thrust

	if result.blocked and guard_up:
		unit.stamina.consume(result.block_stamina_cost * unit.equipment.stamina_cost_mult())
		if unit.stamina.value <= 0.0:
			info.block_broken = true
	info.damage_applied = unit.health.apply_damage(result.damage)
	info.lethal = not unit.health.is_alive()

	if info.lethal:
		_die(info)
		return info
	if result.blocked and guard_up:
		if info.block_broken:
			_stagger(rules.block_break_stagger_ticks)
		elif _reaction != Unit.CombatState.STAGGERED:
			_reaction = Unit.CombatState.BLOCK_IMPACT
		_push_after_parry(info)
		unit.blocked.emit(info)
	elif result.blocked:
		# Stopped by a shield that was not raised (carried, slung): no guard to break and no stamina to pay, a small shove.
		_push_after_hit(info)
		unit.blocked.emit(info)
	else:
		if kind == Unit.AttackKind.HEAVY and rules.heavy_staggers and state != Unit.CombatState.DODGING:
			_stagger(rules.stagger_ticks)
		elif kind == Unit.AttackKind.LIGHT and reactions.light_stun_ticks > 0 and state != Unit.CombatState.DODGING:
			_stagger(reactions.light_stun_ticks)
		_push_after_hit(info)
	unit.hit_received.emit(info)
	return info


## Two blades met (docs/TECH.md 5.13): a blow against the blade this unit holds in guard, or two blows that cross (the pair was decided once, in the
## detection, `MeleeSweep._cross_pairs`). Called on `contact.target` in the resolution of the round, in a stable order, so nothing here depends on
## who ticked first; for two blows that cross both fighters are given the same treatment, whichever of them is the `attacker` of the contact.
func receive_blade_clash(contact: BladeContact) -> void:
	var attacker := contact.attacker
	if state == Unit.CombatState.DEAD or attacker == null or not is_instance_valid(attacker):
		return
	var strength := clampf(contact.relative_speed / maxf(parry.strength_reference_speed, 0.001), 0.0, 3.0)
	match contact.outcome:
		ParryJudge.Outcome.OVERPOWER:
			# The blade that strikes carries the other away: it pays, is shoved, and with no stamina left is staggered. A blow that was struck is over.
			_beaten(contact, ParryJudge.force_of(attacker, true), parry.overpower_shove, attacker)
		ParryJudge.Outcome.BEATEN:
			# The weaker of two blows that cross is beaten: its blow is over, it pays and is staggered.
			attacker.combat._beaten(contact, ParryJudge.force_of(unit, true), parry.overpower_shove, unit)
		_:
			_parry_pays(contact.lever_target, ParryJudge.force_of(attacker, true))
			if contact.crossing:
				attacker.combat._parry_pays(contact.lever_attacker, ParryJudge.force_of(unit, true)) # both blades bear the lever
			_start_bind(contact)
	unit.blades_met.emit(attacker, contact.point, strength, contact.u_target, contact.u_attacker)
	attacker.blades_met.emit(unit, contact.point, strength, contact.u_attacker, contact.u_target)


## A parry that holds: the guard pays by the lever (a blow on its weak costs more), by the force of the blow it bears; a guard with no stamina left breaks.
func _parry_pays(lever: float, force: float) -> void:
	var cost := parry.parry_stamina_cost * force * (2.0 - lever)
	unit.stamina.consume(cost * unit.equipment.stamina_cost_mult())
	if unit.stamina.value <= 0.0:
		_stagger(rules.block_break_stagger_ticks)
	elif _reaction != Unit.CombatState.STAGGERED and (state == Unit.CombatState.BLOCKING or state == Unit.CombatState.BLOCK_IMPACT):
		_reaction = Unit.CombatState.BLOCK_IMPACT


## The two blades bind: both fighters go into `BOUND` at their next tick, with one `Bind` between them. Nothing binds if one of them is already in
## a bind, is dead, or is about to be staggered by something else this round (the blow is then only stopped).
func _start_bind(contact: BladeContact) -> void:
	var attacker := contact.attacker
	if bind != null or attacker.combat.bind != null or state == Unit.CombatState.DEAD or attacker.combat.state == Unit.CombatState.DEAD:
		return
	if _reaction == Unit.CombatState.STAGGERED or attacker.combat._reaction == Unit.CombatState.STAGGERED or unit.stamina.value <= 0.0:
		return
	var made := Bind.new()
	var attacker_first := attacker.unit_id <= unit.unit_id
	made.a = attacker if attacker_first else unit
	made.b = unit if attacker_first else attacker
	var force_attacker := ParryJudge.force_of(attacker, true)
	var force_target := ParryJudge.force_of(unit, contact.crossing)
	made.force_a = force_attacker if attacker_first else force_target
	made.force_b = force_target if attacker_first else force_attacker
	made.lever_a = contact.lever_attacker if attacker_first else contact.lever_target
	made.lever_b = contact.lever_target if attacker_first else contact.lever_attacker
	made.point = contact.point
	made.born = CombatResolver.tick
	made.ticks_left = parry.bind_window_ticks
	CombatResolver.add_bind(made)
	for fighter: Unit in [made.a, made.b]:
		fighter.combat.bind = made
		fighter.combat._reaction = Unit.CombatState.BOUND
	attacker.bind_started.emit(unit, contact.point)
	unit.bind_started.emit(attacker, contact.point)


## The bind of this unit is over: `result` (a `Bind.Result`) says what it becomes, `with` is the other fighter. The state changes at the
## unit's next tick (as a reaction does), so nothing depends on who ticked first.
func leave_bind(result: int, with: Unit) -> void:
	var was := bind
	bind = null
	_follow_skip = 0 # nothing of an earlier bind is kept for this one
	_follow_ignore = 0
	initiative_ticks_left = 0
	_initiative_over = 0
	if state == Unit.CombatState.DEAD:
		return
	match result:
		Bind.Result.PUSHED:
			_shove_line(unit, with, parry.push_apart_shove)
		Bind.Result.PUSHED_HARD:
			_shove_line(unit, with, parry.tie_shove)
		Bind.Result.RETREAT:
			_shove_line(unit, with, parry.break_shove)
			_stagger(parry.break_recover_ticks) # out of tempo: the other holds the initiative for that long
		Bind.Result.STRIKE_FORCED:
			_follow_skip = parry.force_skip_ticks
			_follow_ignore = with.get_instance_id()
		Bind.Result.STRIKE_FAST:
			_follow_skip = parry.disengage_skip_ticks
			_follow_ignore = with.get_instance_id()
		Bind.Result.STRIKE_HELD:
			_follow_skip = parry.hold_skip_ticks
			_follow_ignore = with.get_instance_id()
		Bind.Result.STRIKE_INITIATIVE:
			# A lead in time, not a blow: the fighter is free at once and chooses (strike with a step, or guard); the window runs from now.
			initiative_ticks_left = parry.initiative_ticks
			_initiative_over = with.get_instance_id()
		Bind.Result.BEATEN:
			unit.stamina.consume(parry.beaten_stamina * unit.equipment.stamina_cost_mult())
			_shove_line(unit, with, parry.beaten_shove)
			_stagger(parry.beaten_ticks)
	if result != Bind.Result.BEATEN and _reaction != Unit.CombatState.STAGGERED:
		_reaction = Unit.CombatState.IDLE
	if was != null:
		unit.bind_ended.emit(result)


## The blow that a won bind gives starts ahead in its preparation (a light blow, the first of the chain, paid as usual), and the blade of the other
## no longer stops it. With no stamina to pay it, nothing starts.
func _start_follow_up() -> void:
	var skip := _follow_skip
	var ignore := _follow_ignore
	_follow_skip = 0
	_follow_ignore = 0
	var weapon := unit.equipment.weapon
	if weapon == null or not unit.ranged.allows_melee() or not unit.stamina.can_spend():
		return
	if not _try_start_attack(0):
		return
	blade_ignore_id = ignore
	state_ticks = clampi(skip, 0, weapon.windup_ticks(attack_kind, combo_index) - 1)
	var beaten := instance_from_id(ignore) as Unit
	if beaten != null and is_instance_valid(beaten):
		_step_towards(beaten, parry.follow_step) # whoever wins the iron steps in with his blow
	_update_progress()


## This unit lost the contact: it pays for the force of the other blade, is shoved away from `by`, and with no stamina left is staggered
## for the beaten time; else a guard that was up feels the shock.
func _beaten(_contact: BladeContact, force: float, shove: float, by: Unit) -> void:
	unit.stamina.consume(parry.overpower_stamina * force * unit.equipment.stamina_cost_mult())
	if unit.stamina.value <= 0.0 or state == Unit.CombatState.ACTIVE or state == Unit.CombatState.WINDUP or state == Unit.CombatState.RECOVERY:
		_stagger(parry.beaten_ticks)
	elif _reaction != Unit.CombatState.STAGGERED:
		_reaction = Unit.CombatState.BLOCK_IMPACT
	_shove_line(unit, by, shove)


## Shoves `who` away from `from` along the line between them, at `speed` m/s.
func _shove_line(who: Unit, from: Unit, speed: float) -> void:
	if speed <= 0.0 or not is_instance_valid(from):
		return
	var away := who.global_position - from.global_position
	away.y = 0.0
	if away.length_squared() < 0.0001:
		return
	away = away.normalized() * speed
	who.locomotion.add_shove(Vector2(away.x, away.z))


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
	elif state == Unit.CombatState.BLOCKING and state_ticks >= guard_raise_ticks() \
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
	initiative_ticks_left = 0 # a fighter who is struck or out of tempo has lost his initiative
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
	if bind != null:
		bind = null
		unit.bind_ended.emit(Bind.Result.STAND) # the sparks, the HUD and the arm hold nothing of a bind that a death freed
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
