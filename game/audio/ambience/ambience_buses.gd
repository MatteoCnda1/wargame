class_name AmbienceBuses
extends RefCounted
## The names of the buses and the occlusion levels (docs/TECH.md 5.12).
##
## Each of SFX, Voice and Ambient has two low-passed twins that send into it (so its reverb and its ducking still apply):
## "Muffled" (heard behind trees or past a corner) and "Blocked" (behind a hill or a wall). A source picks its bus from its
## occlusion; Godot has no filter per player, so the low-pass is a bus.

enum Level { CLEAR, MUFFLED, BLOCKED }

const SFX: StringName = &"SFX"
const VOICE: StringName = &"Voice"
const AMBIENT: StringName = &"Ambient"
const MUSIC: StringName = &"Music"
const UI: StringName = &"UI"

const SUFFIX_MUFFLED: String = "Muffled"
const SUFFIX_BLOCKED: String = "Blocked"


## The bus of `base` for an occlusion level.
static func bus_for(base: StringName, level: int) -> StringName:
	match level:
		Level.MUFFLED:
			return StringName(String(base) + SUFFIX_MUFFLED)
		Level.BLOCKED:
			return StringName(String(base) + SUFFIX_BLOCKED)
	return base


## The level of an occlusion value with hysteresis: a source changes level only when it goes `hysteresis` past the limit.
static func level_for(occlusion: float, previous: int, settings: AmbienceSettings) -> int:
	var muffled := settings.muffled_from
	var blocked := settings.blocked_from
	var h := settings.occlusion_hysteresis
	match previous:
		Level.CLEAR:
			if occlusion >= blocked + h:
				return Level.BLOCKED
			if occlusion >= muffled + h:
				return Level.MUFFLED
			return Level.CLEAR
		Level.MUFFLED:
			if occlusion >= blocked + h:
				return Level.BLOCKED
			if occlusion < muffled - h:
				return Level.CLEAR
			return Level.MUFFLED
		_:
			if occlusion < blocked - h:
				return Level.MUFFLED if occlusion >= muffled - h else Level.CLEAR
			return Level.BLOCKED


## Level (dB) of the occlusion, on top of the bus filter: occlusion 0 = 0 dB, 1 = settings.occlusion_db.
static func attenuation_db(occlusion: float, settings: AmbienceSettings) -> float:
	return settings.occlusion_db * clampf(occlusion, 0.0, 1.0)


## Loads the project's bus layout when the tree has not (a `--script` run does not load it): without the layout the buses do
## not exist and every player would fall back to Master.
static func ensure_layout() -> void:
	if AudioServer.get_bus_index(SFX) != -1 and AudioServer.get_bus_index(StringName(String(SFX) + SUFFIX_MUFFLED)) != -1:
		return
	var path: String = ProjectSettings.get_setting(&"audio/buses/default_bus_layout", "res://default_bus_layout.tres")
	var layout := load(path) as AudioBusLayout
	if layout != null:
		AudioServer.set_bus_layout(layout)
