class_name UnitThreats
extends RefCounted
## Registry of the units that are winding up or swinging a weapon, whatever their visual is.
##
## The damage zones of a mannequin only follow its bones while somebody who can hit it is close
## (UnitVisual._update_zones): moving a physics area every tick is the costly part of a crowd. The
## attacker may use any visual (greybox, mannequin, none), so the registry is fed by the unit itself
## (Unit._on_state_for_threats), not by the attacker's visual.
##
## `any_near()` answers "is a blade coming at this point?" for every unit at every tick. Asked of
## the whole registry it is O(units x attackers); a grid of the attackers, built once per round and
## kept up to date when an attacker joins or leaves, makes it O(units x attackers in the 3 x 3 cells
## around the unit). The answer is exactly the one of the plain loop (`any_near_linear`) for any
## tuning: the grid is only a broad phase, every candidate goes through the same distance test on
## its live position. Nothing in the answer depends on the order of the attackers or of the cells.

## Units in WINDUP or ACTIVE, in the order they started. Entries are removed when the state changes
## or the unit leaves the tree.
static var attackers: Array[Unit] = []

## Up to this many attackers the plain loop is cheaper than looking up nine cells. Tests set 0 to
## force the grid.
static var linear_below: int = 8
## Largest distance (m) an attacker walked from where the grid saw it, measured at each rebuild (that
## is: over one round). Tests read it; `drift_violations` counts the rounds in which it went past
## the `drift` the grid was built with, which would make a blade go unseen at the edge of its range.
static var max_drift_seen: float = 0.0
static var drift_violations: int = 0
## Grids built since the start (tests: a mutation that never rebuilds is seen).
static var rebuilds: int = 0

const _CELL_BIAS: int = 32768
const _CELL_LIMIT: int = 30000

static var _built: bool = false
static var _built_round: int = -1
static var _built_frame: int = -1
## Cell key -> Array[Unit] of the attackers whose position at the last build was in that cell.
static var _cells: Dictionary = {}
## Attackers the grid cannot place (position not finite or absurdly far): tested by every query.
static var _unplaced: Array[Unit] = []
## Parallel to `attackers`: the cell key of each (-1: unplaced) and where it was when the grid saw it.
static var _cell_keys: PackedInt64Array = PackedInt64Array()
static var _seen_at: PackedVector3Array = PackedVector3Array()
## What the grid was built for: reach of an arm, reach without weapon, alert margin, drift (m).
static var _arm_reach: float = 0.0
static var _default_reach: float = 0.0
static var _margin: float = 0.0
static var _drift: float = 0.0
static var _cell_size: float = 1.0
static var _inverse_cell: float = 1.0


static func set_threat(unit: Unit, threatening: bool) -> void:
	var index := attackers.find(unit)
	if threatening and index < 0:
		attackers.append(unit)
		if _built:
			_grid_add(unit)
	elif not threatening and index >= 0:
		attackers.remove_at(index)
		if _built:
			_grid_remove(index, unit)


## How far a blade can reach from the origin of `unit` (m): hand to tip of its weapon, plus the
## arm. `fallback` when the unit has no weapon.
static func reach_of(unit: Unit, arm_reach: float, fallback: float) -> float:
	var weapon := unit.equipment.weapon
	if weapon == null:
		return fallback
	return weapon.grip_length + weapon.blade_length + arm_reach


## Forgets the grid: the next query builds it again. The weapon setter of UnitEquipment calls it. Nothing
## calls it for a teleport: whoever moves an attacker further than `drift` in one round (a respawn
## placed while it still threatens, a scripted move, a test) must call it, or the blade may go unseen at
## the edge of its range until the next round (`drift_violations` counts it afterwards).
static func invalidate() -> void:
	_built = false


## Whether an attacker other than `self_unit` has `here` inside its reach plus `margin` (m): the
## test the damage zones wake up on. `drift` (m) is the most an attacker may walk in one round.
static func any_near(self_unit: Unit, here: Vector3, arm_reach: float, default_reach: float, margin: float, drift: float) -> bool:
	if attackers.size() <= linear_below or not here.is_finite():
		return any_near_linear(self_unit, here, arm_reach, default_reach, margin)
	var round_now: int = CombatResolver.tick
	var frame_now: int = Engine.get_physics_frames()
	if not _built or round_now != _built_round or frame_now != _built_frame \
			or arm_reach != _arm_reach or default_reach != _default_reach or margin != _margin or drift != _drift \
			or _cell_keys.size() != attackers.size():
		_rebuild(arm_reach, default_reach, margin, drift, round_now - _built_round == 1)
		_built_round = round_now
		_built_frame = frame_now
	var cell_x: int = floori(here.x * _inverse_cell)
	var cell_z: int = floori(here.z * _inverse_cell)
	if absi(cell_x) >= _CELL_LIMIT or absi(cell_z) >= _CELL_LIMIT:
		return any_near_linear(self_unit, here, arm_reach, default_reach, margin)
	for threat: Unit in _unplaced:
		if _blade_reaches(threat, self_unit, here, arm_reach, default_reach, margin):
			return true
	for dx: int in range(cell_x - 1, cell_x + 2):
		for dz: int in range(cell_z - 1, cell_z + 2):
			var bucket: Variant = _cells.get(((dx + _CELL_BIAS) << 16) | (dz + _CELL_BIAS))
			if bucket == null:
				continue
			for threat: Unit in bucket as Array[Unit]:
				if _blade_reaches(threat, self_unit, here, arm_reach, default_reach, margin):
					return true
	return false


## The plain loop over every attacker: the definition of `any_near`, and what it falls back on.
static func any_near_linear(self_unit: Unit, here: Vector3, arm_reach: float, default_reach: float, margin: float) -> bool:
	for threat: Unit in attackers:
		if _blade_reaches(threat, self_unit, here, arm_reach, default_reach, margin):
			return true
	return false


static func _blade_reaches(threat: Unit, self_unit: Unit, here: Vector3, arm_reach: float, default_reach: float, margin: float) -> bool:
	if threat == self_unit or not is_instance_valid(threat):
		return false
	var radius: float = reach_of(threat, arm_reach, default_reach) + margin
	return here.distance_squared_to(threat.global_position) < radius * radius


# ---------------------------------------------------------------- grid

## Builds the grid from the live position of every attacker. The cell is as wide as the longest
## reach plus the margin plus the drift: a point is then within reach of an attacker only if the
## cell of that attacker (where it was when seen) is one of the 3 x 3 around the point.
static func _rebuild(arm_reach: float, default_reach: float, margin: float, drift: float, one_round_later: bool) -> void:
	rebuilds += 1
	if _built and one_round_later and _cell_keys.size() == attackers.size():
		var worst: float = 0.0
		for i: int in attackers.size():
			if is_instance_valid(attackers[i]):
				var live: Vector3 = attackers[i].global_position
				if live.is_finite():
					worst = maxf(worst, live.distance_to(_seen_at[i]))
		max_drift_seen = maxf(max_drift_seen, worst)
		if worst > _drift:
			drift_violations += 1
			push_warning("UnitThreats: an attacker walked %.2f m in one round, past the drift of %.2f m the grid allows" % [worst, _drift])
	_arm_reach = arm_reach
	_default_reach = default_reach
	_margin = margin
	_drift = maxf(drift, 0.0)
	var longest: float = default_reach
	for i: int in attackers.size():
		if is_instance_valid(attackers[i]):
			longest = maxf(longest, reach_of(attackers[i], arm_reach, default_reach))
	_cell_size = maxf(longest + margin + _drift, 0.5)
	_inverse_cell = 1.0 / _cell_size
	_cells.clear()
	_unplaced.clear()
	_cell_keys.resize(attackers.size())
	_seen_at.resize(attackers.size())
	_built = true
	for i: int in attackers.size():
		if is_instance_valid(attackers[i]):
			_place(i, attackers[i])
		else:
			_cell_keys[i] = -1
			_seen_at[i] = Vector3.ZERO


static func _grid_add(unit: Unit) -> void:
	# A longer weapon than the grid was built for would need wider cells.
	if reach_of(unit, _arm_reach, _default_reach) + _margin + _drift > _cell_size:
		_built = false
		return
	_cell_keys.append(-1)
	_seen_at.append(Vector3.ZERO)
	_place(attackers.size() - 1, unit)


static func _place(index: int, unit: Unit) -> void:
	var at: Vector3 = unit.global_position
	_seen_at[index] = at
	var key: int = -1
	if at.is_finite():
		var cell_x: int = floori(at.x * _inverse_cell)
		var cell_z: int = floori(at.z * _inverse_cell)
		if absi(cell_x) < _CELL_LIMIT and absi(cell_z) < _CELL_LIMIT:
			key = ((cell_x + _CELL_BIAS) << 16) | (cell_z + _CELL_BIAS)
	_cell_keys[index] = key
	if key < 0:
		_unplaced.append(unit)
		return
	var bucket: Variant = _cells.get(key)
	if bucket == null:
		var fresh: Array[Unit] = [unit]
		_cells[key] = fresh
	else:
		(bucket as Array[Unit]).append(unit)


static func _grid_remove(index: int, unit: Unit) -> void:
	var key: int = _cell_keys[index]
	_cell_keys.remove_at(index)
	_seen_at.remove_at(index)
	if key < 0:
		_unplaced.erase(unit)
		return
	var bucket: Variant = _cells.get(key)
	if bucket == null:
		_built = false
		return
	var list := bucket as Array[Unit]
	list.erase(unit)
	if list.is_empty():
		_cells.erase(key)
