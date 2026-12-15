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
##  2. the targets are the units whose cell of the grid of the contact solver (`UnitContacts.nearby`, gathered at the last round: no grid
##     of its own, no pass over every unit) touches the box the blade swept this tick, then those whose place is in that box widened by
##     a margin; nobody ACTIVE means nothing is looked at, and a blow looks at the units around it, never at every unit;
##  3. in the frame of each target, at every sub-step in order, the blade segment is tested against the capsules of the hit volumes
##     (radius + `blade_contact_radius`) and against the thin disc of the shield. The first sub-step with a contact decides. At
##     that sub-step a contact with the shield wins over the body (the blade is stopped there: it never reaches what is behind the
##     disc); among the capsules the one touched nearest the tip wins, then the lower zone;
##  4. the contact is classified from the motion of the blade in that sub-step: a thrust (the blade moves along its own axis and
##     touches with its last part), a flat (the blade moves across its thickness) or a cut;
##  5. scenery (walls, trunks) between the attacker's shoulders and the point cancels the blow, as before.
## The blows found are queued in CombatResolver, which applies them in a stable order.

## Margin (m, in the plane of the ground) round the box swept by a blade in which a target is considered: the arm of the target
## reaches out of its position and so does its weapon arm when it strikes.
const _TARGET_MARGIN: float = 1.2

## What a blade met in the sweep of one blow: shield (0), blade (1) or body (2), at sub-step `n`, at `u` along the blade. The blow stops at the
## first of them (docs/TECH.md 5.11).
class Candidate extends RefCounted:
	var n: int = 0
	var kind: int = 0
	var u: float = 0.0
	var target: Unit
	var hit: CombatResolver.PendingHit
	var contact: BladeContact

const KIND_SHIELD: int = 0
const KIND_BLADE: int = 1
const KIND_BODY: int = 2

## Hits found by the last `detect()` (tests read it), and the attackers swept.
static var hits_found: int = 0
static var attackers_swept: int = 0
## Targets whose volumes were tested since the start (tests: a blow looks at the units around it, not at every unit).
static var targets_tested: int = 0
## Blades swept since the start (the bench divides it by its ticks).
static var swept_total: int = 0
## Blows that could not be swept for lack of baked data (one error per weapon).
static var missing_bake: int = 0
## Microseconds spent in `detect()` while `Unit.profiling` is on (benches).
static var profile_usec: int = 0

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
## Blade-on-blade contacts found by the last `detect()` (docs/TECH.md 5.11); tests read it.
static var blade_contacts: Array[BladeContact] = []
static var _target_guards: PackedVector3Array = PackedVector3Array()
static var _target_tips: PackedVector3Array = PackedVector3Array()
static var _candidates: Array[Candidate] = []
static var _parry_rules: ParryRules
static var _scenery_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()


## Sweeps the blades of the round. Called by CombatResolver.end_tick() before it applies what was queued.
static func detect() -> void:
	hits_found = 0
	attackers_swept = 0
	blade_contacts.clear()
	var attackers := UnitThreats.attackers
	var any := false
	for attacker: Unit in attackers:
		if attacker.combat.state == Unit.CombatState.ACTIVE:
			any = true
			break
	if not any:
		return
	var started_usec := Time.get_ticks_usec() if Unit.profiling else 0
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
	if combat.blow_spent:
		return # the blow met something and is over: it goes through nothing (docs/TECH.md 5.11)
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
	swept_total += 1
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
	low += _anchor
	high += _anchor
	# The targets: the units of the cells round the box of the blade (the grid the contact solver gathered at the last round, one tick of
	# movement old, which the margin covers), then the exact place of each against that box.
	var found: Array[Unit] = []
	UnitContacts.nearby(Vector2(low.x - _TARGET_MARGIN, low.z - _TARGET_MARGIN), Vector2(high.x + _TARGET_MARGIN, high.z + _TARGET_MARGIN), found)
	_candidates.clear()
	var near_low := Vector2(low.x - _TARGET_MARGIN, low.z - _TARGET_MARGIN)
	var near_high := Vector2(high.x + _TARGET_MARGIN, high.z + _TARGET_MARGIN)
	for target: Unit in found:
		if target == attacker or target.combat.state == Unit.CombatState.DEAD or combat.has_hit(target.get_instance_id()):
			continue
		# The cells of the grid reach farther than the blade does: a target whose place is out of the box of the blade, widened by what the
		# volumes of a body and the shield reach from it, is dismissed before its volumes are even worked out.
		var at := target.global_position
		if at.x < near_low.x or at.x > near_high.x or at.z < near_low.y or at.z > near_high.y:
			continue
		_test_blades(attacker, target, weapon, blow, step, first, count)
		_test_target(attacker, target, blow, weapon, step, first, count, low, high)
	if not _candidates.is_empty():
		_resolve_candidates(attacker)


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
	var candidate := Candidate.new()
	candidate.n = _contact_step
	candidate.kind = KIND_SHIELD if _contact_shield else KIND_BODY
	candidate.u = _contact_u
	candidate.target = target
	candidate.hit = hit
	_candidates.append(candidate)


## The blow stops at the first thing its blade meets: the candidates are put in the order of the blade (sub-step, then shield before blade before
## body, then the point nearest the tip, then the unit id) and only the first counts. A parry that is carried away lets the blow go on, weaker.
static func _resolve_candidates(attacker: Unit) -> void:
	_candidates.sort_custom(_candidate_before)
	var combat := attacker.combat
	for candidate: Candidate in _candidates:
		var target := candidate.target
		if candidate.kind == KIND_BLADE:
			var contact := candidate.contact
			combat.mark_clash(target.get_instance_id())
			target.combat.mark_clash(attacker.get_instance_id())
			var hit := CombatResolver.PendingHit.new()
			hit.attacker = attacker
			hit.target = target
			hit.clash = contact
			hit.point = contact.point
			CombatResolver.queue_hit(hit)
			blade_contacts.append(contact)
			if contact.outcome == ParryJudge.Outcome.OVERPOWER:
				combat.blow_mult *= _rules().overpower_damage_mult # the blow goes on with what the parry left it, in this tick and the next ones
				continue
			combat.blow_spent = true
			return
		candidate.hit.force_mult = combat.blow_mult
		combat.mark_hit(target.get_instance_id())
		combat.blow_spent = true
		if target.combat.state != Unit.CombatState.DEAD:
			hits_found += 1
			CombatResolver.queue_hit(candidate.hit)
		return


static func _candidate_before(a: Candidate, b: Candidate) -> bool:
	if a.n != b.n:
		return a.n < b.n
	if a.kind != b.kind:
		return a.kind < b.kind
	if absf(a.u - b.u) > 0.000001:
		return a.u > b.u
	return a.target.unit_id < b.target.unit_id


static func _rules() -> ParryRules:
	if _parry_rules == null:
		_parry_rules = load("res://game/data/combat/parry_rules.tres") as ParryRules
	return _parry_rules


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


# --- Blade against blade (docs/TECH.md 5.11) -----------------------------------------------------------------------------------------

## Whether `target` has a blade that stops another one now, and where its segments are at sub-step `j` of the tick: fills `_target_guards` and
## `_target_tips` (relative to `_anchor`, one pair per segment, in the order of `WeaponData.parry_segments`). A unit in the active phase of a
## blow has the blade of that blow; a unit in guard (raised) the baked guard of its weapon. A unit that winds up, recovers, or rests has none:
## it is open (the counter-time of the fencers), and nothing about its weapon is baked outside these two cases.
static func _target_blade_origin(target: Unit, attacker: Unit, j: int, out: Array) -> bool:
	var weapon := target.equipment.weapon
	if weapon == null or weapon.parry_segments.is_empty() or weapon.baked_blows == null:
		return false
	var combat := target.combat
	var grip: Vector3
	var axis: Vector3
	match combat.state:
		Unit.CombatState.ACTIVE:
			# Two blows that cross are found once, by the sweep of the unit with the smaller id.
			if target.unit_id < attacker.unit_id:
				return false
			var blow := weapon.baked_blows.blow(combat.attack_kind, combat.combo_index)
			if blow == null or combat.state_ticks >= blow.active_ticks:
				return false
			var i := combat.state_ticks * blow.samples_per_tick + j
			grip = blow.grip[i]
			axis = blow.axis[i]
		Unit.CombatState.BLOCKING, Unit.CombatState.BLOCK_IMPACT:
			if combat.state == Unit.CombatState.BLOCKING and combat.state_ticks < weapon.parry_raise_ticks:
				return false
			# Only a guard made with the weapon alone puts a blade in the way (the pose of the .tres: no clip draws it). With a shield up the shield is
			# the guard, and the sword hangs where the animation holds it: it parries nothing.
			if target.equipment.shield != null:
				return false
			grip = weapon.parry_grip
			axis = weapon.parry_axis.normalized()
		_:
			return false
	out.append(grip)
	out.append(axis)
	return true


static func _test_blades(attacker: Unit, target: Unit, weapon: WeaponData, blow: BakedBlow, step: int, first: int, count: int) -> void:
	var target_weapon := target.equipment.weapon
	if weapon.parry_segments.is_empty() or target_weapon == null or target_weapon.parry_segments.is_empty():
		return
	var state := target.combat.state
	if state != Unit.CombatState.ACTIVE and state != Unit.CombatState.BLOCKING and state != Unit.CombatState.BLOCK_IMPACT:
		return
	_rules()
	if attacker.combat.blade_ignore_id == target.get_instance_id():
		return # this blow was freed from that blade (a won force, a disengagement: docs/TECH.md 5.11)
	if attacker.combat.has_clashed(target.get_instance_id()):
		return # already met in this swing: a parry that was carried away is not met again
	var samples := blow.samples_per_tick
	var start := Transform3D(target.tick_start_transform.basis, target.tick_start_transform.origin - _anchor)
	var now := Transform3D(target.global_transform.basis, target.global_position - _anchor)
	var strike := weapon.parry_segments[0]
	var ends: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	for n: int in count:
		var j := first + n
		for k: int in target_weapon.parry_segments.size():
			var segment := target_weapon.parry_segments[k]
			if not _segment_ends(target, attacker, j, segment, start, now, samples, ends):
				return # this unit has no blade that stops another one (it is not guarding, not striking)
			var reach := weapon.blade_contact_radius + segment.radius
			if _segment_distance_squared(_guards[n], _tips[n], ends[0], ends[1]) > reach * reach:
				continue
			# The places on the blades are rounded to a centimetre of a metre of blade: what a contact does (a lever, a stamina cost) must not depend on
			# the millionth of a metre by which the same fight, started elsewhere in the world, would differ.
			var u_a := snappedf(_seg_s, 0.01)
			var u_t := snappedf(_seg_t, 0.01)
			var a_dir := (_tips[n] - _guards[n]).normalized()
			var t_dir := (ends[1] - ends[0]).normalized()
			var sine := a_dir.cross(t_dir).length()
			if sine < _parry_rules.glance_sin:
				continue # the blades slide along each other
			var point_a := _guards[n].lerp(_tips[n], u_a)
			var point_t := ends[0].lerp(ends[1], u_t)
			# Speed of one contact point against the other over one sub-step (the one before, or the one after at the very first).
			var other := n - 1 if n > 0 else (n + 1 if n + 1 < count else n)
			var speed := 0.0
			if other != n:
				var ends_other: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
				if _segment_ends(target, attacker, first + other, segment, start, now, samples, ends_other):
					var a_other := _guards[other].lerp(_tips[other], u_a)
					var t_other := ends_other[0].lerp(ends_other[1], u_t)
					speed = snappedf(((point_a - a_other) - (point_t - t_other)).length() * float(samples) / Unit.TICK_DELTA, 0.1)
			if speed < _parry_rules.min_relative_speed:
				continue
			var contact := BladeContact.new()
			contact.attacker = attacker
			contact.target = target
			contact.sub_step = j
			contact.u_attacker = u_a
			contact.u_target = u_t
			contact.part_attacker = strike.part_at(u_a)
			contact.part_target = segment.part_at(u_t)
			contact.lever_attacker = strike.lever_at(u_a)
			contact.lever_target = segment.lever_at(u_t)
			contact.sin_angle = sine
			contact.relative_speed = speed
			contact.point = _anchor + point_a.lerp(point_t, 0.5)
			contact.segment = k
			contact.crossing = state == Unit.CombatState.ACTIVE
			ParryJudge.fill(contact, _parry_rules)
			contact.outcome = ParryJudge.outcome(contact, _parry_rules)
			var candidate := Candidate.new()
			candidate.n = n
			candidate.kind = KIND_BLADE
			candidate.u = u_a
			candidate.target = target
			candidate.contact = contact
			_candidates.append(candidate)
			return


## The ends (relative to `_anchor`) of `segment` of the weapon of `target` at sub-step `j`, carried by the place the target had between the
## start of its tick and its end. False when the target has no blade that stops another one.
static func _segment_ends(target: Unit, attacker: Unit, j: int, segment: ParrySegment, start: Transform3D, now: Transform3D, samples: int, out: Array[Vector3]) -> bool:
	var origin: Array = []
	if not _target_blade_origin(target, attacker, j, origin):
		return false
	var place := start.interpolate_with(now, float(j) / float(samples))
	var grip: Vector3 = origin[0]
	var axis: Vector3 = origin[1]
	out[0] = place * (grip + axis * segment.from_distance)
	out[1] = place * (grip + axis * segment.to_distance)
	return true
