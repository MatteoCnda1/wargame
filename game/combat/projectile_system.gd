class_name ProjectileSystem
extends RefCounted
## Arrows and bolts as DATA, not as bodies: each one is a record advanced by the simulation, once per round, at the
## end of the tick (CombatResolver.end_tick), against the world, the solid shields of the units (UnitSolid, never the
## pose on screen) and their hit zones. Nothing here knows about the camera, the animation level of detail or the
## processing order of the units (docs/TECH.md 5.6).
##
## One round, in this order:
##  1. pick-ups: the units that pressed `interact` take back the stuck projectiles within reach (sorted by unit_id);
##  2. launches: the projectiles loosed during the round get their number (sorted by shooter `unit_id` and shot
##     number, so the order of the units in the tree does not matter);
##  3. sweep: every projectile in the air is advanced by one tick (Ballistics) and tested along its path. Nothing is
##     changed while sweeping: the hits are only collected;
##  4. impacts, in projectile order: damage and reactions on a body (UnitCombat.receive_projectile), stamina on a
##     shield, and the projectile sticks (body, shield, ground or wall). The oldest stuck ones go beyond
##     ProjectileRules.max_stuck;
##  5. what the units may look at during the next round (`seen_*`) is published, like UnitSnapshot.
##
## The owner of a projectile is carried as numbers (`player_id`, `army_id`, `unit_id`): the shooter may be dead
## or freed when it lands. A hit on the army of the shooter is `HitInfo.friendly`.

const RULES_PATH: String = "res://game/data/combat/projectile_rules.tres"

enum HostKind { WORLD, BODY, SHIELD }
enum Fate { NONE, BODY, SHIELD, WORLD }

## A projectile in the air.
class Shot extends RefCounted:
	var uid: int = 0
	var owner_unit_id: int = 0
	var owner_army_id: int = 0
	var owner_player_id: int = 0
	var owner_instance_id: int = 0
	var shot_index: int = 0
	var data: ProjectileData
	var drag_k: float = 0.0
	var position: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3.ZERO
	var origin: Vector3 = Vector3.ZERO
	var age: int = 0
	var tension: float = 1.0
	## A unit the arrow went through (it was dodging): never hit again by this arrow.
	var ignore_unit_id: int = -1
	## The position and velocity at the start of the round: what a view interpolates from.
	var previous: Vector3 = Vector3.ZERO


## A projectile that has stopped somewhere. `position` is where the tip is, `direction` the way it flew; both in
## the frame of the host: the world (WORLD), the unit (BODY: metres from its feet, in its frame, forward = -Z) or
## its shield (SHIELD: along the face, up the face, out of the face).
class Stuck extends RefCounted:
	var uid: int = 0
	var seq: int = 0
	var host_kind: int = 0
	var host_unit: Unit
	## The hit zone it went into (BODY): the presentation picks the bone of that zone nearest to it.
	var zone: int = 0
	var position: Vector3 = Vector3.ZERO
	var direction: Vector3 = Vector3.FORWARD
	var data: ProjectileData
	var owner_unit_id: int = 0
	var owner_army_id: int = 0
	var owner_player_id: int = 0
	## The tick it stopped in.
	var tick: int = 0


## One thing a projectile touched during the sweep.
class Contact extends RefCounted:
	var shot: Shot
	var fate: int = 0
	var point: Vector3 = Vector3.ZERO
	var direction: Vector3 = Vector3.FORWARD
	var speed: float = 0.0
	var unit: Unit
	var zone: int = 0
	var normal: Vector3 = Vector3.UP
	var fraction: float = 1.0


## What the presentation (view, sounds, effects) listens to. The simulation never reads them.
class Events extends RefCounted:
	signal launched(shot: Shot)
	## The arrow reached a unit that was dodging: it flies on.
	signal dodged(shot: Shot, unit: Unit)
	## The air was full (`max_in_flight`): this shot was not loosed after all, its ammunition goes back.
	signal refused(shot: Shot)
	## A projectile reached something: `contact.fate`, `info` is the HitInfo (null on the world or on a shield).
	signal impact(contact: Contact, info: HitInfo)
	signal stuck_added(stuck: Stuck)
	signal stuck_removed(stuck: Stuck)
	## A stuck projectile changed host (its unit was freed): it now stays where it was in the world.
	signal stuck_moved(stuck: Stuck)
	signal picked_up(stuck: Stuck, unit: Unit)
	## A projectile left the air without sticking (fell off the map, flew too long).
	signal expired(shot: Shot)


static var events: Events = Events.new()
static var rules: ProjectileRules = load(RULES_PATH) as ProjectileRules
## Microseconds spent in end_round() while Unit.profiling is on (benches).
static var profile_usec: int = 0
static var profile_rounds: int = 0

static var flying: Array[Shot] = []
static var stuck: Array[Stuck] = []
## The projectiles as the units see them during a round: the state at the end of the previous round.
static var seen_positions: PackedVector3Array = PackedVector3Array()
static var seen_velocities: PackedVector3Array = PackedVector3Array()
static var seen_armies: PackedInt32Array = PackedInt32Array()
static var seen_owners: PackedInt32Array = PackedInt32Array()
## Cell key -> indices (into seen_*) of the projectiles whose path of the next `seen_horizon_ticks` crosses the cell.
static var _seen_grid: Dictionary = {}
static var _seen_stamp: PackedInt32Array = PackedInt32Array()
static var _seen_query: int = 0

static var _pending: Array[Shot] = []
static var _pickups: Array[Unit] = []
static var _next_uid: int = 1
static var _next_seq: int = 1
static var _contacts: Array[Contact] = []
static var _query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
static var _step_out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Cell key -> units in it (living units, built once per round while something flies).
static var _grid: Dictionary = {}
## Cell key -> the height (m) above which nothing in the cell can be hit: its highest unit's feet plus `near_unit_above`.
static var _grid_top: Dictionary = {}
static var _grid_bottom: Dictionary = {}
static var _grid_round: int = -1
static var _frame: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
static var _scene_tree: SceneTree


## Makes sure the rules are loaded and gives the system the tree whose physics space it sweeps.
static func ensure(scene_tree: SceneTree) -> void:
	_scene_tree = scene_tree
	if rules == null:
		rules = load(RULES_PATH) as ProjectileRules


## Forgets everything (new game, between two test scenarios).
static func reset() -> void:
	UnitRanged.clear_zeroing_cache()
	for item: Stuck in stuck:
		events.stuck_removed.emit(item)
	flying.clear()
	stuck.clear()
	_pending.clear()
	_pickups.clear()
	_contacts.clear()
	_grid.clear()
	_grid_top.clear()
	_grid_bottom.clear()
	_grid_round = -1
	_next_uid = 1
	_next_seq = 1
	seen_positions = PackedVector3Array()
	seen_velocities = PackedVector3Array()
	seen_armies = PackedInt32Array()
	seen_owners = PackedInt32Array()
	_seen_grid.clear()
	_seen_stamp = PackedInt32Array()


static func in_flight_count() -> int:
	return flying.size() + _pending.size()


# --- Launch and pick up (called during the tick of a unit) -------------------------------------------------

## Registers a projectile loosed by `owner_unit` during the current round. It starts flying at the end of the round, in
## the order of the units, when the limit of projectiles in the air is checked: the shooter is told then (`projectile_loosed`
## if it flies, or its ammunition comes back if the air is full), so the outcome never depends on who ticked first.
static func launch(owner_unit: Unit, data: ProjectileData, position: Vector3, velocity: Vector3, shot_index: int, tension: float) -> void:
	var shot := Shot.new()
	shot.owner_unit_id = owner_unit.unit_id
	shot.owner_army_id = owner_unit.army_id
	shot.owner_player_id = owner_unit.player_id
	shot.owner_instance_id = owner_unit.get_instance_id()
	shot.shot_index = shot_index
	shot.data = data
	shot.drag_k = data.drag_k(rules.air_density)
	shot.position = position
	shot.origin = position
	shot.velocity = velocity
	shot.previous = position
	shot.tension = tension
	_pending.append(shot)


## `unit` pressed `interact`: at the end of the round it takes back what is stuck within reach.
static func request_pickup(unit: Unit) -> void:
	if not _pickups.has(unit):
		_pickups.append(unit)


# --- The round ---------------------------------------------------------------------------------------------

static func end_round() -> void:
	if _pending.is_empty() and flying.is_empty() and _pickups.is_empty():
		if not seen_positions.is_empty():
			_publish_seen()
		return
	var started_usec := Time.get_ticks_usec() if Unit.profiling else 0
	if not _pickups.is_empty():
		_resolve_pickups()
	if not _pending.is_empty():
		_commit_launches()
	if not flying.is_empty():
		_sweep_all()
		_apply_contacts()
	_publish_seen()
	if Unit.profiling:
		profile_usec += Time.get_ticks_usec() - started_usec
		profile_rounds += 1


static func _commit_launches() -> void:
	_pending.sort_custom(_launch_before)
	for shot: Shot in _pending:
		var shooter := instance_from_id(shot.owner_instance_id) as Unit
		if shooter != null and not is_instance_valid(shooter):
			shooter = null
		if flying.size() >= rules.max_in_flight:
			events.refused.emit(shot)
			if shooter != null:
				shooter.ranged.refund(shot.data)
			continue
		shot.uid = _next_uid
		_next_uid += 1
		flying.append(shot)
		events.launched.emit(shot)
		if shooter != null:
			shooter.projectile_loosed.emit(shot.shot_index, shot.tension, shot.origin, shot.velocity)
	_pending.clear()


static func _launch_before(a: Shot, b: Shot) -> bool:
	if a.owner_unit_id != b.owner_unit_id:
		return a.owner_unit_id < b.owner_unit_id
	return a.shot_index < b.shot_index


# --- Sweep -------------------------------------------------------------------------------------------------

static func _sweep_all() -> void:
	var space := _scene_tree.root.get_world_3d().direct_space_state
	_contacts.clear()
	_build_grid()
	for shot: Shot in flying:
		var contact := _sweep(shot, space)
		if contact != null:
			_contacts.append(contact)


static func _sweep(shot: Shot, space: PhysicsDirectSpaceState3D) -> Contact:
	var from: Vector3 = shot.position
	var velocity_before: Vector3 = shot.velocity
	Ballistics.step(from, velocity_before, shot.drag_k, rules.gravity, Unit.TICK_DELTA, _step_out)
	var to: Vector3 = _step_out[0]
	var velocity_after: Vector3 = _step_out[1]
	shot.previous = from
	shot.age += 1
	var length: float = from.distance_to(to)
	var contact: Contact = null
	var best: float = 2.0
	if length > 0.000001:
		# The world: one ray against the static bodies (terrain, walls, trees). Units are not physics bodies here.
		_query.from = from
		_query.to = to
		_query.collision_mask = rules.world_mask
		_query.collide_with_areas = false
		_query.collide_with_bodies = true
		_query.exclude = []
		var hit := space.intersect_ray(_query)
		if not hit.is_empty():
			var point: Vector3 = hit.get("position", to)
			contact = Contact.new()
			contact.fate = Fate.WORLD
			contact.normal = hit.get("normal", Vector3.UP)
			contact.fraction = from.distance_to(point) / length
			contact.point = point
			best = contact.fraction
		# The units: the hit volumes of the simulation (HitVolumes), the nearest one wins.
		var body_unit: Unit = null
		var body_hit: Array = []
		var near: Array[Unit] = _units_near_segment(from, to, rules.unit_reach)
		for unit: Unit in near:
			if unit.is_dead or not is_near_unit(unit, from, to):
				continue
			if unit.unit_id == shot.ignore_unit_id or (unit.get_instance_id() == shot.owner_instance_id and shot.age <= rules.self_hit_grace_ticks):
				continue
			var found := HitVolumes.first_hit(unit, from, to)
			if found.is_empty():
				continue
			if float(found[0]) < best or (float(found[0]) == best and body_unit != null and unit.unit_id < body_unit.unit_id):
				best = found[0]
				body_unit = unit
				body_hit = found
		if body_unit != null:
			contact = Contact.new()
			contact.fate = Fate.BODY
			contact.unit = body_unit
			contact.zone = body_hit[1]
			contact.fraction = body_hit[0]
			contact.point = body_hit[2]
		# Solid shields (the simulation's, never the drawn pose).
		var shield_unit: Unit = null
		var shield_fraction: float = best
		for unit: Unit in near:
			if not unit.solid.has_shield or unit.is_dead or not is_near_unit(unit, from, to):
				continue
			if unit.unit_id == shot.ignore_unit_id or (unit.get_instance_id() == shot.owner_instance_id and shot.age <= rules.self_hit_grace_ticks):
				continue
			var t := shield_hit_fraction(unit, from, to, rules.shield_margin)
			if t >= 0.0 and (t < shield_fraction or (t == shield_fraction and shield_unit != null and unit.unit_id < shield_unit.unit_id)):
				shield_fraction = t
				shield_unit = unit
		if shield_unit != null:
			contact = Contact.new()
			contact.fate = Fate.SHIELD
			contact.unit = shield_unit
			contact.fraction = shield_fraction
			contact.point = from.lerp(to, shield_fraction)
			best = shield_fraction
	if contact != null:
		contact.shot = shot
		contact.direction = velocity_before.normalized() if velocity_before.length_squared() > 0.0001 else Vector3.FORWARD
		contact.speed = lerpf(velocity_before.length(), velocity_after.length(), clampf(best, 0.0, 1.0))
		return contact
	shot.position = to
	shot.velocity = velocity_after
	return null


## The fraction (0..1) of the segment `from`-`to` at which it first meets the solid shield of `unit`, or -1. The
## shield is a thin disc: the segment enters the slab of its thickness, and the point where it does must lie inside
## the face (an ellipse of the width and the height of the shield, `margin` larger).
static func shield_hit_fraction(unit: Unit, from: Vector3, to: Vector3, margin: float = 0.0) -> float:
	var solid := unit.solid
	_shield_frame(solid, _frame)
	var centre: Vector3 = _frame[0]
	var tangent: Vector3 = _frame[1]
	var up: Vector3 = _frame[2]
	var normal: Vector3 = _frame[3]
	var inverse := unit.global_transform.affine_inverse()
	# The unit moved during the tick, the projectile's start is where it was at the end of the previous one: seen from the
	# shield, the start is shifted back by that move (`unit.velocity` is what `move_and_slide` left after sliding along walls,
	# not the speed asked for: a man pushing against a wall does not shift his shield). (A bearer who advances faster than the thickness of the shield per tick
	# does not slip past an arrow that was just in front of it).
	var a: Vector3 = inverse * (from + unit.velocity * Unit.TICK_DELTA) - centre
	var b: Vector3 = inverse * to - centre
	var half_thickness: float = solid.stance.thickness * 0.5
	var na: float = a.dot(normal)
	var nb: float = b.dot(normal)
	var enter: float
	if absf(na) <= half_thickness:
		enter = 0.0
	elif na > half_thickness and nb < half_thickness:
		enter = (na - half_thickness) / (na - nb)
	elif na < -half_thickness and nb > -half_thickness:
		enter = (-half_thickness - na) / (nb - na)
	else:
		return -1.0
	var point := a.lerp(b, enter)
	var across: float = point.dot(tangent) / (solid.half_width + margin)
	var along: float = point.dot(up) / (solid.half_height + margin)
	if across * across + along * along > 1.0:
		return -1.0
	return enter


## The frame of the solid shield in the frame of the unit (Godot's: forward is -Z): [centre, along the face (right),
## up the face, out of the face]. The pose is the one UnitSolid gives (`yaw` turns the face to the left, `pitch`
## tilts it upwards), which uses z forward: the z of every vector is flipped here.
static func _shield_frame(solid: UnitSolid, out: Array[Vector3]) -> void:
	var yaw := deg_to_rad(solid.yaw_degrees)
	var pitch := deg_to_rad(solid.pitch_degrees)
	var tangent := Vector3(cos(yaw), 0.0, sin(yaw))
	var normal0 := Vector3(-sin(yaw), 0.0, cos(yaw))
	var up0 := Vector3.UP
	var normal := normal0 * cos(pitch) + up0 * sin(pitch)
	var up := up0 * cos(pitch) - normal0 * sin(pitch)
	out[0] = Vector3(solid.position.x, solid.position.y, -solid.position.z)
	out[1] = Vector3(tangent.x, tangent.y, -tangent.z)
	out[2] = Vector3(up.x, up.y, -up.z)
	out[3] = Vector3(normal.x, normal.y, -normal.z)


# --- Grid of units -----------------------------------------------------------------------------------------

static func _cell_key(cx: int, cz: int) -> int:
	return (cx + 32768) * 65536 + (cz + 32768)


static func _build_grid() -> void:
	_grid.clear()
	_grid_top.clear()
	_grid_bottom.clear()
	var cell: float = maxf(rules.grid_cell, 1.0)
	for unit: Unit in UnitContacts.units():
		if not is_instance_valid(unit) or unit.is_dead:
			continue
		var position := unit.global_position
		var key := _cell_key(floori(position.x / cell), floori(position.z / cell))
		var bucket: Array = _grid.get(key, [])
		bucket.append(unit)
		_grid[key] = bucket
		_grid_top[key] = maxf(_grid_top.get(key, -INF), position.y + rules.near_unit_above)
		_grid_bottom[key] = minf(_grid_bottom.get(key, INF), position.y - rules.near_unit_below)


## The units of the cells the segment passes near, leaving out the cells whose units are all below or above it (an arrow in
## the high part of a lob crosses crowds without a single test).
static func _units_near_segment(from: Vector3, to: Vector3, reach: float) -> Array[Unit]:
	var result: Array[Unit] = []
	var cell: float = maxf(rules.grid_cell, 1.0)
	var low_x := floori((minf(from.x, to.x) - reach) / cell)
	var high_x := floori((maxf(from.x, to.x) + reach) / cell)
	var low_z := floori((minf(from.z, to.z) - reach) / cell)
	var high_z := floori((maxf(from.z, to.z) + reach) / cell)
	var low_y := minf(from.y, to.y)
	var high_y := maxf(from.y, to.y)
	for cx: int in range(low_x, high_x + 1):
		for cz: int in range(low_z, high_z + 1):
			var key := _cell_key(cx, cz)
			if not _grid.has(key) or low_y > float(_grid_top[key]) or high_y < float(_grid_bottom[key]):
				continue
			result.append_array(_grid[key])
	return result


## Cheap rejection before the volumes (ProjectileRules.near_unit_*): the segment must pass near the unit's axis
## (horizontally) and overlap its height.
static func is_near_unit(unit: Unit, from: Vector3, to: Vector3) -> bool:
	var position := unit.global_position
	if minf(from.y, to.y) > position.y + rules.near_unit_above or maxf(from.y, to.y) < position.y - rules.near_unit_below:
		return false
	var flat_from := Vector2(from.x - position.x, from.z - position.z)
	var flat_to := Vector2(to.x - position.x, to.z - position.z)
	var segment := flat_to - flat_from
	var length_squared := segment.length_squared()
	var t := 0.0 if length_squared < 0.000001 else clampf(-flat_from.dot(segment) / length_squared, 0.0, 1.0)
	return (flat_from + segment * t).length_squared() <= rules.near_unit_radius * rules.near_unit_radius


# --- Impacts -----------------------------------------------------------------------------------------------

static func _apply_contacts() -> void:
	var landed: Dictionary = {}
	for contact: Contact in _contacts:
		var shot: Shot = contact.shot
		landed[shot.uid] = true
		var info: HitInfo = null
		match contact.fate:
			Fate.BODY:
				var target: Unit = contact.unit
				var shooter := instance_from_id(shot.owner_instance_id) as Unit
				if shooter != null and not is_instance_valid(shooter):
					shooter = null
				info = target.combat.receive_projectile(shot, shooter, contact.zone, contact.point, contact.direction, contact.speed)
				if info == null and target.combat.is_invulnerable():
					# A dodge: the arrow goes on through the place where the unit was, and never hits it again.
					landed.erase(shot.uid)
					shot.position = contact.point
					shot.ignore_unit_id = target.unit_id
					events.dodged.emit(shot, target)
					continue
				if info == null:
					_drop_at_feet(contact) # too slow to hurt: it falls where it struck
					_stick(contact, HostKind.WORLD)
				else:
					_stick(contact, HostKind.BODY)
					if shooter != null:
						shooter.projectile_landed.emit(info) # the Favor of the shooter listens (after the damage and the death)
			Fate.SHIELD:
				contact.unit.combat.receive_shield_projectile(shot, contact.point, contact.direction)
				_stick(contact, HostKind.SHIELD)
			_:
				_stick(contact, HostKind.WORLD)
		events.impact.emit(contact, info)
	_contacts.clear()
	var alive: Array[Shot] = []
	var fell: Array[Shot] = []
	for shot: Shot in flying:
		if landed.has(shot.uid):
			continue
		if shot.age >= rules.max_flight_ticks or shot.position.y < rules.kill_height or not shot.position.is_finite():
			fell.append(shot)
		else:
			alive.append(shot)
	flying = alive
	for shot: Shot in fell:
		events.expired.emit(shot)


## A projectile too slow to wound lets itself fall: the contact is moved down to the ground under the point it struck.
static func _drop_at_feet(contact: Contact) -> void:
	var space := _scene_tree.root.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(contact.point, contact.point + Vector3.DOWN * rules.drop_search_distance, rules.world_mask)
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		contact.point = hit.get("position", contact.point)
	var flat := Vector3(contact.direction.x, 0.0, contact.direction.z) * rules.drop_forward_share
	contact.direction = (flat + Vector3.DOWN).normalized()


static func _stick(contact: Contact, host_kind: int) -> void:
	var shot: Shot = contact.shot
	var item := Stuck.new()
	item.uid = shot.uid
	item.host_kind = host_kind
	item.data = shot.data
	item.owner_unit_id = shot.owner_unit_id
	item.owner_army_id = shot.owner_army_id
	item.owner_player_id = shot.owner_player_id
	item.tick = CombatResolver.tick
	var depth: float = shot.data.embed_ground
	match host_kind:
		HostKind.BODY:
			depth = shot.data.embed_body
		HostKind.SHIELD:
			depth = shot.data.embed_shield
	var tip: Vector3 = contact.point + contact.direction * depth
	item.host_unit = contact.unit
	item.zone = contact.zone
	match host_kind:
		HostKind.WORLD:
			item.position = tip
			item.direction = contact.direction
		HostKind.BODY:
			var inverse := contact.unit.global_transform.affine_inverse()
			item.position = inverse * tip
			item.direction = inverse.basis * contact.direction
		HostKind.SHIELD:
			var solid := contact.unit.solid
			_shield_frame(solid, _frame)
			var inverse := contact.unit.global_transform.affine_inverse()
			var local: Vector3 = inverse * tip - _frame[0]
			var direction: Vector3 = inverse.basis * contact.direction
			item.position = Vector3(local.dot(_frame[1]), local.dot(_frame[2]), local.dot(_frame[3]))
			item.direction = Vector3(direction.dot(_frame[1]), direction.dot(_frame[2]), direction.dot(_frame[3]))
	item.seq = _next_seq
	_next_seq += 1
	stuck.append(item)
	events.stuck_added.emit(item)
	while stuck.size() > rules.max_stuck:
		var oldest: Stuck = stuck.pop_front()
		events.stuck_removed.emit(oldest)


## World position of the tip of a stuck projectile and the way it points, from the simulation's own data (the
## frame of the unit, the solid shield): never from a bone or a node of the presentation.
static func stuck_pose(item: Stuck) -> Array[Vector3]:
	match item.host_kind:
		HostKind.BODY:
			if item.host_unit != null and is_instance_valid(item.host_unit):
				var transform := item.host_unit.global_transform
				return [transform * item.position, transform.basis * item.direction]
		HostKind.SHIELD:
			if item.host_unit != null and is_instance_valid(item.host_unit):
				_shield_frame(item.host_unit.solid, _frame)
				var local: Vector3 = _frame[0] + _frame[1] * item.position.x + _frame[2] * item.position.y + _frame[3] * item.position.z
				var direction: Vector3 = _frame[1] * item.direction.x + _frame[2] * item.direction.y + _frame[3] * item.direction.z
				var transform := item.host_unit.global_transform
				return [transform * local, transform.basis * direction]
	return [item.position, item.direction]


## A unit leaves the tree (freed, removed): what is stuck in it stays where it is in the world instead of jumping to the
## origin with the frame of a unit that no longer exists. Called by Unit._exit_tree while its transform is still valid.
static func release_host(unit: Unit) -> void:
	for item: Stuck in stuck:
		if item.host_unit != unit:
			continue
		var pose := stuck_pose(item)
		item.host_kind = HostKind.WORLD
		item.host_unit = null
		item.position = pose[0]
		item.direction = pose[1]
		events.stuck_moved.emit(item)


# --- Pick up -----------------------------------------------------------------------------------------------

static func _resolve_pickups() -> void:
	_pickups.sort_custom(func(a: Unit, b: Unit) -> bool: return a.unit_id < b.unit_id)
	for unit: Unit in _pickups:
		if is_instance_valid(unit) and not unit.is_dead:
			pick_up(unit)
	_pickups.clear()


## Takes back, for `unit`, the stuck projectiles within reach that its quiver has room for. Returns how many.
static func pick_up(unit: Unit) -> int:
	var chest: Vector3 = unit.global_position + Vector3(0.0, rules.chest_height, 0.0)
	var candidates: Array = []
	for item: Stuck in stuck:
		if not can_pick_up(unit, item):
			continue
		var pose := stuck_pose(item)
		var middle: Vector3 = pose[0] - pose[1].normalized() * item.data.length * 0.5
		var distance: float = chest.distance_to(middle)
		if distance <= rules.pickup_range:
			candidates.append([distance, item.seq, item])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var taken: int = 0
	for entry: Array in candidates:
		if taken >= rules.pickup_max_per_press:
			break
		var item: Stuck = entry[2]
		if unit.ranged.ammo_room(item.data.ammo_id) <= 0:
			continue
		unit.ranged.add_ammo(item.data.ammo_id, 1)
		stuck.erase(item)
		events.picked_up.emit(item, unit)
		events.stuck_removed.emit(item)
		taken += 1
	return taken


## Whether `unit` may pull `item` out: it lies in the ground or a wall, or in somebody who is dead, of its army
## (or itself); not in a living enemy (ProjectileRules.pickup_from_hostile_living).
static func can_pick_up(unit: Unit, item: Stuck) -> bool:
	if item.host_kind == HostKind.WORLD or rules.pickup_from_hostile_living:
		return true
	var host := item.host_unit
	if host == null or not is_instance_valid(host):
		return true
	return host.is_dead or host.army_id == unit.army_id


# --- What the units see ------------------------------------------------------------------------------------

static func _publish_seen() -> void:
	var count: int = flying.size()
	seen_positions.resize(count)
	seen_velocities.resize(count)
	seen_armies.resize(count)
	seen_owners.resize(count)
	_seen_grid.clear()
	if _seen_stamp.size() < count:
		_seen_stamp.resize(count)
	var cell: float = maxf(rules.seen_cell, 1.0)
	var horizon: float = float(rules.seen_horizon_ticks) * Unit.TICK_DELTA
	for i: int in count:
		var shot: Shot = flying[i]
		seen_positions[i] = shot.position
		seen_velocities[i] = shot.velocity
		seen_armies[i] = shot.owner_army_id
		seen_owners[i] = shot.owner_unit_id
		# The flat path over the horizon, one sample every quarter of a cell: the cells it crosses.
		var flat := Vector2(shot.velocity.x, shot.velocity.z) * horizon
		var steps: int = clampi(ceili(flat.length() / (cell * 0.25)), 1, 64)
		var last_key: int = -1
		for step: int in steps + 1:
			var along: float = float(step) / float(steps)
			var key := _cell_key(floori((shot.position.x + flat.x * along) / cell), floori((shot.position.z + flat.y * along) / cell))
			if key == last_key:
				continue
			last_key = key
			var bucket: PackedInt32Array = _seen_grid.get(key, PackedInt32Array())
			bucket.append(i)
			_seen_grid[key] = bucket


## Writes into `out` the indices (into seen_*) of the projectiles whose path of the next `seen_horizon_ticks` crosses the
## cell of `position` or one next to it. Few of them: an AI that scans the whole air for every unit pays for what does not
## concern it. The result is the same for every unit of a round (the state at the end of the previous round).
static func seen_near(position: Vector3, out: PackedInt32Array) -> void:
	out.clear()
	if _seen_grid.is_empty():
		return
	_seen_query += 1
	var cell: float = maxf(rules.seen_cell, 1.0)
	var cx: int = floori(position.x / cell)
	var cz: int = floori(position.z / cell)
	for dx: int in range(-1, 2):
		for dz: int in range(-1, 2):
			var bucket: PackedInt32Array = _seen_grid.get(_cell_key(cx + dx, cz + dz), PackedInt32Array())
			for index: int in bucket:
				if _seen_stamp[index] != _seen_query:
					_seen_stamp[index] = _seen_query
					out.append(index)
