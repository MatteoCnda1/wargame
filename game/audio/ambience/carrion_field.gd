class_name CarrionField
extends RefCounted
## Crows on the dead (docs/TECH.md 5.12). After a fight has calmed, carrion crows and ravens gather near the bodies, a few at
## first and then more, and call from their perches; they fly off when a fight starts again near them or when men come close.
##
## Purely audio: nothing is displayed, no bird exists in the world. A group of bodies is a SITE; each bird of a site is a FIXED
## emitter (a perch drawn once around the site: on the ground, feeding, or up in a tree) that calls through BirdChorus.play_fixed
## in a pool of its own. The sound hears about the dead through the hub's `body_changed` (a death, and the body leaving: the
## unit freed or put back on its feet), about the fight through the noises, and about men through the steps (TroopField).
##
## Why a class of its own and not the chorus's ring: the chorus draws its places around the listener and silences those near a
## recent death (NoiseMemory: a death marks 130 m around it for minutes), while the crows must be exactly there, so they do not
## look at that memory but at their own: the last noise of the fight near the site. They have their own random generator, so the
## songbirds' draws do not depend on them.
## Presentation only: it reads what the hub reports and never touches the simulation.

signal gathered(position: Vector3, count: int)
signal scattered(position: Vector3, count: int, cause: StringName)

## A bird on its perch.
class Bird extends RefCounted:
	var species: BirdSpecies
	var perch := Vector3.ZERO
	var next_call: float = 0.0

## A group of bodies and the birds on them.
class Site extends RefCounted:
	var id: int = 0
	var centre := Vector3.ZERO
	var bodies: Dictionary[int, Vector3] = {}
	## When the last noise of the fight was heard near the site (s of the director's clock).
	var last_fight: float = 0.0
	## Birds are not back before this time (after they were scared).
	var return_at: float = 0.0
	var next_arrival: float = 0.0
	var birds: Array[Bird] = []
	## The living men near the site and when they were last counted (s of the director's clock).
	var men_near: float = 0.0
	var men_checked: float = -1000.0

var settings: AmbienceSettings
var chorus: BirdChorus
var troops: TroopField
## Living men within a radius of a position (the hub's list of units); empty: only the steps tell where men are.
var living_near: Callable = Callable()
var rng := RandomNumberGenerator.new()
var sites: Array[Site] = []
## Every arrival, call and take-off: {time, kind: &"arrive"/&"call"/&"scatter", site, position, species, cause}. For the tests.
var log: Array[Dictionary] = []
var max_logged: int = 512

var _species: Array[BirdSpecies] = []
var _body_site: Dictionary[int, Site] = {}
var _next_id: int = 1


func _init(ambience: AmbienceSettings, sounds: AmbienceSoundSet, birds: BirdChorus, soldiers: TroopField) -> void:
	settings = ambience
	chorus = birds
	troops = soldiers
	rng.seed = settings.seed + 7
	if sounds != null:
		for species in sounds.birds:
			if species.scavenger and not species.calls.is_empty():
				_species.append(species)


## Total of the birds on all sites.
func bird_count() -> int:
	var count := 0
	for site in sites:
		count += site.birds.size()
	return count


func body_count() -> int:
	return _body_site.size()


## A body lies at `position` (a death, at `time`). The death is also the end of the calm of its site.
func add_body(id: int, position: Vector3, time: float) -> void:
	remove_body(id, time)
	var site := _nearest_site(position)
	if site == null:
		site = Site.new()
		site.id = _next_id
		_next_id += 1
		site.last_fight = time
		site.return_at = 0.0
		sites.append(site)
	site.bodies[id] = position
	_body_site[id] = site
	site.last_fight = maxf(site.last_fight, time)
	_recentre(site)
	if not site.birds.is_empty():
		_scatter(site, time, &"death")


## The body is gone (freed, or the unit is back on its feet).
func remove_body(id: int, time: float) -> void:
	var site: Site = _body_site.get(id)
	if site == null:
		return
	_body_site.erase(id)
	site.bodies.erase(id)
	if site.bodies.is_empty():
		if not site.birds.is_empty():
			_scatter(site, time, &"gone")
		sites.erase(site)
		return
	_recentre(site)


func _recentre(site: Site) -> void:
	var sum := Vector3.ZERO
	for position: Vector3 in site.bodies.values():
		sum += position
	site.centre = sum / float(maxi(site.bodies.size(), 1))


func _nearest_site(position: Vector3) -> Site:
	var best: Site = null
	var best_distance := settings.carrion_cluster_radius
	for site in sites:
		var d := site.centre.distance_to(position)
		if d <= best_distance:
			best_distance = d
			best = site
	return best


## A noise of the fight at `position`: the calm of the sites near it starts again, and the birds close to it leave.
func note_fight(position: Vector3, time: float) -> void:
	for site in sites:
		var d := site.centre.distance_to(position)
		if d <= settings.carrion_fight_radius:
			site.last_fight = time
		if d <= settings.carrion_scare_radius and not site.birds.is_empty():
			_scatter(site, time, &"fight")


## How many birds a site holds in the end: one, and one more for each `carrion_bodies_per_bird` bodies.
func target_birds(site: Site) -> int:
	if site.bodies.is_empty():
		return 0
	return clampi(1 + int(float(site.bodies.size()) / maxf(settings.carrion_bodies_per_bird, 0.1)), 0, settings.carrion_max_birds)


## Advances by one step at `time` (the director's clock): arrivals, calls, flight from men.
func step(time: float, listener: Vector3) -> void:
	for site in sites.duplicate():
		if not site.birds.is_empty() and _men_near(site, time) >= settings.carrion_flee_soldiers:
			_scatter(site, time, &"approach")
			continue
		if time - site.last_fight >= settings.carrion_delay and time >= site.return_at and not _species.is_empty():
			# No crow lands while men are still about (it would fly off at once and wait `carrion_return_delay` for nothing).
			if site.birds.size() < target_birds(site) and time >= site.next_arrival and _men_near(site, time) < settings.carrion_flee_soldiers:
				_arrive(site, time)
		for bird in site.birds:
			if time >= bird.next_call:
				bird.next_call = time + rng.randf_range(settings.carrion_call_interval.x, settings.carrion_call_interval.y)
				var draws := [rng.randf(), rng.randf(), rng.randf()]
				if chorus != null and chorus.play_fixed(bird.species, bird.perch, listener, draws[0], draws[1], draws[2], settings.carrion_call_db):
					_log(time, &"call", site, bird.perch, bird.species.species_name, &"")


## The men about a site: those whose steps were heard a moment ago, or the living men standing there (counted every
## `carrion_presence_interval` s), whichever is more.
func _men_near(site: Site, time: float) -> float:
	var men := 0.0 if troops == null else troops.soldiers_near(site.centre, settings.carrion_flee_radius, time)
	if living_near.is_valid():
		if time - site.men_checked >= settings.carrion_presence_interval:
			site.men_checked = time
			site.men_near = float(living_near.call(site.centre, settings.carrion_flee_radius)) * settings.carrion_men_weight
		men = maxf(men, site.men_near)
	return men


func _arrive(site: Site, time: float) -> void:
	var species := _pick_species(rng.randf())
	var angle := rng.randf() * TAU
	var radius := lerpf(settings.carrion_perch_min_radius, settings.carrion_spread, sqrt(rng.randf()))
	var wants_ground := rng.randf() < settings.carrion_ground_share
	var height_draw := rng.randf()
	var next_call := time + rng.randf_range(settings.carrion_first_call.x, settings.carrion_first_call.y)
	var bird := Bird.new()
	bird.species = species
	var spot := Vector2(site.centre.x + cos(angle) * radius, site.centre.z + sin(angle) * radius)
	var ground: float = site.centre.y
	var in_trees := false
	if chorus != null and chorus.field != null:
		ground = float(chorus.field.height_fn.call(spot))
		in_trees = chorus.field.forest_density(spot) >= settings.carrion_tree_min_density
	# A bird perches high only where there are trees (on the plain, where men fight, it stands on the ground).
	var on_ground := wants_ground or not in_trees
	var height_range := settings.carrion_ground_height if on_ground else settings.carrion_tree_height
	var height := lerpf(height_range.x, height_range.y, height_draw)
	bird.perch = Vector3(site.centre.x + cos(angle) * radius, ground + height, site.centre.z + sin(angle) * radius)
	bird.next_call = next_call
	site.birds.append(bird)
	site.next_arrival = time + settings.carrion_arrival_interval
	_log(time, &"arrive", site, bird.perch, species.species_name, &"")
	gathered.emit(site.centre, site.birds.size())


func _pick_species(draw: float) -> BirdSpecies:
	var total := 0.0
	for species in _species:
		total += species.weight
	var target := draw * total
	var acc := 0.0
	for species in _species:
		acc += species.weight
		if target <= acc:
			return species
	return _species[_species.size() - 1]


## All the birds of a site fly off, one after the other; they are not back before `carrion_return_delay` has passed.
func _scatter(site: Site, time: float, cause: StringName) -> void:
	var count := site.birds.size()
	if count == 0:
		return
	for bird in site.birds:
		var delay := rng.randf_range(0.0, settings.carrion_flush_spread)
		var draw := rng.randf()
		var pitch := rng.randf()
		if chorus != null:
			chorus.schedule_take_off(bird.perch, time + delay, draw, pitch, bird.species, true)
		_log(time, &"scatter", site, bird.perch, bird.species.species_name, cause)
	site.birds.clear()
	site.return_at = time + settings.carrion_return_delay
	site.next_arrival = site.return_at
	if cause == &"fight" or cause == &"death":
		site.last_fight = time
	scattered.emit(site.centre, count, cause)


func _log(time: float, kind: StringName, site: Site, position: Vector3, species: StringName, cause: StringName) -> void:
	if log.size() < max_logged:
		log.append({"time": time, "kind": kind, "site": site.id, "position": position, "species": species, "cause": cause})
