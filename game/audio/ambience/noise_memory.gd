class_name NoiseMemory
extends RefCounted
## What the birds remember: where the loud noises of the fight were and when. A bird near a recent noise keeps silent;
## it comes back slowly, so a fight silences a whole stretch of country for a long time after it has gone quiet.
##
## Disturbance at a place = max over the noises of: how close (full within half the alarm radius, none beyond it, the
## radius growing with the loudness) times how recent (full for `noise_hold` seconds, then falling to nothing over
## `noise_return`). Bounded: `noise_capacity` events, two nearby noises are one event.
## Presentation only: it is filled by the noise signal of the hub and never read by the simulation.

var settings: AmbienceSettings
## Each: {position: Vector3, loudness: float, time: float}
var events: Array[Dictionary] = []
## How long a noise stays at full strength, then takes to fade out (s). The memory of the fight uses the settings'
## `noise_hold` and `noise_return`; the one of passing troops has shorter ones (birds come back soon after a column has passed).
var hold: float = 0.0
var return_time: float = 0.0


func _init(ambience: AmbienceSettings, hold_seconds: float = -1.0, return_seconds: float = -1.0) -> void:
	settings = ambience
	hold = hold_seconds if hold_seconds >= 0.0 else settings.noise_hold
	return_time = return_seconds if return_seconds >= 0.0 else settings.noise_return


## Remembers a noise at `position` made at `time` (the director's clock, s).
func add(position: Vector3, loudness: float, time: float) -> void:
	for event in events:
		if (event["position"] as Vector3).distance_squared_to(position) <= settings.noise_merge * settings.noise_merge:
			event["position"] = position
			event["loudness"] = maxf(float(event["loudness"]) * _recency(time - float(event["time"])), loudness)
			event["time"] = time
			return
	if events.size() >= settings.noise_capacity:
		# The oldest and quietest memory goes.
		var worst := 0
		var worst_score := INF
		for i in events.size():
			var score := float(events[i]["loudness"]) * _recency(time - float(events[i]["time"]))
			if score < worst_score:
				worst_score = score
				worst = i
		events.remove_at(worst)
	events.append({"position": position, "loudness": loudness, "time": time})


## 1 while a noise is fresh, then 0 after the hold and the return.
func _recency(age: float) -> float:
	return 1.0 - clampf((age - hold) / maxf(return_time, 0.01), 0.0, 1.0)


## 0 (calm) .. 1 (the birds are silent) at a place and a time.
func disturbance(position: Vector3, time: float) -> float:
	var worst := 0.0
	for event in events:
		var recency := _recency(time - float(event["time"]))
		if recency <= 0.0:
			continue
		var radius := settings.noise_radius * float(event["loudness"])
		var distance := (event["position"] as Vector3).distance_to(position)
		var nearness := 1.0 - smoothstep(radius * 0.5, radius, distance)
		worst = maxf(worst, nearness * recency)
	return worst


## Forgets the noises that no longer matter (cheap: called every few seconds).
func prune(time: float) -> void:
	for i in range(events.size() - 1, -1, -1):
		if _recency(time - float(events[i]["time"])) <= 0.0:
			events.remove_at(i)
