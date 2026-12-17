class_name AmbiencePlaces
extends RefCounted
## The reverb of the place: an AudioEffectReverb on each of SFX, Voice and Ambient, whose settings are a blend of the
## presets of the places the listener is in (open field, forest, the river bank, a cave). A blow rings dry on the plain,
## is swallowed by the trees, and rings in a cave.
## Presentation only: it moves the parameters of the bus effects and reads nothing from the simulation.

## Share of the wet signal of each bus (the Ambient beds get little: their own recording already has its space).
const WET_SCALE: Dictionary[StringName, float] = {&"SFX": 1.0, &"Voice": 1.0, &"Ambient": 0.3}

const REVERB_PROPERTIES: Array[StringName] = [&"room_size", &"damping", &"spread", &"hipass", &"dry", &"wet", &"predelay_msec", &"predelay_feedback"]

var settings: AmbienceSettings
## {bus: AudioEffectReverb}
var _effects: Dictionary[StringName, AudioEffectReverb] = {}
## The weights now (they glide toward the target): "open", "forest", "river", "cave", each 0..1, sum 1.
var weights: Dictionary[StringName, float] = {&"open": 1.0, &"forest": 0.0, &"river": 0.0, &"cave": 0.0}
var _target: Dictionary[StringName, float] = {&"open": 1.0, &"forest": 0.0, &"river": 0.0, &"cave": 0.0}
## The preset applied last (for the tests and the debug display).
var current := ReverbPreset.new()
## The settings of each bus reverb as they were before this map touched them: {bus: {property: value}}.
var _original: Dictionary[StringName, Dictionary] = {}


func _init(ambience: AmbienceSettings) -> void:
	settings = ambience
	for bus: StringName in WET_SCALE:
		var index := AudioServer.get_bus_index(bus)
		if index == -1:
			continue
		for effect_index: int in AudioServer.get_bus_effect_count(index):
			var reverb := AudioServer.get_bus_effect(index, effect_index) as AudioEffectReverb
			if reverb != null:
				_effects[bus] = reverb
				_original[bus] = _read(reverb)
				break
	apply_now()


func _read(reverb: AudioEffectReverb) -> Dictionary:
	var values := {}
	for key: StringName in REVERB_PROPERTIES:
		values[key] = reverb.get(key)
	return values


## Gives the bus reverbs back their settings from before the map (called when the ambience leaves the tree).
func restore() -> void:
	for bus: StringName in _effects:
		var values := _original[bus]
		for key: StringName in values:
			_effects[bus].set(key, values[key])


func has_reverb() -> bool:
	return not _effects.is_empty()


## The weights of the places for a listener, from the map: {open, forest, river, cave}, summing to 1.
func target_for(field: AmbienceField, position: Vector3) -> Dictionary[StringName, float]:
	var p := Vector2(position.x, position.z)
	var cave := field.enclosure(position)
	var forest := field.forest_density(p) * (1.0 - cave)
	var river := 0.0
	if field.river != null and field.river.is_valid():
		var d := field.river.nearest(p).distance
		river = (1.0 - smoothstep(settings.river_reverb_near, settings.river_reverb_far, d)) * (1.0 - cave)
	# The strongest of forest and river share the rest after the cave; what is left is the open field.
	var rest := 1.0 - cave
	var wf := forest * rest
	var wr := river * (rest - wf)
	var open := maxf(rest - wf - wr, 0.0)
	return {&"open": open, &"forest": wf, &"river": wr, &"cave": cave}


func set_target(target: Dictionary[StringName, float]) -> void:
	_target = target


## Moves the weights toward the target and writes the blend into the bus effects.
func step(delta: float) -> void:
	for key: StringName in weights:
		weights[key] = move_toward(weights[key], _target[key], settings.reverb_rate * delta)
	apply_now()


func apply_now() -> void:
	var total := 0.0
	for key: StringName in weights:
		total += weights[key]
	if total <= 0.0001:
		return
	var preset := _blend(total)
	current = preset
	for bus: StringName in _effects:
		var reverb := _effects[bus]
		var scale := WET_SCALE[bus]
		reverb.room_size = preset.room_size
		reverb.damping = preset.damping
		reverb.spread = preset.spread
		reverb.hipass = preset.hipass
		reverb.dry = preset.dry
		reverb.wet = preset.wet * scale
		reverb.predelay_msec = preset.predelay_ms
		reverb.predelay_feedback = preset.predelay_feedback


func _blend(total: float) -> ReverbPreset:
	var out := ReverbPreset.new()
	out.room_size = 0.0
	out.damping = 0.0
	out.spread = 0.0
	out.wet = 0.0
	out.dry = 0.0
	out.hipass = 0.0
	out.predelay_ms = 0.0
	out.predelay_feedback = 0.0
	var presets: Dictionary[StringName, ReverbPreset] = {
		&"open": settings.reverb_open, &"forest": settings.reverb_forest,
		&"river": settings.reverb_river, &"cave": settings.reverb_cave}
	for key: StringName in presets:
		var preset := presets[key]
		if preset == null:
			continue
		var w: float = weights[key] / total
		out.room_size += preset.room_size * w
		out.damping += preset.damping * w
		out.spread += preset.spread * w
		out.wet += preset.wet * w
		out.dry += preset.dry * w
		out.hipass += preset.hipass * w
		out.predelay_ms += preset.predelay_ms * w
		out.predelay_feedback += preset.predelay_feedback * w
	return out
