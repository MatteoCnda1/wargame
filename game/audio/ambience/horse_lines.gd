class_name HorseLines
extends RefCounted
## The horses kept behind each army (docs/TECH.md 5.12). Men-at-arms of the XIVth century fought on foot (Crecy, Poitiers,
## Azincourt) and their mounts stood together behind the lines: calm, they snort, paw the ground and jingle their harness; when
## the fighting is near or strong they get uneasy, neigh, stamp and call more often. Purely audio: nothing is displayed.
##
## The places are data of the map (AmbienceSettings.horse_lines: HorseLine); the sounds are unit sounds and are played by the
## CombatAudio hub in its own categories, at a low priority (a fighter's voice takes the slot first). The agitation of a line
## is driven toward the intensity of the fight in earshot (loudness and nearness, fading) and falls again over `horse_calm_seconds`; a line sounds only while its army is on the field.
## Presentation only: it reads the noises and never touches the simulation. Its own random generator (the birds' draws do not
## depend on the horses).

## One line and what it is feeling now.
class Line extends RefCounted:
	var data: HorseLine
	var centre := Vector3.ZERO
	## 0 (calm) .. 1 (frightened).
	var agitation: float = 0.0
	## The fight heard lately, by loudness and nearness (it fades); what the agitation is driven toward comes from it.
	var intensity: float = 0.0
	## 1 when men of another army stand on the line (it is being overrun), checked now and then.
	var danger: float = 0.0
	var present: bool = true
	var checked: float = -1000.0

var settings: AmbienceSettings
var sounds: HorseSoundSet
var hub: CombatAudio
var height_fn: Callable = func(_p: Vector2) -> float: return 0.0
var rng := RandomNumberGenerator.new()
var lines: Array[Line] = []
## Every sound asked of the hub: {time, army, kind, position, agitation, played}. For the tests.
var events: Array[Dictionary] = []
var max_logged: int = 512


func _init(ambience: AmbienceSettings, horse_sounds: HorseSoundSet, combat_hub: CombatAudio, height: Callable) -> void:
	settings = ambience
	sounds = horse_sounds
	hub = combat_hub
	height_fn = height
	rng.seed = settings.seed + 11
	for data in settings.horse_lines:
		var line := Line.new()
		line.data = data
		line.centre = Vector3(data.position.x, float(height_fn.call(data.position)), data.position.y)
		lines.append(line)


func is_active() -> bool:
	return sounds != null and not lines.is_empty()


## A noise of the fight at `position` (loudness 0..1.5): the lines in earshot feel it, the closer the more.
func note_fight(position: Vector3, loudness: float) -> void:
	for line in lines:
		var d := Vector2(position.x - line.centre.x, position.z - line.centre.z).length()
		if d > settings.horse_hear_radius:
			continue
		line.intensity += loudness * pow(1.0 - d / settings.horse_hear_radius, settings.horse_distance_exponent)


## What the line is driven toward (0..1): the intensity of the fight heard lately, or full when men of another army are on it.
func target_agitation(line: Line) -> float:
	var heard := 1.0 - exp(-line.intensity / maxf(settings.horse_intensity_scale, 0.01))
	return maxf(heard, line.danger)


## Mean seconds between two sounds of a line now: between a calm mean and an agitated one, shorter with more horses.
func _mean_interval(line: Line) -> float:
	var mean := lerpf(settings.horse_calm_mean, settings.horse_agitated_mean, line.agitation)
	return mean * float(settings.horse_reference_horses) / float(maxi(line.data.horses, 1))


func step(delta: float, now: float) -> void:
	if not is_active():
		return
	for line in lines:
		_look_around(line, now)
		if not line.present:
			line.intensity = 0.0
			line.agitation = 0.0
			continue
		line.intensity *= exp(-delta / maxf(settings.horse_noise_memory, 0.1))
		var target := target_agitation(line)
		if target > line.agitation:
			line.agitation = minf(line.agitation + delta / maxf(settings.horse_rise_seconds, 0.1), target)
		else:
			line.agitation = maxf(line.agitation - delta / maxf(settings.horse_calm_seconds, 0.1), target)
		# A Poisson process whose rate follows the agitation (one draw a step and line, so that a fright changes the pace at once).
		var chance := 1.0 - exp(-delta / maxf(_mean_interval(line), 0.05))
		if rng.randf() < chance:
			_make_sound(line, now)


## Is the army of the line on the field, and are the others on the line? Looked at every `horse_presence_interval` s.
func _look_around(line: Line, now: float) -> void:
	if hub == null or now - line.checked < settings.horse_presence_interval:
		return
	line.checked = now
	line.present = not settings.horse_need_army or hub.army_present(line.data.army_id)
	line.danger = 1.0 if line.present and hub.count_living_near(line.centre, settings.horse_danger_radius, line.data.army_id, true) > 0 else 0.0


func _make_sound(line: Line, now: float) -> void:
	# The same draws whatever happens: kind, place, pitch, level.
	var kind_draw := rng.randf()
	var angle := rng.randf() * TAU
	var radius := line.data.radius * sqrt(rng.randf())
	var pitch_draw := rng.randf()
	var db_draw := rng.randf()
	var kind := _pick_kind(line.agitation, kind_draw)
	var role := sounds.role(kind)
	if role == null:
		return
	var p := Vector2(line.data.position.x + cos(angle) * radius, line.data.position.y + sin(angle) * radius)
	var position := Vector3(p.x, float(height_fn.call(p)) + settings.horse_height, p.y)
	# An uneasy horse is a little higher and louder.
	var pitch := lerpf(settings.horse_calm_pitch_low, 1.0 + settings.horse_agitated_pitch, pitch_draw * (1.0 - settings.horse_pitch_by_agitation) + line.agitation * settings.horse_pitch_by_agitation)
	var extra_db := lerpf(settings.horse_level_jitter_db.x, settings.horse_level_jitter_db.y, db_draw) + settings.horse_agitated_db * line.agitation
	var player := hub.request(role, position, extra_db, pitch, false, 0.0, null) if hub != null else null
	if events.size() < max_logged:
		events.append({"time": now, "army": line.data.army_id, "kind": kind, "position": position, "agitation": line.agitation, "played": player != null})


## The kind of sound by the draw: the calm weights and the agitated ones, blended by the agitation.
func _pick_kind(agitation: float, draw: float) -> StringName:
	var total := 0.0
	var weights: Array[float] = []
	for i in HorseSoundSet.KINDS.size():
		var w := lerpf(settings.horse_calm_weights[i], settings.horse_agitated_weights[i], agitation)
		weights.append(w)
		total += w
	var target := draw * total
	var acc := 0.0
	for i in weights.size():
		acc += weights[i]
		if target <= acc:
			return HorseSoundSet.KINDS[i]
	return HorseSoundSet.KINDS[0]
