class_name UnitSolid
extends RefCounted
## The solid gear of a unit, as the simulation knows it: where its shield is. A pose per state of the
## SIMULATION (ShieldStance), followed with a limited speed, so the shield never jumps through somebody and
## never depends on the animation on screen (level of detail, camera, no visual at all on a server).
##
## It is updated once per tick, at the end of the unit's own tick, from the unit's own state only: its value
## cannot depend on the order in which units are processed. UnitContacts reads it, at the end of the round.

const DEFAULT_STANCE: ShieldStance = preload("res://game/data/combat/shield_stance.tres")

var unit: Unit
var stance: ShieldStance = DEFAULT_STANCE
## False without a shield: nothing but the capsule is solid then.
var has_shield: bool = false
## The shield hangs on the back (a bow or a crossbow in the hands): arrows still stop on it, the ground does not feel it.
var slung: bool = false
## Centre of the shield face in the frame of the unit (x right, y up, z forward), and the way it looks (degrees).
var position: Vector3 = Vector3.ZERO
var yaw_degrees: float = 0.0
var pitch_degrees: float = 0.0
var half_width: float = 0.33
var half_height: float = 0.33
var _shield: ShieldData
var _aim_position: Vector3 = Vector3.ZERO
var _aim_yaw: float = 0.0
var _aim_pitch: float = 0.0
var _aimed_state: int = -1
var _aimed_crouching: bool = false
## `UnitRanged.stance_turn` the pose was worked out for (the slung shield turns with the trunk of an archer standing side on).
var _aimed_turn: float = 0.0


func setup(owner_unit: Unit) -> void:
	unit = owner_unit
	reset()


## Puts the shield back in the carried position (spawn, respawn).
func reset() -> void:
	_refresh()
	if slung:
		position = stance.slung_position
		yaw_degrees = stance.slung_yaw_degrees
		pitch_degrees = stance.slung_pitch_degrees
	else:
		position = stance.carry_position
		yaw_degrees = stance.carry_yaw_degrees
		pitch_degrees = stance.carry_pitch_degrees


## Reads the shield the unit carries now (a test or a pickup may change it).
func _refresh() -> void:
	_shield = unit.equipment.shield
	has_shield = _shield != null
	slung = has_shield and unit.equipment.slot != 0
	_aimed_state = -1 # the pose has to be worked out again
	stance = _shield.stance if has_shield and _shield.stance != null else DEFAULT_STANCE
	if has_shield:
		half_width = maxf(_shield.width, 0.05) * 0.5
		half_height = maxf(_shield.height, 0.05) * 0.5


## Moves the shield one step towards the pose of the current combat state. Called at the end of the tick of the unit.
func update() -> void:
	if unit.equipment.shield != _shield or slung != (_shield != null and unit.equipment.slot != 0):
		_refresh()
	if not has_shield:
		return
	var state := unit.combat.state
	var crouching := unit.locomotion.is_crouching
	if state == _aimed_state and crouching == _aimed_crouching and unit.ranged.stance_turn == _aimed_turn and state != Unit.CombatState.BLOCK_IMPACT \
			and position == _aim_position and yaw_degrees == _aim_yaw and pitch_degrees == _aim_pitch:
		return # already there, and nothing that decides the pose has changed: most units, most ticks
	_aimed_state = state
	_aimed_crouching = crouching
	_aimed_turn = unit.ranged.stance_turn
	_aim()
	position = position.move_toward(_aim_position, stance.move_per_tick)
	yaw_degrees = move_toward(yaw_degrees, _aim_yaw, stance.turn_per_tick_degrees)
	pitch_degrees = move_toward(pitch_degrees, _aim_pitch, stance.turn_per_tick_degrees)


## Writes the pose the shield heads for in the current state into `_aim_position`, `_aim_yaw` and `_aim_pitch`
## (members, not a returned array: this runs for every unit at every tick).
func _aim() -> void:
	var where: Vector3 = stance.carry_position
	var yaw: float = stance.carry_yaw_degrees
	var pitch: float = stance.carry_pitch_degrees
	if slung:
		_aim_position = stance.slung_position
		_aim_yaw = stance.slung_yaw_degrees
		_aim_pitch = stance.slung_pitch_degrees
		var turn := unit.ranged.stance_angle()
		if turn != 0.0:
			# The trunk turns about the spine, the left shoulder forward: the shield on the back goes round with it, clockwise seen
			# from above (x right, z forward here), and the upper body sits back by `stance_offset` (z back in the scene).
			var pivot := Vector3(0.0, 0.0, stance.slung_turn_pivot_z)
			var rel := _aim_position - pivot
			_aim_position = pivot + Vector3(rel.x * cos(turn) + rel.z * sin(turn), rel.y, -rel.x * sin(turn) + rel.z * cos(turn))
			_aim_yaw -= rad_to_deg(turn)
			var shift := unit.ranged.stance_offset()
			_aim_position += Vector3(shift.x, shift.y, -shift.z)
		return
	match unit.combat.state:
		Unit.CombatState.BLOCKING:
			where = stance.raised_position
			yaw = stance.raised_yaw_degrees
			pitch = stance.raised_pitch_degrees
		Unit.CombatState.BLOCK_IMPACT:
			var left := 1.0 - clampf(unit.combat.state_progress, 0.0, 1.0)
			where = stance.raised_position - Vector3(0.0, 0.0, stance.impact_pushback * left * left)
			yaw = stance.raised_yaw_degrees
			pitch = stance.raised_pitch_degrees
		Unit.CombatState.WINDUP, Unit.CombatState.ACTIVE, Unit.CombatState.RECOVERY:
			where = stance.strike_position
			yaw = stance.strike_yaw_degrees
			pitch = stance.strike_pitch_degrees
	# Crouched, the carried shield goes down with the arm; a raised guard stays at the height of the eyes
	# (measured on the mannequin: 1.04 -> 0.58 m carried, 1.25 m raised either way).
	var guarding: bool = unit.combat.state == Unit.CombatState.BLOCKING or unit.combat.state == Unit.CombatState.BLOCK_IMPACT
	if unit.locomotion.is_crouching and not guarding:
		where.y -= stance.crouch_drop
	_aim_position = where
	_aim_yaw = yaw
	_aim_pitch = pitch


## The horizontal footprint of the shield in the frame of the unit: the centre (a to the right, f forward), the
## unit direction along its face and its half length, and the half depth (half the thickness, plus what the tilt of
## the disc adds). Writes the six numbers into `out` (centre a, centre f, tangent a, tangent f, half length,
## half depth).
func footprint(out: PackedFloat32Array) -> void:
	var yaw := deg_to_rad(yaw_degrees)
	out[0] = position.x
	out[1] = position.z
	out[2] = cos(yaw)
	out[3] = sin(yaw)
	out[4] = half_width
	out[5] = stance.thickness * 0.5 + stance.tilt_depth_share * half_height * absf(sin(deg_to_rad(pitch_degrees)))


## An upper bound of the half depth of the footprint (the tilt of the disc adds at most `tilt_depth_share` of the half height).
func max_half_depth() -> float:
	return stance.thickness * 0.5 + stance.tilt_depth_share * half_height


## Whether the shield is an obstacle for the other bodies on the ground (carried or raised, not slung on the back).
func blocks_movement() -> bool:
	return has_shield and not slung
