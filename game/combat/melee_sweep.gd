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
## first of them (docs/TECH.md 5.13).
class Candidate extends RefCounted:
	var n: int = 0
	var kind: int = 0
	var u: float = 0.0
	var target: Unit
	var hit: CombatResolver.PendingHit
	var contact: BladeContact
	## A meeting of two blows that cross, decided for the pair once (`_cross_pairs`): `cross_ends` says whether this blow ends there or goes on.
	var is_cross: bool = false
	var cross_ends: bool = true
	## A blade of an ally: the blow stops on it, nothing binds and nobody pays.
	var ally: bool = false


## The candidates of one blow, kept until every blow of the round has been looked at (the blows that cross are decided between the two passes).
class Sweep extends RefCounted:
	var attacker: Unit
	var candidates: Array[Candidate] = []


## A place where two blows that are in their active phase meet, as found once for the pair (docs/TECH.md 5.13), in the roles of `lo` (the smaller
## `unit_id`) and `hi`: where on each blade, how they meet, when.
class CrossHit extends RefCounted:
	var lo: Unit
	var hi: Unit
	var n: int = 0
	var u_lo: float = 0.0
	var u_hi: float = 0.0
	var segment_lo: int = 0
	var segment_hi: int = 0
	var sin_angle: float = 0.0
	var relative_speed: float = 0.0
	var point: Vector3 = Vector3.ZERO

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
## Blade-on-blade contacts found by the last `detect()` (docs/TECH.md 5.13); tests read it.
static var blade_contacts: Array[BladeContact] = []
static var _target_guards: PackedVector3Array = PackedVector3Array()
static var _target_tips: PackedVector3Array = PackedVector3Array()
static var _candidates: Array[Candidate] = []
static var _sweeps: Array[Sweep] = []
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
	# 1. What every live blow meets (bodies, shields, blades held in guard); nothing is decided yet.
	_sweeps.clear()
	for attacker: Unit in attackers:
		if attacker.combat.state == Unit.CombatState.ACTIVE and is_instance_valid(attacker) and attacker.is_inside_tree():
			_collect(attacker)
	# 2. The blows that cross, once per pair, the same whichever of the two is looked at first (docs/TECH.md 5.13).
	_cross_pairs(attackers)
	# 3. Each blow stops at the first thing it met.
	_sweeps.sort_custom(_sweep_before)
	for sweep: Sweep in _sweeps:
		_resolve_candidates(sweep.attacker, sweep.candidates)
	if Unit.profiling:
		profile_usec += Time.get_ticks_usec() - started_usec


static func _sweep_before(a: Sweep, b: Sweep) -> bool:
	return _unit_before(a.attacker, b.attacker)


## The order of the units that nothing else decides (the same pair is always seen in the same roles): `unit_id`, then the instance (only
## units that share an id, which a setup that is valid never has).
static func _unit_before(a: Unit, b: Unit) -> bool:
	if a.unit_id != b.unit_id:
		return a.unit_id < b.unit_id
	return a.get_instance_id() < b.get_instance_id()


static func _collect(attacker: Unit) -> void:
	var weapon := attacker.equipment.weapon
	if weapon == null:
		return
	var combat := attacker.combat
	if combat.blow_spent:
		return # the blow met something and is over: it goes through nothing (docs/TECH.md 5.13)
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
	var fresh: Array[Candidate] = []
	_candidates = fresh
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
		var sweep := Sweep.new()
		sweep.attacker = attacker
		sweep.candidates = _candidates
		_sweeps.append(sweep)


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
	candidate.n = first + _contact_step # the absolute sub-step, the same frame as a crossing of blades (`CrossHit.n`)
	candidate.kind = KIND_SHIELD if _contact_shield else KIND_BODY
	candidate.u = _contact_u
	candidate.target = target
	candidate.hit = hit
	_candidates.append(candidate)


## The blow stops at the first thing its blade meets: the candidates are put in the order of the blade (sub-step, then shield before blade before
## body, then the point nearest the tip, then the unit id) and only the first counts. A parry that is carried away lets the blow go on, weaker.
static func _resolve_candidates(attacker: Unit, candidates: Array[Candidate]) -> void:
	candidates.sort_custom(_candidate_before)
	var combat := attacker.combat
	for candidate: Candidate in candidates:
		var target := candidate.target
		if candidate.is_cross:
			# Two blows that cross were decided once for the pair (`_cross_pairs`): this one ends there or goes on, weaker.
			if candidate.cross_ends:
				combat.blow_spent = true
				return
			combat.blow_mult *= _rules().overpower_damage_mult
			continue
		if candidate.ally:
			combat.mark_clash(target.get_instance_id())
			combat.blow_spent = true # the blade of an ally stops the blow: no bind, no cost
			return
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
## contact radius, whose face is the outline of the shield), or -1 (also when the hand end of the blade is behind the face).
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
	# The shield stops what comes at its face: a blade whose hand end is behind the face (the attacker is behind the soldier who holds it up, or
	# beside him and behind his arm) reaches the shield through the body and the arm, which it hits first, not through the face.
	if na < 0.0:
		return -1.0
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
	if not solid.edges.is_empty():
		var entry := solid.face_entry(a.dot(tangent), a.dot(up), d.dot(tangent), d.dot(up), lo, hi, extra)
		return entry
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


# --- Blade against blade (docs/TECH.md 5.13) -----------------------------------------------------------------------------------------

## Where the blade of the guard of `target` is (the unit frame): its hand and the direction of the blade. A guard made with the weapon alone, once
## raised (the pose of the `.tres`: no clip draws it). With a shield up the shield is the guard and the sword parries nothing; a unit that winds
## up, recovers or rests has no blade that stops another one (the counter-time of the fencers).
static func _guard_blade(target: Unit, out: Array) -> bool:
	var weapon := target.equipment.weapon
	if weapon == null or weapon.parry_segments.is_empty():
		return false
	var combat := target.combat
	if combat.state != Unit.CombatState.BLOCKING and combat.state != Unit.CombatState.BLOCK_IMPACT:
		return false
	if combat.state == Unit.CombatState.BLOCKING and combat.state_ticks < weapon.parry_raise_ticks:
		return false
	if target.equipment.shield != null:
		return false
	out.append(weapon.parry_grip)
	out.append(weapon.parry_axis.normalized())
	return true


## A blow against a blade held in guard (a blade that strikes too is `_cross_pairs`): the contact, if any, is a candidate of the blow.
static func _test_blades(attacker: Unit, target: Unit, weapon: WeaponData, blow: BakedBlow, step: int, first: int, count: int) -> void:
	var target_weapon := target.equipment.weapon
	if weapon.parry_segments.is_empty() or target_weapon == null or target_weapon.parry_segments.is_empty():
		return
	_rules()
	var origin: Array = []
	if not _guard_blade(target, origin):
		return
	if attacker.combat.blade_ignore_id == target.get_instance_id():
		return # this blow was freed from that blade (a won force, a disengagement: docs/TECH.md 5.13)
	if attacker.combat.has_clashed(target.get_instance_id()):
		return # already met in this swing: a parry that was carried away is not met again
	var ally := attacker.army_id == target.army_id
	var samples := blow.samples_per_tick
	var start := Transform3D(target.tick_start_transform.basis, target.tick_start_transform.origin - _anchor)
	var now := Transform3D(target.global_transform.basis, target.global_position - _anchor)
	var strike := weapon.parry_segments[0]
	var grip: Vector3 = origin[0]
	var axis: Vector3 = origin[1]
	for n: int in count:
		var j := first + n
		var place := start.interpolate_with(now, float(j) / float(samples))
		# A guard stops what comes at its front (the shield's rule, `_shield_contact`): a blade whose hand end is behind the fighter who holds it (the
		# attacker is behind him, or beside him and behind his shoulder) reaches the sword through his body, which it hits first, not through the guard.
		if (place.affine_inverse() * _guards[n]).z > 0.0:
			continue
		for k: int in target_weapon.parry_segments.size():
			var segment := target_weapon.parry_segments[k]
			var end_a := place * (grip + axis * target_weapon.segment_from(segment))
			var end_b := place * (grip + axis * target_weapon.segment_to(segment))
			var reach := weapon.blade_contact_radius + segment.radius
			if _segment_distance_squared(_guards[n], _tips[n], end_a, end_b) > reach * reach:
				continue
			# The places on the blades are rounded to a centimetre of a metre of blade: what a contact does (a lever, a stamina cost) must not depend on
			# the millionth of a metre by which the same fight, started elsewhere in the world, would differ.
			var u_a := snappedf(_seg_s, 0.01)
			var u_t := snappedf(_seg_t, 0.01)
			var point_a := _guards[n].lerp(_tips[n], u_a)
			var point_t := end_a.lerp(end_b, u_t)
			if _scenery_between(attacker, _anchor + point_a.lerp(point_t, 0.5)):
				continue # the blades would meet through a wall or a trunk
			var candidate := Candidate.new()
			candidate.n = j # the absolute sub-step (see `_test_target`)
			candidate.kind = KIND_BLADE
			candidate.u = u_a
			candidate.target = target
			if ally:
				candidate.ally = true
				_candidates.append(candidate)
				return
			var a_dir := (_tips[n] - _guards[n]).normalized()
			var t_dir := (end_b - end_a).normalized()
			var sine := a_dir.cross(t_dir).length()
			if sine < _parry_rules.glance_sin:
				continue # the blades slide along each other
			# Speed of one contact point against the other over one sub-step (the one before, or the one after at the very first).
			var other := n - 1 if n > 0 else (n + 1 if n + 1 < count else n)
			var speed := 0.0
			if other != n:
				var place_other := start.interpolate_with(now, float(first + other) / float(samples))
				var a_other := _guards[other].lerp(_tips[other], u_a)
				var t_other := (place_other * (grip + axis * target_weapon.segment_from(segment))).lerp(place_other * (grip + axis * target_weapon.segment_to(segment)), u_t)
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
			contact.crossing = false
			ParryJudge.fill(contact, _parry_rules)
			contact.outcome = ParryJudge.outcome(contact, _parry_rules)
			candidate.contact = contact
			_candidates.append(candidate)
			return


# --- Two blows that cross --------------------------------------------------------------------------------------------------------------

## Two units whose blades are more than this far apart (m, on the ground) cannot have met: the reach of a blade, twice, and the arms.
const _PAIR_RANGE: float = 4.0
const _NEVER: int = 1 << 30

static var _cross_hits: Array[CrossHit] = []
static var _pair_seen: Dictionary = {}


static func _can_cross(unit: Unit) -> bool:
	var weapon := unit.equipment.weapon
	return weapon != null and not weapon.parry_segments.is_empty() and weapon.baked_blows != null


## Blows that are in their active phase and meet: decided ONCE for the pair, symmetrically, so that nothing depends on which of the two is looked at
## first nor on which `unit_id` is the smaller (docs/TECH.md 5.13). The meeting is found in a frame that is the same for both (their midpoint). A blow that
## was already over at the start of the round, or that met something that stops it before, is no longer a blow: it is only a blade that is still there,
## and the other blow meets it (one live blow against a blade). Two live blows bind, or the stronger of the two goes on, weaker, and the other is beaten.
## Both blows that end do so here, in this detection, whatever the order the blows are resolved in. Blows of allies stop each other and nothing binds.
static func _cross_pairs(attackers: Array) -> void:
	_cross_hits.clear()
	_pair_seen.clear()
	var active: Array[Unit] = []
	for unit: Unit in attackers:
		if unit.combat.state == Unit.CombatState.ACTIVE and is_instance_valid(unit) and unit.is_inside_tree() and _can_cross(unit):
			active.append(unit)
	if active.size() < 2:
		return
	_rules()
	var near: Array[Unit] = []
	for unit: Unit in active:
		near.clear()
		var at := unit.global_position
		UnitContacts.nearby(Vector2(at.x - _PAIR_RANGE, at.z - _PAIR_RANGE), Vector2(at.x + _PAIR_RANGE, at.z + _PAIR_RANGE), near)
		for other: Unit in near:
			if other == unit or other.combat.state != Unit.CombatState.ACTIVE or not _can_cross(other):
				continue
			var lo := unit
			var hi := other
			if _unit_before(other, unit):
				lo = other
				hi = unit
			var seen: Dictionary = _pair_seen.get(lo.get_instance_id(), {})
			if seen.has(hi.get_instance_id()):
				continue
			seen[hi.get_instance_id()] = true
			_pair_seen[lo.get_instance_id()] = seen
			if lo.combat.blow_spent and hi.combat.blow_spent:
				continue
			if lo.combat.has_clashed(hi.get_instance_id()) or hi.combat.has_clashed(lo.get_instance_id()):
				continue
			if lo.combat.blade_ignore_id == hi.get_instance_id() or hi.combat.blade_ignore_id == lo.get_instance_id():
				continue
			var found := _cross_geometry(lo, hi)
			if found != null:
				_cross_hits.append(found)
	if _cross_hits.is_empty():
		return
	_cross_hits.sort_custom(_cross_before)
	# When each blow is over (a key `sub-step * 4 + kind`): what it met that stops it, and what the pairs that were decided before this one made it.
	var limits: Dictionary = {}
	var sweep_of: Dictionary = {}
	for sweep: Sweep in _sweeps:
		sweep_of[sweep.attacker.get_instance_id()] = sweep
		limits[sweep.attacker.get_instance_id()] = _first_end(sweep.candidates)
	for unit: Unit in active:
		var id := unit.get_instance_id()
		if unit.combat.blow_spent:
			limits[id] = -1
		elif not limits.has(id):
			limits[id] = _NEVER
	for found: CrossHit in _cross_hits:
		var key := found.n * 4 + KIND_BLADE
		var lo_live: bool = key < int(limits[found.lo.get_instance_id()])
		var hi_live: bool = key < int(limits[found.hi.get_instance_id()])
		if not lo_live and not hi_live:
			continue
		var attacker := found.lo if lo_live else found.hi
		var target := found.hi if lo_live else found.lo
		var attacker_ends := true
		var target_ends := true
		var contact: BladeContact = null
		if attacker.army_id != target.army_id:
			contact = _cross_contact(found, attacker, target)
			match contact.outcome:
				ParryJudge.Outcome.OVERPOWER:
					attacker_ends = false
				ParryJudge.Outcome.BEATEN:
					target_ends = false
		for side: int in 2:
			var unit := attacker if side == 0 else target
			var live := lo_live if unit == found.lo else hi_live
			if not live:
				continue
			var ends := attacker_ends if side == 0 else target_ends
			var candidate := Candidate.new()
			candidate.n = found.n
			candidate.kind = KIND_BLADE
			candidate.u = found.u_lo if unit == found.lo else found.u_hi
			candidate.target = target if side == 0 else attacker
			candidate.is_cross = true
			candidate.cross_ends = ends
			var id := unit.get_instance_id()
			var sweep: Sweep = sweep_of.get(id)
			if sweep == null:
				sweep = Sweep.new()
				sweep.attacker = unit
				sweep_of[id] = sweep
				_sweeps.append(sweep)
			sweep.candidates.append(candidate)
			if ends:
				limits[id] = mini(int(limits[id]), key)
		attacker.combat.mark_clash(target.get_instance_id())
		target.combat.mark_clash(attacker.get_instance_id())
		if contact != null:
			var hit := CombatResolver.PendingHit.new()
			hit.attacker = attacker
			hit.target = target
			hit.clash = contact
			hit.point = contact.point
			CombatResolver.queue_hit(hit)
			blade_contacts.append(contact)


## The order in which the meetings of blades are decided: the sub-step, then a physical quantity (the meeting that is harder, then the place where it
## happens, in the world), and only then the unit ids: what happens must not depend on which fighter carries which id.
static func _cross_before(a: CrossHit, b: CrossHit) -> bool:
	if a.n != b.n:
		return a.n < b.n
	var speed_a := roundi(a.relative_speed * 10.0)
	var speed_b := roundi(b.relative_speed * 10.0)
	if speed_a != speed_b:
		return speed_a > speed_b
	for axis: int in 3:
		var place_a := roundi(a.point[axis] * 1000.0)
		var place_b := roundi(b.point[axis] * 1000.0)
		if place_a != place_b:
			return place_a < place_b
	if a.lo != b.lo:
		return _unit_before(a.lo, b.lo)
	return _unit_before(a.hi, b.hi)


## The key of the first thing in `candidates` that stops the blow (a body, a shield, a blade that holds or is an ally's; not a parry carried away).
static func _first_end(candidates: Array[Candidate]) -> int:
	var first := _NEVER
	for candidate: Candidate in candidates:
		var stops := candidate.kind != KIND_BLADE or candidate.ally or candidate.is_cross or (candidate.contact != null and candidate.contact.outcome != ParryJudge.Outcome.OVERPOWER)
		if stops:
			first = mini(first, candidate.n * 4 + candidate.kind)
	return first


## The ends (relative to the frame of the pair) of `segment` of the blow at sub-step `j`.
static func _blow_ends(blow: BakedBlow, weapon: WeaponData, step: int, j: int, segment: ParrySegment, start: Transform3D, now: Transform3D, samples: int, out: Array[Vector3]) -> void:
	var place := start.interpolate_with(now, float(j) / float(samples))
	var i := step * samples + j
	out[0] = place * (blow.grip[i] + blow.axis[i] * weapon.segment_from(segment))
	out[1] = place * (blow.grip[i] + blow.axis[i] * weapon.segment_to(segment))


## Where the two blades of the blows of `lo` and `hi` first meet in this tick, or null: the earliest sub-step, in a frame that is the same whoever is `lo`.
static func _cross_geometry(lo: Unit, hi: Unit) -> CrossHit:
	var weapon_lo := lo.equipment.weapon
	var weapon_hi := hi.equipment.weapon
	var blow_lo := weapon_lo.baked_blows.blow(lo.combat.attack_kind, lo.combat.combo_index)
	var blow_hi := weapon_hi.baked_blows.blow(hi.combat.attack_kind, hi.combat.combo_index)
	if blow_lo == null or blow_hi == null:
		return null
	var step_lo := lo.combat.state_ticks
	var step_hi := hi.combat.state_ticks
	if step_lo >= blow_lo.active_ticks or step_hi >= blow_hi.active_ticks:
		return null
	var samples := blow_lo.samples_per_tick
	if blow_hi.samples_per_tick != samples:
		if not _warned.has(weapon_hi):
			_warned[weapon_hi] = true
			push_error("MeleeSweep: the weapons '%s' and '%s' are not baked with the same number of samples per tick: their blows cannot meet." % [weapon_lo.display_name, weapon_hi.display_name])
		return null
	var anchor := (lo.global_position + hi.global_position) * 0.5
	var start_lo := Transform3D(lo.tick_start_transform.basis, lo.tick_start_transform.origin - anchor)
	var now_lo := Transform3D(lo.global_transform.basis, lo.global_position - anchor)
	var start_hi := Transform3D(hi.tick_start_transform.basis, hi.tick_start_transform.origin - anchor)
	var now_hi := Transform3D(hi.global_transform.basis, hi.global_position - anchor)
	var first := 0 if step_lo == 0 or step_hi == 0 else 1
	var ends_lo: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var ends_hi: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var other_lo: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var other_hi: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	for j: int in range(first, samples + 1):
		var before := j - 1 if j > first else (j + 1 if j + 1 <= samples else j)
		for k_lo: int in weapon_lo.parry_segments.size():
			var segment_lo := weapon_lo.parry_segments[k_lo]
			_blow_ends(blow_lo, weapon_lo, step_lo, j, segment_lo, start_lo, now_lo, samples, ends_lo)
			for k_hi: int in weapon_hi.parry_segments.size():
				var segment_hi := weapon_hi.parry_segments[k_hi]
				_blow_ends(blow_hi, weapon_hi, step_hi, j, segment_hi, start_hi, now_hi, samples, ends_hi)
				var reach := (weapon_lo.blade_contact_radius + weapon_hi.blade_contact_radius) * 0.5 + (segment_lo.radius + segment_hi.radius) * 0.5
				if _segment_distance_squared(ends_lo[0], ends_lo[1], ends_hi[0], ends_hi[1]) > reach * reach:
					continue
				var u_lo := snappedf(_seg_s, 0.01)
				var u_hi := snappedf(_seg_t, 0.01)
				var sine := (ends_lo[1] - ends_lo[0]).normalized().cross((ends_hi[1] - ends_hi[0]).normalized()).length()
				if sine < _parry_rules.glance_sin:
					continue
				var point_lo := ends_lo[0].lerp(ends_lo[1], u_lo)
				var point_hi := ends_hi[0].lerp(ends_hi[1], u_hi)
				var speed := 0.0
				if before != j:
					_blow_ends(blow_lo, weapon_lo, step_lo, before, segment_lo, start_lo, now_lo, samples, other_lo)
					_blow_ends(blow_hi, weapon_hi, step_hi, before, segment_hi, start_hi, now_hi, samples, other_hi)
					speed = snappedf(((point_lo - other_lo[0].lerp(other_lo[1], u_lo)) - (point_hi - other_hi[0].lerp(other_hi[1], u_hi))).length() * float(samples) / Unit.TICK_DELTA, 0.1)
				if speed < _parry_rules.min_relative_speed:
					continue
				var world_point := anchor + point_lo.lerp(point_hi, 0.5)
				if _scenery_between(lo, world_point) or _scenery_between(hi, world_point):
					continue # the blades would meet through a wall or a trunk
				var found := CrossHit.new()
				found.lo = lo
				found.hi = hi
				found.n = j
				found.u_lo = u_lo
				found.u_hi = u_hi
				found.segment_lo = k_lo
				found.segment_hi = k_hi
				found.sin_angle = sine
				found.relative_speed = speed
				found.point = world_point
				return found
	return null


## The contact of a pair in the roles `attacker` (a live blow) and `target` (the other blow, live or only a blade that is still there).
static func _cross_contact(found: CrossHit, attacker: Unit, target: Unit) -> BladeContact:
	var swapped := attacker != found.lo
	var u_attacker := found.u_hi if swapped else found.u_lo
	var u_target := found.u_lo if swapped else found.u_hi
	var segment_attacker := attacker.equipment.weapon.parry_segments[found.segment_hi if swapped else found.segment_lo]
	var segment_target := target.equipment.weapon.parry_segments[found.segment_lo if swapped else found.segment_hi]
	var contact := BladeContact.new()
	contact.attacker = attacker
	contact.target = target
	contact.sub_step = found.n
	contact.u_attacker = u_attacker
	contact.u_target = u_target
	contact.part_attacker = segment_attacker.part_at(u_attacker)
	contact.part_target = segment_target.part_at(u_target)
	contact.lever_attacker = segment_attacker.lever_at(u_attacker)
	contact.lever_target = segment_target.lever_at(u_target)
	contact.sin_angle = found.sin_angle
	contact.relative_speed = found.relative_speed
	contact.point = found.point
	contact.segment = found.segment_lo if swapped else found.segment_hi
	contact.crossing = true
	ParryJudge.fill(contact, _parry_rules)
	contact.outcome = ParryJudge.outcome(contact, _parry_rules)
	return contact
