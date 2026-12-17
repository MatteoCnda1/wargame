class_name SoundOcclusion
extends RefCounted
## How much of the world is between the listener and a sound: a few rays, spread over the physics ticks, with a budget.
##
## One measure is up to three rays (the line to the source and two more at its sides): terrain, a rock or a wall that
## stops a ray counts fully, a tree trunk only a little (leaves and trunks dull a sound, they do not wall it off). The
## result, 0 (heard in the open) to 1 (behind a hill), lowers the level and picks a low-passed bus (see AmbienceBuses).
## The ambience measures its few sources again every half second; the combat sounds (CombatAudio) are measured by cell
## and remembered for a moment, so that 150 soldiers cost no more than the budget.
## Presentation only: it casts rays and reads their hits.

var settings: OcclusionSettings
## A node of the world whose physics space is the one measured.
var anchor: Node3D
## Height of the ground at (x, z) (a Callable taking a Vector2): with it, the occlusion of the ground is graded by the relief that rises over
## the line; without, any hit of the ground is full.
var height_fn: Callable = Callable()

## Counters of the cost, for the benches and the tests.
var rays_total: int = 0
## Rays spent in this physics tick by the ambience and by the combat sounds: each has its own budget, so a big fight
## cannot starve the birds of their measure.
var rays_this_tick: int = 0
var combat_rays_this_tick: int = 0
var measures: int = 0
## Of which the combat sounds' (the rest are the ambience's own sources).
var combat_measures: int = 0
var cache_hits: int = 0
var denied: int = 0
var usec: int = 0

var _query := PhysicsRayQueryParameters3D.new()
var _cache: Dictionary[int, Vector2] = {}
var _lateral := Vector3.ZERO


func _init(ambience: OcclusionSettings, world_anchor: Node3D) -> void:
	settings = ambience
	anchor = world_anchor
	_query.collide_with_areas = false
	_query.collide_with_bodies = true
	_query.hit_from_inside = false


## To call once per physics tick: the budget is per tick.
func begin_tick() -> void:
	rays_this_tick = 0
	combat_rays_this_tick = 0


func has_budget(rays: int = 3, combat: bool = false) -> bool:
	if combat:
		return combat_rays_this_tick + rays <= settings.combat_ray_budget_per_tick
	return rays_this_tick + rays <= settings.ray_budget_per_tick


func _space() -> PhysicsDirectSpaceState3D:
	if anchor == null or not anchor.is_inside_tree():
		return null
	var world := anchor.get_world_3d()
	return world.direct_space_state if world != null else null


## 0..1: the occlusion of `source` heard from `listener`. Returns -1.0 when there is no space or no budget (the caller keeps
## what it had). Costs three rays, up to three more over trunks.
func measure(listener: Vector3, source: Vector3, combat: bool = false) -> float:
	var space := _space()
	if space == null or not has_budget(3, combat):
		if space != null:
			denied += 1
		return -1.0 if space != null else 0.0
	var started := Time.get_ticks_usec()
	var direction := source - listener
	var flat := Vector3(direction.x, 0.0, direction.z)
	_lateral = Vector3(-flat.z, 0.0, flat.x).normalized() * settings.spread if flat.length_squared() > 0.0001 else Vector3.RIGHT * settings.spread
	var main := _ray(space, listener, source, combat)
	var left := _ray(space, listener, source + _lateral, combat)
	var right := _ray(space, listener, source - _lateral, combat)
	measures += 1
	if combat:
		combat_measures += 1
	usec += Time.get_ticks_usec() - started
	return clampf(main * 0.5 + left * 0.25 + right * 0.25, 0.0, 1.0)


## What one ray meets: 1 for the world, `trunk_occlusion` for a trunk, 0 for nothing. A trunk does not end the look: the
## ray is cast again over the relief alone (one more ray, counted), and the stronger of the two wins, so that a trunk in
## front of the listener cannot hide the hill behind it.
func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, combat: bool) -> float:
	_count_ray(combat)
	_query.from = from
	_query.to = to
	_query.collision_mask = settings.world_mask | settings.trunk_mask
	var hit := space.intersect_ray(_query)
	if hit.is_empty():
		return 0.0
	var collider: Variant = hit.get("collider")
	if not (collider is TreeColliders):
		return _ground_occlusion(from, to, hit["position"] as Vector3)
	if not has_budget(1, combat):
		# No ray left for the second look: the trunk's share (the weaker of the two answers).
		return settings.trunk_occlusion
	_count_ray(combat)
	_query.collision_mask = settings.world_mask
	var again := space.intersect_ray(_query)
	if again.is_empty():
		return settings.trunk_occlusion
	return _ground_occlusion(from, to, again["position"] as Vector3)


## 1 for a wall or a rock, else the share of `relief_full_excess` that the ground rises over the line (0 at a graze).
func _ground_occlusion(from: Vector3, to: Vector3, point: Vector3) -> float:
	if not height_fn.is_valid() or settings.relief_full_excess <= 0.0:
		return 1.0
	if absf(point.y - float(height_fn.call(Vector2(point.x, point.z)))) > settings.relief_ground_tolerance:
		return 1.0
	var excess := 0.0
	for i in range(1, settings.relief_samples + 1):
		var p := from.lerp(to, float(i) / float(settings.relief_samples + 1))
		excess = maxf(excess, float(height_fn.call(Vector2(p.x, p.z))) - p.y)
	return clampf(excess / settings.relief_full_excess, 0.0, 1.0)


func _count_ray(combat: bool) -> void:
	if combat:
		combat_rays_this_tick += 1
	else:
		rays_this_tick += 1
	rays_total += 1


## Combat sounds: the occlusion of a sound at `position`, from the cache of its cell when it is fresh, else measured while
## the budget lasts, else 0 (nothing is hidden what was not measured). `now_msec` is the hub's clock.
func combat(listener: Vector3, position: Vector3, now_msec: int) -> float:
	if listener.distance_squared_to(position) < settings.min_distance * settings.min_distance:
		return 0.0
	var cell := settings.combat_cell
	var key := _cell_key(position, cell) * 31 + _cell_key(listener, cell * 2.0)
	var entry: Vector2 = _cache.get(key, Vector2(-1.0, 0.0))
	if entry.x >= 0.0 and float(now_msec) < entry.y:
		cache_hits += 1
		return entry.x
	var value := measure(listener, position + Vector3(0.0, 1.0, 0.0), true)
	if value < 0.0:
		return entry.x if entry.x >= 0.0 else 0.0
	_cache[key] = Vector2(value, float(now_msec) + settings.combat_cache_seconds * 1000.0)
	if _cache.size() > 1024:
		_prune(now_msec)
	return value


func _prune(now_msec: int) -> void:
	for key: int in _cache.keys():
		if float(now_msec) >= _cache[key].y:
			_cache.erase(key)


static func _cell_key(p: Vector3, cell: float) -> int:
	var x := floori(p.x / cell) + 4096
	var y := floori(p.y / cell) + 64
	var z := floori(p.z / cell) + 4096
	return (x << 24) ^ (z << 8) ^ y


func clear_cache() -> void:
	_cache.clear()
