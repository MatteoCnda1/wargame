class_name MeleeSweep
extends RefCounted
## Melee detection of the simulation (docs/TECH.md 5.10): the baked blade of every unit that is in the ACTIVE phase of a blow is
## swept, once per round and after every unit has ticked, against the hit volumes (HitVolumes) and the solid shield (UnitSolid)
## of the units near it. No skeleton, no AnimationTree, no physics area of a bone and no level of detail is read: the result is
## the same at animation level 0, 1, 2, with a greybox or with no visual at all.
##
## What it does for one attacker, from the BakedBlow of its weapon (`WeaponData.baked_blows`):
##  1. the blade of sub-step `j` of this tick is the baked one (guard and tip put where the `.tres` of the weapon says: grip length
##     and blade length), carried by the place the attacker had between the start of its tick and its end (`Unit.tick_start_transform`
##     to its transform now): the swept blade follows the attacker's step;
##  2. the targets are the units whose cell of a grid of the round touches the box the blade swept this tick. The grid is built
##     once per round and only when somebody is ACTIVE, so a battle where nobody strikes pays nothing, and a blow looks at the
##     units around it, never at every unit;
##  3. in the frame of each target, at every sub-step in order, the blade segment is tested against the capsules of the hit volumes
##     (radius + `blade_contact_radius`) and against the thin disc of the shield. The first sub-step with a contact decides. At
##     that sub-step a contact with the shield wins over the body (the blade is stopped there: it never reaches what is behind the
##     disc); among the capsules the one touched nearest the tip wins, then the lower zone;
##  4. the contact is classified from the motion of the blade in that sub-step: a thrust (the blade moves along its own axis and
##     touches with its last part), a flat (the blade moves across its thickness) or a cut;
##  5. scenery (walls, trunks) between the attacker's shoulders and the point cancels the blow, as before.
## The blows found are queued in CombatResolver, which applies them in a stable order.

## Cell of the grid of units (m): a little more than the body radius plus half the reach of a blow.
const CELL: float = 2.0
const _TABLE_SIZE: int = 1024
const _NO_UNIT: int = -1
## Margin (m, in the plane of the ground) round the box swept by a blade in which a target is considered: the arm of the target
## reaches out of its position and so does its weapon arm when it strikes.
const _TARGET_MARGIN: float = 1.2

## Hits found by the last `detect()` (tests read it), and the attackers swept.
static var hits_found: int = 0
static var attackers_swept: int = 0
## Targets whose volumes were tested since the start (tests: a blow looks at the units around it, not at every unit).
static var targets_tested: int = 0
## Blows that could not be swept for lack of baked data (one error per weapon).
static var missing_bake: int = 0
## Microseconds spent in `detect()` while `Unit.profiling` is on (benches).
static var profile_usec: int = 0

static var _table: PackedInt32Array = PackedInt32Array()
static var _next: PackedInt32Array = PackedInt32Array()
static var _stamp: PackedInt32Array = PackedInt32Array()
static var _stamp_id: int = 0
static var _grid_units: Array[Unit] = []
static var _grid_built: bool = false
static var _warned: Dictionary = {}
static var _guards: PackedVector3Array = PackedVector3Array()
static var _tips: PackedVector3Array = PackedVector3Array()
static var _frame: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
static var _anchor: Vector3 = Vector3.ZERO
static var _seg_s: float = 0.0
static var _seg_t: float = 0.0
## Result of the contact test of one target: [sub-step index, zone, point (target frame), blade parameter, shield (bool)].
static var _contact_step: int = -1
static var _contact_zone: int = 0
static var _contact_point: Vector3 = Vector3.ZERO
static var _contact_u: float = 0.0
static var _contact_shield: bool = false
static var _scenery_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()


## Sweeps the blades of the round. Called by CombatResolver.end_tick() before it applies what was queued.
static func detect() -> void:
	hits_found = 0
	attackers_swept = 0
	var attackers := UnitThreats.attackers
	var any := false
	for attacker: Unit in attackers:
		if attacker.combat.state == Unit.CombatState.ACTIVE:
			any = true
			break
	if not any:
		return
	var started_usec := Time.get_ticks_usec() if Unit.profiling else 0
	_grid_built = false
	for attacker: Unit in attackers:
		if attacker.combat.state == Unit.CombatState.ACTIVE and is_instance_valid(attacker) and attacker.is_inside_tree():
			_sweep_attacker(attacker)
	if Unit.profiling:
		profile_usec += Time.get_ticks_usec() - started_usec


static func _sweep_attacker(attacker: Unit) -> void:
	var weapon := attacker.equipment.weapon
	if weapon == null:
		return
	var combat := attacker.combat
	var bake := weapon.baked_blows
	var blow: BakedBlow = bake.blow(combat.attack_kind, combat.combo_index) if bake != null else null
	var step := combat.state_ticks
	if blow == null or step >= blow.active_ticks:
		if blow == null and not _warned.has(weapon):
			_warned[weapon] = true
			missing_bake += 1
			if Unit.report_setup_errors:
				push_error("MeleeSweep: the weapon '%s' has no baked blow for kind %d, combo %d (tools/bake_blades.gd): it can hit nothing." % [weapon.display_name, combat.attack_kind, combat.combo_index])
		return
	attackers_swept += 1
	var samples := blow.samples_per_tick
	var first := 0 if step == 0 else 1
	var count := samples + 1 - first
	_guards.resize(count)
	_tips.resize(count)
	# Everything is worked out relative to where the attacker stands: far from the origin of the world a float has a precision of a
	# tenth of a millimetre, and a graze that is decided at that scale would depend on where in the world the duel happens.
	var now := attacker.global_transform
	_anchor = now.origin
	var start := Transform3D(attacker.tick_start_transform.basis, attacker.tick_start_transform.origin - _anchor)
	now = Transform3D(now.basis, Vector3.ZERO)
	var reach_guard := weapon.grip_length
	var reach_tip := weapon.grip_length + weapon.blade_length
	var low := Vector3(INF, INF, INF)
	var high := Vector3(-INF, -INF, -INF)
	for n: int in count:
		var j := first + n
		var i := step * samples + j
		var place := start.interpolate_with(now, float(j) / float(samples))
		var origin := blow.grip[i]
		var axis := blow.axis[i]
		var guard := place * (origin + axis * reach_guard)
		var tip := place * (origin + axis * reach_tip)
		_guards[n] = guard
		_tips[n] = tip
		low = low.min(guard.min(tip))
		high = high.max(guard.max(tip))
	var margin := weapon.blade_contact_radius
	low -= Vector3(margin, margin, margin)
	high += Vector3(margin, margin, margin)
	if not _grid_built:
		_build_grid()
	low += _anchor
	high += _anchor
	var cell_low_x := floori((low.x - _TARGET_MARGIN) / CELL)
	var cell_high_x := floori((high.x + _TARGET_MARGIN) / CELL)
	var cell_low_z := floori((low.z - _TARGET_MARGIN) / CELL)
	var cell_high_z := floori((high.z + _TARGET_MARGIN) / CELL)
	_stamp_id += 1
	if _stamp_id > 1000000000:
		_stamp.fill(0)
		_stamp_id = 1
	var found: Array[Unit] = []
	for cx: int in range(cell_low_x, cell_high_x + 1):
		for cz: int in range(cell_low_z, cell_high_z + 1):
			var index: int = _table[_cell_hash(cx, cz)]
			while index != _NO_UNIT:
				if _stamp[index] != _stamp_id:
					_stamp[index] = _stamp_id
					var target := _grid_units[index]
					if target != attacker:
						found.append(target)
				index = _next[index]
	for target: Unit in found:
		if combat.has_hit(target.get_instance_id()):
			continue
		_test_target(attacker, target, blow, weapon, step, first, count, low, high)


static func _test_target(attacker: Unit, target: Unit, blow: BakedBlow, weapon: WeaponData, step: int, first: int, count: int, low: Vector3, high: Vector3) -> void:
	targets_tested += 1
	var frame := Transform3D(target.global_transform.basis, target.global_position - _anchor)
	var inverse := frame.affine_inverse()
	var volumes := HitVolumes.volumes_of(target)
	var radius_extra := weapon.blade_contact_radius
	# The box of the volumes of the target (its own frame): a blade that never comes near it is dismissed without a test per volume.
	var box_low := Vector3(INF, INF, INF)
	var box_high := Vector3(-INF, -INF, -INF)
	for volume: Array in volumes:
		var a: Vector3 = volume[1]
		var b: Vector3 = volume[2]
		var r: float = volume[3] + radius_extra
		box_low = box_low.min(a.min(b) - Vector3(r, r, r))
		box_high = box_high.max(a.max(b) + Vector3(r, r, r))
	var solid := target.solid
	# A shield in guard stops a blade once it has been raised (ShieldData.raise_ticks: the rule of the guard has not changed); a carried
	# one only when its data says it is a solid for blades too.
	var shield := solid.has_shield and (_guard_is_up(target) or target.equipment.shield.stops_blade_when_carried)
	if shield:
		ProjectileSystem.shield_frame(solid, _frame)
		var reach := maxf(solid.half_width, solid.half_height) + radius_extra
		box_low = box_low.min(_frame[0] - Vector3(reach, reach, reach))
		box_high = box_high.max(_frame[0] + Vector3(reach, reach, reach))
	var local_guards := PackedVector3Array()
	var local_tips := PackedVector3Array()
	local_guards.resize(count)
	local_tips.resize(count)
	var near := false
	for n: int in count:
		var guard: Vector3 = inverse * _guards[n]
		var tip: Vector3 = inverse * _tips[n]
		local_guards[n] = guard
		local_tips[n] = tip
		var seg_low := guard.min(tip)
		var seg_high := guard.max(tip)
		if seg_high.x >= box_low.x and seg_low.x <= box_high.x and seg_high.y >= box_low.y and seg_low.y <= box_high.y \
				and seg_high.z >= box_low.z and seg_low.z <= box_high.z:
			near = true
	if not near:
		return
	_contact_step = -1
	for n: int in count:
		if _contact_in_step(local_guards[n], local_tips[n], volumes, shield, solid, radius_extra):
			_contact_step = n
			break
	if _contact_step < 0:
		return
	var combat := attacker.combat
	var samples := blow.samples_per_tick
	var j := first + _contact_step
	var i := step * samples + j
	# The motion of the blade in the unit frame of the attacker: over the sub-step for the class of the contact, over the tick for the
	# direction of the blow.
	var reach_tip := weapon.grip_length + weapon.blade_length
	var previous := maxi(i - 1, 0) # at the very first sample the blade has not moved yet: the motion of the next sub-step tells where it goes
	var motion_step := _tip_at(blow, previous + 1, reach_tip) - _tip_at(blow, previous, reach_tip)
	var motion_tick := _tip_at(blow, step * samples + samples, reach_tip) - _tip_at(blow, step * samples, reach_tip)
	var thrust := false
	var flat := false
	if not _contact_shield and motion_step.length_squared() > 0.0000001:
		var heading := motion_step.normalized()
		var axis := blow.axis[i]
		var across := blow.edge[i]
		var thickness := axis.cross(across).normalized()
		if absf(heading.dot(axis)) >= weapon.thrust_axis_ratio and heading.dot(axis) > 0.0 and _contact_u >= 1.0 - weapon.thrust_tip_fraction:
			thrust = true
		elif absf(heading.dot(thickness)) >= weapon.flat_motion_ratio:
			flat = true
	var world_point: Vector3 = _anchor + frame * _contact_point
	if _scenery_between(attacker, world_point):
		return # the blade went through a wall or a trunk to get there: no blow; the target stays hittable
	var direction := (attacker.global_transform.basis * motion_tick).normalized()
	if direction.length_squared() < 0.5:
		direction = (target.global_position - attacker.global_position).normalized()
	var hit := CombatResolver.PendingHit.new()
	hit.attacker = attacker
	hit.target = target
	hit.zone = Unit.Zone.ARMS if _contact_shield else _contact_zone
	hit.point = world_point
	hit.direction = direction
	hit.kind = combat.attack_kind
	hit.combo = combat.combo_index
	hit.weapon = weapon
	hit.shield_stop = 1 if _contact_shield else 0
	hit.thrust = thrust
	hit.flat = flat
	combat.mark_hit(target.get_instance_id())
	if target.combat.state != Unit.CombatState.DEAD:
		hits_found += 1
		CombatResolver.queue_hit(hit)


static func _guard_is_up(target: Unit) -> bool:
	var combat := target.combat
	if combat.state == Unit.CombatState.BLOCK_IMPACT:
		return true
	return combat.state == Unit.CombatState.BLOCKING and combat.state_ticks >= target.equipment.shield.raise_ticks


static func _tip_at(blow: BakedBlow, index: int, reach_tip: float) -> Vector3:
	return blow.grip[index] + blow.axis[index] * reach_tip


## Whether the blade `guard`-`tip` (the frame of the target) touches the shield or a volume; fills the `_contact_*` of the sub-step.
## The shield wins over the body at the same sub-step; among the volumes the contact nearest the tip, then the lower zone.
static func _contact_in_step(guard: Vector3, tip: Vector3, volumes: Array, shield: bool, solid: UnitSolid, extra: float) -> bool:
	if shield:
		var u := _shield_contact(guard, tip, solid, extra)
		if u >= 0.0:
			_contact_shield = true
			_contact_u = u
			_contact_zone = Unit.Zone.ARMS
			_contact_point = guard.lerp(tip, u)
			return true
	var best_u := -1.0
	var best_zone := 99
	for volume: Array in volumes:
		var r: float = volume[3] + extra
		var squared := _segment_distance_squared(guard, tip, volume[1], volume[2])
		if squared > r * r:
			continue
		var zone: int = volume[0]
		if _seg_s > best_u + 0.000001 or (absf(_seg_s - best_u) <= 0.000001 and zone < best_zone):
			best_u = _seg_s
			best_zone = zone
			var on_blade := guard.lerp(tip, _seg_s)
			var on_axis: Vector3 = (volume[1] as Vector3).lerp(volume[2], _seg_t)
			var outward := on_blade - on_axis
			var distance := outward.length()
			_contact_point = on_axis + outward / distance * minf(distance, volume[3]) if distance > 0.00001 else on_blade
	if best_zone == 99:
		return false
	_contact_shield = false
	_contact_u = best_u
	_contact_zone = best_zone
	return true


## The parameter (0 guard, 1 tip) of the first point of the blade inside the shield (a slab the thickness of the shield, plus the
## contact radius, whose face is an ellipse of its width and height), or -1.
static func _shield_contact(guard: Vector3, tip: Vector3, solid: UnitSolid, extra: float) -> float:
	var centre: Vector3 = _frame[0]
	var tangent: Vector3 = _frame[1]
	var up: Vector3 = _frame[2]
	var normal: Vector3 = _frame[3]
	var a := guard - centre
	var d := tip - guard
	var half := solid.stance.thickness * 0.5 + extra
	var na := a.dot(normal)
	var nd := d.dot(normal)
	var lo := 0.0
	var hi := 1.0
	if absf(nd) < 0.0000001:
		if absf(na) > half:
			return -1.0
	else:
		var t1 := (-half - na) / nd
		var t2 := (half - na) / nd
		lo = maxf(lo, minf(t1, t2))
		hi = minf(hi, maxf(t1, t2))
		if lo > hi:
			return -1.0
	var wx := 1.0 / (solid.half_width + extra)
	var wy := 1.0 / (solid.half_height + extra)
	var x0 := a.dot(tangent) * wx
	var y0 := a.dot(up) * wy
	var xd := d.dot(tangent) * wx
	var yd := d.dot(up) * wy
	var along := xd * xd + yd * yd
	var at := lo
	if along > 0.0000001:
		at = clampf(-(x0 * xd + y0 * yd) / along, lo, hi)
	var x := x0 + xd * at
	var y := y0 + yd * at
	return at if x * x + y * y <= 1.0 else -1.0


## Squared distance between the segments p1-q1 and p2-q2; the parameters of the closest points are left in `_seg_s` and `_seg_t`.
static func _segment_distance_squared(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 0.000001 and e <= 0.000001:
		pass
	elif a <= 0.000001:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 0.000001:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var denominator := a * e - b * b
			if denominator > 0.000001:
				s = clampf((b * f - c * e) / denominator, 0.0, 1.0)
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	_seg_s = s
	_seg_t = t
	return (p1 + d1 * s).distance_squared_to(p2 + d2 * t)


## True when scenery lies between the attacker's shoulders and the point the blade touched.
static func _scenery_between(attacker: Unit, point: Vector3) -> bool:
	var rules := attacker.combat.rules
	if rules.scenery_mask == 0:
		return false
	var space := attacker.get_world_3d().direct_space_state
	var from := attacker.global_position + Vector3.UP * rules.scenery_ray_height
	var back := from - point
	var length := back.length()
	_scenery_query.collide_with_areas = false
	_scenery_query.collide_with_bodies = true
	_scenery_query.from = from
	# Stops a little before the point (DamageRules.scenery_ray_margin); a point closer than that is not blocked.
	_scenery_query.to = point + back * (minf(rules.scenery_ray_margin, length) / length) if length > 0.0001 else point
	_scenery_query.collision_mask = rules.scenery_mask
	return not space.intersect_ray(_scenery_query).is_empty()


# --- Grid of the units of the round ---------------------------------------------------------------------

static func _build_grid() -> void:
	_grid_built = true
	if _table.size() != _TABLE_SIZE:
		_table.resize(_TABLE_SIZE)
	_table.fill(_NO_UNIT)
	_grid_units.clear()
	for unit: Unit in UnitContacts.units():
		if not is_instance_valid(unit) or not unit.is_inside_tree() or unit.combat.state == Unit.CombatState.DEAD:
			continue
		_grid_units.append(unit)
	var total := _grid_units.size()
	if _next.size() < total:
		_next.resize(total + 64)
	if _stamp.size() < total:
		_stamp.resize(total + 64)
	for index: int in total:
		var at := _grid_units[index].global_position
		var cell := _cell_hash(floori(at.x / CELL), floori(at.z / CELL))
		_next[index] = _table[cell]
		_table[cell] = index


static func _cell_hash(cx: int, cz: int) -> int:
	return ((cx * 73856093) ^ (cz * 19349663)) & (_TABLE_SIZE - 1)
