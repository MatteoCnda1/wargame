class_name AmbienceSoundSet
extends Resource
## The sounds of a map's ambience: loops for the beds and the followers, bird species, the take-off cues.
## Built from the files of assets/audio/ambience/ (docs/ASSET_PIPELINE.md 6.2); levels are those of the files (-20 LUFS).

@export_group("Wind (loops)")
## Low rumble of the steady wind.
@export var wind_body: AudioStream
## Whistling swell of the gusts.
@export var wind_gust: AudioStream
## High hiss of the grass and the small leaves.
@export var wind_hiss: AudioStream
@export var wind_body_trim_db: float = 0.0
@export var wind_gust_trim_db: float = 0.0
@export var wind_hiss_trim_db: float = 0.0

@export_group("Forest (loop)")
## Leaves of a canopy in the wind.
@export var canopy: AudioStream
@export var canopy_trim_db: float = 0.0

@export_group("River (loops)")
## The deep, calm flow, and the shallow white water of a ford.
@export var river_calm: AudioStream
@export var river_rapids: AudioStream
@export var river_calm_trim_db: float = 0.0
@export var river_rapids_trim_db: float = 0.0

@export_group("Horses")
## The sounds of the horse lines (played by the CombatAudio hub, not by the director).
@export var horses: HorseSoundSet

@export_group("Birds")
@export var birds: Array[BirdSpecies] = []
## The take-off: a clatter of wings (variants) and the alarm calls (BirdSpecies with `alarm`).
@export var wing_clatter: Array[AudioStream] = []
@export var wing_clatter_db: float = -6.0


func song_species() -> Array[BirdSpecies]:
	var out: Array[BirdSpecies] = []
	for species in birds:
		if not species.alarm and not species.calls.is_empty():
			out.append(species)
	return out


func alarm_species() -> Array[BirdSpecies]:
	var out: Array[BirdSpecies] = []
	for species in birds:
		if species.alarm and not species.calls.is_empty():
			out.append(species)
	return out
