class_name TroopField
extends RefCounted
## Where soldiers walk, from their footsteps: a count per cell of the map with a short memory, read as "how many men are
## here" and "how fast". The birds of the ambience fall silent and take off before a marching troop (BirdChorus.troop_passes),
## and the carrion birds leave a place when men come near (CarrionField).
##
## Not a noise of the fight: it feeds nothing of the battle ducking. Presentation only: it is filled by the footstep signal of
## the hub (CombatAudio.footstep_made) and never read by the simulation.

## A group of men found by `clusters()`.
class Cluster extends RefCounted:
	var centre := Vector3.ZERO
	## Men over the 3 x 3 cells around the centre (a fraction when they were seen a moment ago).
	var soldiers: float = 0.0
	## 0 (all at a walk) .. 1 (all running).
	var run_share: float = 0.0
	## Distance (m) the troop disturbs the birds from.
	var radius: float = 0.0

var settings: AmbienceSettings
## Per cell (Vector2i): {score: weighted steps, run: weighted steps of runners, sum: Vector3 weighted positions, time: last update}.
var _cells: Dictionary[Vector2i, Dictionary] = {}


func _init(ambience: AmbienceSettings) -> void:
	settings = ambience


func _cell_of(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / settings.troop_cell), floori(position.z / settings.troop_cell))


func _decay(time_now: float, since: float) -> float:
	return exp(-maxf(time_now - since, 0.0) / maxf(settings.troop_memory, 0.01))


## A footstep at `position` at `time` (the director's clock, s): `running` for a sprint, `crouching` for a sneak.
func add_step(position: Vector3, time_now: float, running: bool = false, crouching: bool = false) -> void:
	var weight := 1.0
	if running:
		weight = settings.troop_run_weight
	elif crouching:
		weight = settings.troop_crouch_weight
	var key := _cell_of(position)
	var cell: Dictionary = _cells.get(key, {})
	if cell.is_empty():
		cell = {"score": 0.0, "run": 0.0, "sum": Vector3.ZERO, "time": time_now}
		_cells[key] = cell
	var k := _decay(time_now, float(cell["time"]))
	cell["score"] = float(cell["score"]) * k + weight
	cell["run"] = float(cell["run"]) * k + (weight if running else 0.0)
	cell["sum"] = (cell["sum"] as Vector3) * k + position * weight
	cell["time"] = time_now


## The men a cell holds now: its decayed score as a rate of steps per second, over the steps one man takes.
func _soldiers(cell: Dictionary, time_now: float) -> float:
	var score := float(cell["score"]) * _decay(time_now, float(cell["time"]))
	return score / maxf(settings.troop_memory, 0.01) / maxf(settings.troop_steps_per_second, 0.01)


## Men within `radius` of `position` (a fraction for steps heard a moment ago): what the carrion birds flee from.
func soldiers_near(position: Vector3, radius: float, time_now: float) -> float:
	var total := 0.0
	var reach := ceili(radius / settings.troop_cell) + 1
	var centre := _cell_of(position)
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			var cell: Dictionary = _cells.get(Vector2i(centre.x + dx, centre.y + dz), {})
			if cell.is_empty():
				continue
			var score := float(cell["score"]) * _decay(time_now, float(cell["time"]))
			if score <= 0.0:
				continue
			var at := (cell["sum"] as Vector3) / maxf(float(cell["score"]), 0.0001)
			if at.distance_to(position) <= radius:
				total += _soldiers(cell, time_now)
	return total


## The groups of men now, the biggest first (at most `troop_max_clusters`), with the distance each disturbs the birds from.
## Forgets the cells nobody has walked in for a while.
func clusters(time_now: float) -> Array[Cluster]:
	var live: Dictionary[Vector2i, float] = {}
	for key: Vector2i in _cells.keys():
		var cell := _cells[key]
		var soldiers := _soldiers(cell, time_now)
		if soldiers < 0.02:
			_cells.erase(key)
			continue
		live[key] = soldiers
	var out: Array[Cluster] = []
	for key: Vector2i in live:
		var total := 0.0
		var run := 0.0
		var steps := 0.0
		var sum := Vector3.ZERO
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var other := Vector2i(key.x + dx, key.y + dz)
				if not live.has(other):
					continue
				var cell := _cells[other]
				var k := _decay(time_now, float(cell["time"]))
				total += live[other]
				run += float(cell["run"]) * k
				steps += float(cell["score"]) * k
				sum += (cell["sum"] as Vector3) * k
		# Only the busiest cell of its neighbourhood reports it (a column across several cells is one cluster).
		var busiest := true
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var other := Vector2i(key.x + dx, key.y + dz)
				if other != key and live.has(other) and (live[other] > live[key] or (live[other] == live[key] and (other.x > key.x or (other.x == key.x and other.y > key.y)))):
					busiest = false
		if not busiest or total < settings.troop_min_soldiers or steps <= 0.0:
			continue
		var cluster := Cluster.new()
		cluster.centre = sum / steps
		cluster.soldiers = total
		cluster.run_share = clampf(run / steps, 0.0, 1.0)
		cluster.radius = minf(settings.troop_radius_one * pow(maxf(total, 1.0), settings.troop_radius_exponent) \
				* (1.0 + settings.troop_run_radius_gain * cluster.run_share), settings.troop_radius_max)
		out.append(cluster)
	out.sort_custom(func(a: Cluster, b: Cluster) -> bool: return a.radius > b.radius or (a.radius == b.radius and a.centre.x < b.centre.x))
	if out.size() > settings.troop_max_clusters:
		out.resize(settings.troop_max_clusters)
	return out
