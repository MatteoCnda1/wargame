class_name UnitContacts
extends RefCounted
## Solid bodies and shields: units do not walk through each other, shields included. Resolved once per round,
## after every unit has ticked (CombatResolver.end_tick), from the final positions of the round: the result
## never depends on the order in which units are processed (docs/TECH.md 5.1).
##
## The physics engine does not do it: units no longer collide with each other there (their mask is the world and
## the vegetation only). A CharacterBody3D that moves against another one stops at it as it is at that moment, so
## two units walking at each other would end up at places that depend on which of the two moved first.
##
## What is solid: the capsule of every living unit, and the shield of the units that carry one (ShieldStance:
## a flat thick segment on the ground plane, since the units stand on it). What the solver does, per round:
##  1. the units, sorted by `unit_id`, are put in a grid; the pairs whose reach overlaps are listed;
##  2. a few passes over the pairs: for each overlapping pair, the deepest of capsule/capsule, shield/capsule and
##     shield/shield overlaps is split between the two units (the one that walks into the other gives way more,
##     the heavier one less), the result being applied to virtual positions;
##  3. each unit is moved once by the sum (move_and_collide against the world: a wall still wins);
##  4. two shields that meet at speed make a clash (shield_clashed, a shove for both, stamina, a reaction).
## Every sum is made in the sorted order of the pairs, so it is the same on every machine and in every tree order.

const RULES_PATH: String = "res://game/data/combat/contact_rules.tres"
const _NO_PAIR: int = -1

## One unit as the solver sees it. Reused from one round to the next.
class Body extends RefCounted:
	var unit: Unit
	var id: int = 0
	var army: int = 0
	var x: float = 0.0
	var z: float = 0.0
	var radius: float = 0.35
	var y_low: float = 0.0
	var y_high: float = 1.8
	var vx: float = 0.0
	var vz: float = 0.0
	var mass: float = 80.0
	var reach: float = 0.35
	var has_shield: bool = false
	# Shield footprint on the ground: centre offset from (x, z), unit tangent, half length, half depth.
	var shield_x: float = 0.0
	var shield_z: float = 0.0
	var tangent_x: float = 1.0
	var tangent_z: float = 0.0
	# The way the face of the shield looks, on the ground (unit vector).
	var face_x: float = 0.0
	var face_z: float = 1.0
	var half_length: float = 0.0
	var half_depth: float = 0.0
	var shield_low: float = 0.0
	var shield_high: float = 0.0
	var step_x: float = 0.0
	var step_z: float = 0.0
	var total_x: float = 0.0
	var total_z: float = 0.0
	# False until the shield geometry and the mass are worked out (only for the units that have a pair).
	var ready: bool = false
	# Moved by the previous pass of the solver (every body counts as moved in the first pass).
	var dirty: bool = true


## What the closest approach of two shapes says: `penetration` (metres, positive when they overlap), the unit
## vector from the first to the second, and what touched.
enum Touch { NONE, BODIES, SHIELD_BODY, BODY_SHIELD, SHIELDS }

## Microseconds spent in solve() while Unit.profiling is on (benches).
static var profile_usec: int = 0
static var rules: ContactRules = preload("res://game/data/combat/contact_rules.tres")

static var _units: Array[Unit] = []
static var _order_dirty: bool = false
static var _bodies: Array[Body] = []
static var _count: int = 0
## Cells of the grid hashed into a fixed table (a collision only adds a candidate pair: the distance test decides).
const _TABLE_SIZE: int = 1024
static var _table: PackedInt32Array = PackedInt32Array()
static var _next: PackedInt32Array = PackedInt32Array()
static var _stamp: PackedInt32Array = PackedInt32Array()
static var _stamp_id: int = 0
static var _candidates: PackedInt32Array = PackedInt32Array()
static var _pairs: PackedInt32Array = PackedInt32Array()
static var _clash_until: Dictionary = {}
## Pair key -> last tick at which the two shields were touching (a clash needs them to have been apart before).
static var _clash_touch: Dictionary = {}
static var _footprint: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
# Output of _touch (static so that nothing is allocated per pair).
static var _pen: float = 0.0
static var _nx: float = 0.0
static var _nz: float = 0.0
static var _px: float = 0.0
static var _pz: float = 0.0
static var _seg_t: float = 0.0
static var _seg_u: float = 0.0


static func register(unit: Unit) -> void:
	if not _units.has(unit):
		_units.append(unit)
		_order_dirty = true


static func unregister(unit: Unit) -> void:
	_units.erase(unit)


## Forgets what is pending between two games or two test scenarios.
static func reset() -> void:
	_clash_until.clear()
	_clash_touch.clear()


## The units the solver knows (living or not, in no particular order): for what looks at them all (projectiles).
static func units() -> Array[Unit]:
	return _units


static func registered_count() -> int:
	return _units.size()


# --- The round ---------------------------------------------------------------------------------------

static func solve() -> void:
	var started_usec := Time.get_ticks_usec() if Unit.profiling else 0
	if _units.size() > 1:
		_gather()
		if _count > 1:
			_find_pairs()
			if not _pairs.is_empty():
				_prepare_pairs()
				_separate()
				_apply()
				_clashes()
	if Unit.profiling:
		profile_usec += Time.get_ticks_usec() - started_usec


static func _gather() -> void:
	if _order_dirty:
		_units.sort_custom(func(a: Unit, b: Unit) -> bool: return a.unit_id < b.unit_id)
		_order_dirty = false
	_count = 0
	var previous_id: int = -2147483648
	for unit: Unit in _units:
		if unit.combat.state == Unit.CombatState.DEAD or not unit.is_inside_tree():
			continue
		if unit.unit_id < previous_id:
			_order_dirty = true # an id was changed after the unit was added: sorted again at the next round
		previous_id = unit.unit_id
		if _count >= _bodies.size():
			_bodies.append(Body.new())
		_fill(_bodies[_count], unit)
		_count += 1


## The cheap part, for every unit at every round: where it is, how fast, and how far its reach goes (a bound that
## needs no trigonometry: the shield is at the same distance from the body whichever way the unit looks).
static func _fill(body: Body, unit: Unit) -> void:
	var stats := unit.stats
	var position := unit.global_position
	var velocity := unit.velocity
	body.unit = unit
	body.id = unit.unit_id
	body.army = unit.army_id
	body.x = position.x
	body.z = position.z
	body.radius = stats.radius
	body.y_low = position.y
	body.y_high = position.y + (stats.crouch_height if unit.locomotion.is_crouching else stats.stand_height)
	body.vx = velocity.x
	body.vz = velocity.z
	body.reach = body.radius
	body.step_x = 0.0
	body.step_z = 0.0
	body.total_x = 0.0
	body.total_z = 0.0
	body.ready = false
	body.dirty = true
	var solid := unit.solid
	body.has_shield = solid.blocks_movement()
	if body.has_shield:
		var offset_x := solid.position.x
		var offset_z := solid.position.z
		body.reach = maxf(body.radius, sqrt(offset_x * offset_x + offset_z * offset_z) + solid.half_width + solid.max_half_depth())


## The rest, for the units that have a pair: the mass and the footprint of the shield on the ground.
static func _prepare(body: Body) -> void:
	body.ready = true
	var unit := body.unit
	var stats := unit.stats
	body.mass = stats.body_mass + (unit.equipment.armor.mass if unit.equipment.armor != null else 0.0)
	body.mass = maxf(body.mass, 1.0)
	if not body.has_shield:
		return
	var solid := unit.solid
	solid.footprint(_footprint)
	var yaw := unit.look_yaw
	# The unit looks along -Z when its yaw is 0, turning to the left when it grows: its right is (cos, -sin) and its
	# forward (-sin, -cos) in (x, z).
	var right_x := cos(yaw)
	var right_z := -sin(yaw)
	var forward_x := -sin(yaw)
	var forward_z := -cos(yaw)
	var a := _footprint[0]
	var f := _footprint[1]
	body.shield_x = right_x * a + forward_x * f
	body.shield_z = right_z * a + forward_z * f
	body.tangent_x = right_x * _footprint[2] + forward_x * _footprint[3]
	body.tangent_z = right_z * _footprint[2] + forward_z * _footprint[3]
	# The face looks along the normal of the footprint: (-sin, cos) in (right, forward) when the tangent is (cos, sin).
	body.face_x = right_x * -_footprint[3] + forward_x * _footprint[2]
	body.face_z = right_z * -_footprint[3] + forward_z * _footprint[2]
	body.half_length = _footprint[4]
	body.half_depth = _footprint[5]
	var middle := body.y_low + solid.position.y
	var half_high := solid.half_height * cos(deg_to_rad(solid.pitch_degrees)) + 0.03
	body.shield_low = middle - half_high
	body.shield_high = middle + half_high


static func _prepare_pairs() -> void:
	for k: int in (_pairs.size() >> 1):
		var a := _bodies[_pairs[k * 2]]
		if not a.ready:
			_prepare(a)
		var b := _bodies[_pairs[k * 2 + 1]]
		if not b.ready:
			_prepare(b)


## Fills `_pairs` with the (i, j) of the units whose reach overlaps, i < j, in a fixed order: by i, then by j.
static func _find_pairs() -> void:
	_pairs.clear()
	if _table.size() != _TABLE_SIZE:
		_table.resize(_TABLE_SIZE)
	_table.fill(_NO_PAIR)
	if _next.size() < _count:
		_next.resize(_count + 64)
	if _stamp.size() < _count:
		_stamp.resize(_count + 64)
	var inverse := 1.0 / maxf(rules.cell_size, 0.5)
	var allied_solid := rules.allied_shields_solid
	for i: int in _count:
		var body := _bodies[i]
		var cell := _cell_hash(floori(body.x * inverse), floori(body.z * inverse))
		_next[i] = _table[cell]
		_table[cell] = i
	for i: int in _count:
		var body := _bodies[i]
		var cx := floori(body.x * inverse) - 1
		var cz := floori(body.z * inverse) - 1
		_stamp_id += 1
		if _stamp_id > 1000000000:
			_stamp.fill(0)
			_stamp_id = 1
		_candidates.clear()
		for dx: int in 3:
			for dz: int in 3:
				var j: int = _table[_cell_hash(cx + dx, cz + dz)]
				while j != _NO_PAIR:
					if j > i and _stamp[j] != _stamp_id:
						_stamp[j] = _stamp_id # a cell can be reached twice when two cells share a slot of the table
						var other := _bodies[j]
						var gap := body.reach + other.reach
						if not allied_solid and body.army == other.army:
							gap = body.radius + other.radius # allies only push each other with their bodies
						var ox := other.x - body.x
						var oz := other.z - body.z
						if ox * ox + oz * oz < gap * gap:
							_candidates.append(j)
					j = _next[j]
		if not _candidates.is_empty():
			if _candidates.size() > 1:
				_candidates.sort() # the order of the pairs never depends on the grid
			for j: int in _candidates:
				_pairs.append(i)
				_pairs.append(j)


## The units whose place, as the last round of `solve()` gathered it, is in the cells that meet the box [low, high] (x, z of the ground),
## appended to `out` once each (the cells are the ones of the pair search: nothing is gathered again). A unit may be a cell or two
## farther than the box: the caller keeps the margin of one tick of movement and tests the exact place itself. `MeleeSweep` asks it for
## the targets of a blade instead of going through every unit of the battle.
static func nearby(low: Vector2, high: Vector2, out: Array[Unit]) -> void:
	if _count < 2 or _table.size() != _TABLE_SIZE:
		return
	var inverse := 1.0 / maxf(rules.cell_size, 0.5)
	_stamp_id += 1
	if _stamp_id > 1000000000:
		_stamp.fill(0)
		_stamp_id = 1
	for cx: int in range(floori(low.x * inverse), floori(high.x * inverse) + 1):
		for cz: int in range(floori(low.y * inverse), floori(high.y * inverse) + 1):
			var index: int = _table[_cell_hash(cx, cz)]
			while index != _NO_PAIR:
				if _stamp[index] != _stamp_id:
					_stamp[index] = _stamp_id
					var unit := _bodies[index].unit
					if is_instance_valid(unit):
						out.append(unit)
				index = _next[index]


static func _cell_hash(cx: int, cz: int) -> int:
	return ((cx * 73856093) ^ (cz * 19349663)) & (_TABLE_SIZE - 1)


static func _separate() -> void:
	var stiffness := rules.stiffness
	for pass_index: int in rules.iterations:
		var moved := false
		for k: int in (_pairs.size() >> 1):
			var a := _bodies[_pairs[k * 2]]
			var b := _bodies[_pairs[k * 2 + 1]]
			if not a.dirty and not b.dirty:
				continue # neither moved since this pair was last looked at: the answer is the same
			var touch := _touch(a, b)
			if touch == Touch.NONE:
				continue
			moved = true
			var approach_a := maxf(0.0, a.vx * _nx + a.vz * _nz)
			var approach_b := maxf(0.0, -(b.vx * _nx + b.vz * _nz))
			var weight_a := (approach_a + stiffness) / a.mass
			var weight_b := (approach_b + stiffness) / b.mass
			var share_a := weight_a / (weight_a + weight_b)
			var move_a := _pen * share_a
			var move_b := _pen - move_a
			a.step_x -= _nx * move_a
			a.step_z -= _nz * move_a
			b.step_x += _nx * move_b
			b.step_z += _nz * move_b
		if not moved:
			break
		for i: int in _count:
			var body := _bodies[i]
			body.dirty = body.step_x != 0.0 or body.step_z != 0.0
			body.x += body.step_x
			body.z += body.step_z
			body.total_x += body.step_x
			body.total_z += body.step_z
			body.step_x = 0.0
			body.step_z = 0.0


static func _apply() -> void:
	var limit := rules.max_correction
	for i: int in _count:
		var body := _bodies[i]
		if body.total_x == 0.0 and body.total_z == 0.0:
			continue
		var length_squared := body.total_x * body.total_x + body.total_z * body.total_z
		if length_squared >= 0.0000001:
			var scale := 1.0
			if length_squared > limit * limit:
				scale = limit / sqrt(length_squared)
			move_on_floor(body.unit, Vector3(body.total_x * scale, 0.0, body.total_z * scale))
			body.unit.locomotion.displaced = true
		# Where the unit really is now (a wall may have stopped it).
		var position := body.unit.global_position
		body.x = position.x
		body.z = position.z


## Moves a unit by a horizontal `motion` (metres) the way the ground goes: on a slope the motion is tilted into the
## plane of the floor (the same horizontal distance, uphill or downhill) so that the slope does not swallow it,
## and what a wall or a rock stops is slid along it. Against the world only: the engine does not collide units.
static func move_on_floor(unit: Unit, motion: Vector3) -> void:
	if unit.is_on_floor():
		var normal := unit.get_floor_normal()
		if normal.y > 0.2 and normal.y < 0.9999:
			motion.y = -(normal.x * motion.x + normal.z * motion.z) / normal.y
	var collision := unit.move_and_collide(motion)
	if collision != null:
		var rest := collision.get_remainder().slide(collision.get_normal())
		if rest.length_squared() > 0.000001:
			unit.move_and_collide(rest)


## Shield against shield, at the end of the round (after the units were moved apart): who meets whom at what speed.
static func _clashes() -> void:
	var now := CombatResolver.tick
	var gap_limit := rules.clash_gap
	for k: int in (_pairs.size() >> 1):
		var a := _bodies[_pairs[k * 2]]
		var b := _bodies[_pairs[k * 2 + 1]]
		if not a.has_shield or not b.has_shield or (a.army == b.army and not rules.allied_shields_solid):
			continue
		# Far from each other (the positions are those after the correction of the round): nothing to look at.
		var reach_sum := a.reach + b.reach + gap_limit
		var dx := b.x - a.x
		var dz := b.z - a.z
		if dx * dx + dz * dz > reach_sum * reach_sum:
			continue
		if a.shield_low > b.shield_high or b.shield_low > a.shield_high:
			continue
		var distance := _segment_distance(a, b)
		if distance > a.half_depth + b.half_depth + gap_limit:
			continue
		var key := (a.id << 20) | (b.id & 0xFFFFF)
		# A clash is the moment two shields MEET, not a state: the pair must have been apart for
		# `clash_rearm_ticks` first. Two guards that keep walking into each other (the solver and the shove hold
		# them at the contact) touch at every tick, so they clash once, not once per cooldown.
		var apart_for: int = now - int(_clash_touch.get(key, -1000000))
		_clash_touch[key] = now
		if apart_for <= rules.clash_rearm_ticks:
			continue
		# Face to face: a shield that only brushes the rim of another, or one that is carried sideways, is not a clash.
		if a.face_x * b.face_x + a.face_z * b.face_z > -rules.clash_facing:
			continue
		if _clash_until.get(key, -1) > now:
			continue
		# The closing speed is the one of the two bodies along the line between the shields: it is walking or
		# running into each other that makes a clash. Raising a guard next to somebody is not one.
		var closing := (a.vx - b.vx) * _nx + (a.vz - b.vz) * _nz
		if closing < rules.clash_min_speed:
			continue
		_clash_until[key] = now + rules.clash_cooldown_ticks
		_clash(a, b, closing)
	if _clash_touch.size() > 256:
		for key: int in _clash_touch.keys():
			if now - int(_clash_touch[key]) > rules.clash_rearm_ticks:
				_clash_touch.erase(key)
	if _clash_until.size() > 256:
		for key: int in _clash_until.keys():
			if _clash_until[key] <= now:
				_clash_until.erase(key)


static func _clash(a: Body, b: Body, closing: float) -> void:
	var total := (1.0 + rules.clash_restitution) * closing + rules.clash_base_push
	var mass := a.mass + b.mass
	var point := Vector3(_px, a.unit.global_position.y + a.unit.solid.position.y, _pz)
	var strength := clampf(closing / maxf(rules.clash_reference_speed, 0.1), 0.0, 2.0)
	a.unit.locomotion.add_shove(Vector2(-_nx, -_nz) * (total * b.mass / mass))
	b.unit.locomotion.add_shove(Vector2(_nx, _nz) * (total * a.mass / mass))
	var cost := rules.clash_stamina_base + rules.clash_stamina_per_speed * closing
	a.unit.combat.receive_clash(cost, strength)
	b.unit.combat.receive_clash(cost, strength)
	a.unit.shield_clashed.emit(b.unit, point, strength)
	b.unit.shield_clashed.emit(a.unit, point, strength)


# --- Geometry ----------------------------------------------------------------------------------------

## The deepest overlap of the pair, if any: fills `_pen`, and `_nx`, `_nz` (unit vector from `a` towards `b`).
static func _touch(a: Body, b: Body) -> Touch:
	var min_overlap := rules.min_vertical_overlap
	var shields := rules.allied_shields_solid or a.army != b.army
	var best := 0.0
	var touch := Touch.NONE
	var body_overlap := minf(a.y_high, b.y_high) - maxf(a.y_low, b.y_low) >= min_overlap
	var dx := b.x - a.x
	var dz := b.z - a.z
	var centres_squared := dx * dx + dz * dz
	var reach_sum := a.reach + b.reach + 0.001
	if not shields:
		reach_sum = a.radius + b.radius + 0.001
	if centres_squared > reach_sum * reach_sum:
		_pen = 0.0 # out of reach of each other (the reach of a body bounds everything solid on it)
		return Touch.NONE
	var distance := sqrt(centres_squared)
	var bx := 0.0
	var bz := 0.0
	if body_overlap:
		var pen := a.radius + b.radius - distance
		if pen > 0.0:
			best = pen
			touch = Touch.BODIES
			if distance > 0.00001:
				bx = dx / distance
				bz = dz / distance
			else:
				bx = 1.0 # exactly on top of each other: the lower unit id goes the way of -x
	if shields and a.has_shield and minf(a.shield_high, b.y_high) - maxf(a.shield_low, b.y_low) >= min_overlap \
			and _near(b.x - a.x - a.shield_x, b.z - a.z - a.shield_z, a.half_length + a.half_depth + b.radius):
		# The body of `b` against the shield of `a`.
		var from_x := a.x + a.shield_x
		var from_z := a.z + a.shield_z
		_closest_on_segment(b.x, b.z, from_x, from_z, a.tangent_x, a.tangent_z, a.half_length)
		var ex := b.x - _px
		var ez := b.z - _pz
		var d := sqrt(ex * ex + ez * ez)
		var pen := a.half_depth + b.radius - d
		if pen > best:
			best = pen
			touch = Touch.SHIELD_BODY
			if d > 0.00001:
				bx = ex / d
				bz = ez / d
			elif distance > 0.00001:
				bx = dx / distance
				bz = dz / distance
			else:
				bx = 1.0
	if shields and b.has_shield and minf(b.shield_high, a.y_high) - maxf(b.shield_low, a.y_low) >= min_overlap \
			and _near(a.x - b.x - b.shield_x, a.z - b.z - b.shield_z, b.half_length + b.half_depth + a.radius):
		var from_x := b.x + b.shield_x
		var from_z := b.z + b.shield_z
		_closest_on_segment(a.x, a.z, from_x, from_z, b.tangent_x, b.tangent_z, b.half_length)
		var ex := _px - a.x
		var ez := _pz - a.z
		var d := sqrt(ex * ex + ez * ez)
		var pen := b.half_depth + a.radius - d
		if pen > best:
			best = pen
			touch = Touch.BODY_SHIELD
			if d > 0.00001:
				bx = ex / d
				bz = ez / d
			elif distance > 0.00001:
				bx = dx / distance
				bz = dz / distance
			else:
				bx = 1.0
	if shields and a.has_shield and b.has_shield and minf(a.shield_high, b.shield_high) - maxf(a.shield_low, b.shield_low) >= min_overlap \
			and _near(b.x + b.shield_x - a.x - a.shield_x, b.z + b.shield_z - a.z - a.shield_z, a.half_length + b.half_length + a.half_depth + b.half_depth):
		var gap := _segment_distance(a, b)
		var pen := a.half_depth + b.half_depth - gap
		if pen > best:
			best = pen
			touch = Touch.SHIELDS
			bx = _nx
			bz = _nz
	_pen = best
	_nx = bx
	_nz = bz
	return touch


## True when the vector (x, z) is shorter than `limit` (plus a hair): a cheap test before the exact ones.
static func _near(x: float, z: float, limit: float) -> bool:
	var reach := limit + 0.001
	return x * x + z * z <= reach * reach


## Distance between the two shield segments (horizontal). Leaves in `_nx`, `_nz` the unit vector from the shield of
## `a` to the shield of `b` and in `_px`, `_pz` the middle of the closest points.
static func _segment_distance(a: Body, b: Body) -> float:
	var p1x := a.x + a.shield_x
	var p1z := a.z + a.shield_z
	var p2x := b.x + b.shield_x
	var p2z := b.z + b.shield_z
	var d1x := a.tangent_x * a.half_length
	var d1z := a.tangent_z * a.half_length
	var d2x := b.tangent_x * b.half_length
	var d2z := b.tangent_z * b.half_length
	# Closest points of the segments [p1 - d1, p1 + d1] and [p2 - d2, p2 + d2] (Ericson, Real-Time Collision Detection 5.1.9).
	var start1x := p1x - d1x
	var start1z := p1z - d1z
	var start2x := p2x - d2x
	var start2z := p2z - d2z
	var e1x := d1x * 2.0
	var e1z := d1z * 2.0
	var e2x := d2x * 2.0
	var e2z := d2z * 2.0
	var rx := start1x - start2x
	var rz := start1z - start2z
	var aa := e1x * e1x + e1z * e1z
	var ee := e2x * e2x + e2z * e2z
	var ff := e2x * rx + e2z * rz
	var s := 0.0
	var t := 0.0
	if aa > 0.0000001 and ee > 0.0000001:
		var cc := e1x * rx + e1z * rz
		var bb := e1x * e2x + e1z * e2z
		var denominator := aa * ee - bb * bb
		if denominator > 0.0000001:
			s = clampf((bb * ff - cc * ee) / denominator, 0.0, 1.0)
		t = (bb * s + ff) / ee
		if t < 0.0:
			t = 0.0
			s = clampf(-cc / aa, 0.0, 1.0)
		elif t > 1.0:
			t = 1.0
			s = clampf((bb - cc) / aa, 0.0, 1.0)
	var c1x := start1x + e1x * s
	var c1z := start1z + e1z * s
	var c2x := start2x + e2x * t
	var c2z := start2z + e2z * t
	var gx := c2x - c1x
	var gz := c2z - c1z
	var gap := sqrt(gx * gx + gz * gz)
	if gap > 0.00001:
		_nx = gx / gap
		_nz = gz / gap
	else:
		# The segments cross: the way from the shield of `a` to the shield of `b` is the way between their centres,
		# and failing that the way between the bodies.
		var cx := p2x - p1x
		var cz := p2z - p1z
		var centre := sqrt(cx * cx + cz * cz)
		if centre < 0.00001:
			cx = b.x - a.x
			cz = b.z - a.z
			centre = sqrt(cx * cx + cz * cz)
		if centre > 0.00001:
			_nx = cx / centre
			_nz = cz / centre
		else:
			_nx = 1.0
			_nz = 0.0
	_px = (c1x + c2x) * 0.5
	_pz = (c1z + c2z) * 0.5
	return gap


## Closest point (`_px`, `_pz`) of the segment (centre `from`, half length `half` along the unit vector `t`) to a point.
static func _closest_on_segment(px: float, pz: float, from_x: float, from_z: float, tx: float, tz: float, half: float) -> void:
	var along := clampf((px - from_x) * tx + (pz - from_z) * tz, -half, half)
	_px = from_x + tx * along
	_pz = from_z + tz * along
