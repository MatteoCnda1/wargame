class_name UnitLocomotion
extends Node
## Walking, running, sprinting, jumping, crouching and the dodge step.
## Runs inside the unit tick, after the combat state machine, and moves the CharacterBody3D.

var unit: Unit
var is_sprinting: bool = false
var is_crouching: bool = false

var _shape_node: CollisionShape3D
var _capsule: CapsuleShape3D
var _air_ticks: int = 0
## A voluntary jump: airborne from the very tick of the jump (the grace period is only for losing the
## ground by accident, a step or a bump), until the unit comes down on the floor.
var _jumping: bool = false
var _step_distance: float = 0.0
var _foot: int = 0
## A push from outside (a blow, a clash), in m/s in the world: it moves the unit on top of what the unit does and fades.
## Applied after the unit's own move and against the world only (a wall stops it); never part of the unit's `velocity`.
var shove: Vector2 = Vector2.ZERO
## Set when something other than the unit's own movement (the contact solver) has moved it this round: a unit
## standing still is grounded again at its next tick instead of waiting for its idle ground check.
var displaced: bool = false
var _rules: ContactRules = UnitContacts.rules


func setup(owner_unit: Unit) -> void:
	unit = owner_unit
	_shape_node = unit.get_node("CollisionShape3D") as CollisionShape3D
	# Each unit owns its capsule: crouching resizes it.
	_capsule = (_shape_node.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
	_shape_node.shape = _capsule
	unit.floor_snap_length = unit.stats.floor_snap_length
	_apply_shape(false)


func reset() -> void:
	is_sprinting = false
	_apply_shape(false)
	_air_ticks = 0
	_jumping = false
	_step_distance = 0.0
	shove = Vector2.ZERO
	unit.velocity = Vector3.ZERO


func tick(cmd: UnitCommand) -> void:
	var stats := unit.stats
	var combat := unit.combat
	var state := combat.state
	var on_floor := unit.is_on_floor()
	var dead := state == Unit.CombatState.DEAD
	if dead:
		shove = Vector2.ZERO
	var movable := not dead and state != Unit.CombatState.STAGGERED

	if not dead:
		_update_crouch(cmd.crouch and state != Unit.CombatState.DODGING)

	var vertical := unit.velocity.y
	if cmd.jump and on_floor and movable and (state == Unit.CombatState.IDLE or state == Unit.CombatState.BLOCKING) \
			and not is_crouching and unit.stamina.can_spend():
		vertical = sqrt(2.0 * stats.gravity * stats.jump_height)
		unit.stamina.consume(stats.jump_cost * unit.equipment.stamina_cost_mult())
		on_floor = false
		_jumping = true
		unit.jumped.emit()
	elif on_floor:
		vertical = 0.0
	else:
		vertical = maxf(vertical - stats.gravity * Unit.TICK_DELTA, -stats.terminal_velocity)

	var horizontal := Vector2(unit.velocity.x, unit.velocity.z)
	is_sprinting = false
	if state == Unit.CombatState.DODGING:
		var progress := float(combat.state_ticks) / float(maxi(1, stats.dodge_ticks))
		var dash := stats.dodge_speed * (1.0 - progress * progress)
		horizontal = Vector2(combat.dodge_world_direction.x, combat.dodge_world_direction.z) * dash
	else:
		var target := Vector2.ZERO
		if movable and cmd.move.length_squared() > 0.0001:
			target = _target_velocity(cmd, state, on_floor)
		var accel := stats.acceleration if target != Vector2.ZERO else stats.deceleration
		if not on_floor:
			accel = stats.acceleration * stats.air_control if target != Vector2.ZERO else 0.0
		horizontal = horizontal.move_toward(target, accel * Unit.TICK_DELTA)

	# A unit standing still on the floor does not need the physics query every tick: it is only
	# re-grounded every `idle_ground_check_interval` ticks (spread by unit id so the cost is not synchronized).
	if on_floor and vertical == 0.0 and horizontal == Vector2.ZERO and state != Unit.CombatState.DODGING and shove == Vector2.ZERO and not displaced \
			and (unit.sim_tick + unit.unit_id) % maxi(1, stats.idle_ground_check_interval) != 0:
		unit.velocity = Vector3.ZERO
		_air_ticks = 0
		return
	unit.velocity = Vector3(horizontal.x, vertical, horizontal.y)
	unit.floor_snap_length = stats.sprint_floor_snap_length if is_sprinting else stats.floor_snap_length
	displaced = false
	unit.move_and_slide()
	_after_move(vertical)
	if shove != Vector2.ZERO:
		_apply_shove()


## Adds a push (m/s, world frame). The sum is capped: however many blows land, a body is never flung.
func add_shove(push: Vector2) -> void:
	if unit.combat.state == Unit.CombatState.DEAD:
		return
	shove = (shove + push).limit_length(_rules.shove_max_speed)


func _apply_shove() -> void:
	UnitContacts.move_on_floor(unit, Vector3(shove.x, 0.0, shove.y) * Unit.TICK_DELTA)
	shove *= _rules.shove_decay
	if shove.length_squared() < _rules.shove_min_speed * _rules.shove_min_speed:
		shove = Vector2.ZERO


## Floor contact after the last move: what the animation reads (the test stand-in of the unit
## overrides it, `CharacterBody3D.is_on_floor()` cannot be overridden).
func on_floor() -> bool:
	return unit.is_on_floor()


## No ground contact for more than the grace period: attack and dodge wait for the landing.
func is_airborne() -> bool:
	return _jumping or _air_ticks > unit.stats.airborne_grace_ticks


func _target_velocity(cmd: UnitCommand, state: Unit.CombatState, on_floor: bool) -> Vector2:
	var stats := unit.stats
	var equipment := unit.equipment
	var move := cmd.move.limit_length(1.0)
	var speed := stats.run_speed if cmd.run else stats.walk_speed
	if is_crouching:
		speed = stats.crouch_speed
	elif cmd.sprint and state == Unit.CombatState.IDLE and on_floor and move.y > stats.sprint_min_forward and unit.stamina.can_spend() \
			and unit.ranged.allows_sprint():
		speed = stats.sprint_speed
		is_sprinting = true
		unit.stamina.consume(stats.sprint_cost_per_second * Unit.TICK_DELTA * equipment.stamina_cost_mult())
	speed *= equipment.speed_mult() * unit.ranged.move_mult()
	match state:
		Unit.CombatState.BLOCKING, Unit.CombatState.BLOCK_IMPACT:
			if equipment.shield != null:
				speed *= equipment.shield.move_speed_mult
		Unit.CombatState.WINDUP, Unit.CombatState.ACTIVE, Unit.CombatState.RECOVERY:
			if equipment.weapon != null:
				speed *= equipment.weapon.move_mult(unit.combat.attack_kind)
		Unit.CombatState.BOUND:
			speed *= unit.combat.parry.bind_move_mult
	var local := Vector2(move.x * stats.sideways_speed_mult, move.y if move.y >= 0.0 else move.y * stats.backward_speed_mult)
	var world := Basis(Vector3.UP, unit.look_yaw) * Vector3(local.x, 0.0, -local.y)
	return Vector2(world.x, world.z) * speed


func _after_move(vertical_before: float) -> void:
	var on_floor := unit.is_on_floor()
	if on_floor and _jumping and vertical_before > 0.0:
		_air_ticks += 1 # still rising: the floor contact of the take-off tick is not a landing
	elif on_floor:
		if _air_ticks >= unit.stats.landing_min_air_ticks:
			unit.landed.emit(maxf(0.0, -vertical_before))
		_air_ticks = 0
		_jumping = false
		var speed := Vector2(unit.velocity.x, unit.velocity.z).length()
		if speed > 0.5:
			_step_distance += speed * Unit.TICK_DELTA
			if _step_distance >= unit.stats.step_length:
				_step_distance -= unit.stats.step_length
				_foot = 1 - _foot
				unit.footstep.emit(_foot)
	else:
		_air_ticks += 1


func _update_crouch(wanted: bool) -> void:
	if wanted == is_crouching:
		return
	if wanted:
		_apply_shape(true)
	elif _can_stand():
		_apply_shape(false)


func _can_stand() -> bool:
	var stats := unit.stats
	var extra := stats.stand_height - stats.crouch_height + 0.02
	return not unit.test_move(unit.global_transform, Vector3(0.0, extra, 0.0))


func _apply_shape(crouched: bool) -> void:
	is_crouching = crouched
	var stats := unit.stats
	var height := stats.crouch_height if crouched else stats.stand_height
	_capsule.radius = stats.radius
	_capsule.height = height
	_shape_node.position = Vector3(0.0, height * 0.5, 0.0)
