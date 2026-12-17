class_name AmbienceSettings
extends Resource
## Every number of the ambience of a map (docs/TECH.md 5.12): wind, river, forest, birds, occlusion and the reverb of
## the places. The values live in a .tres (game/data/audio/ambience_battle_01.tres), never in the code.
## Decibels are relative to the normalized files (-20 LUFS), like SoundRole.volume_db.

## Seed of every random choice of the ambience (bird calls, their places): the same seed, the same path of the
## listener and the same noises give the same birds.
@export var seed: int = 20261216

@export_group("Map analysis")
## Side of a cell of the forest density grid (m).
@export var cell_size: float = 16.0
## A tree counts for the canopy when its trunk is at least this tall (m): stumps and bushes make no leaf noise.
@export var canopy_min_height: float = 4.0
## Trees per cell that make a full forest (density 1).
@export var trees_per_cell_full: float = 2.0
## Blur radius (m) of the density heard from under the trees, and of the canopy heard from a distance.
@export var forest_blur: float = 14.0
@export var canopy_blur: float = 48.0
## Exposure of the wind: the listener's height above the mean height of a ring of this radius (m), over `exposure_range`
## metres, makes 0..1 (a summit) or -1..0 (a hollow).
@export var exposure_radius: float = 70.0
@export var exposure_range: float = 12.0
## A cave: the listener counts as inside when more than `enclosure_depth` m under the ground, within the tunnel's half width
## plus `enclosure_margin` of its centre line; the edge is soft between `enclosure_edge` x and y of that half width.
@export var enclosure_depth: float = 0.8
@export var enclosure_margin: float = 2.0
@export var enclosure_edge: Vector2 = Vector2(0.6, 1.6)
@export var cave_default_width: float = 6.0

@export_group("Wind")
## Level (dB) of each wind layer at full force (force 1) and the force under which it is silent.
@export var wind_body_db: float = -9.0
@export var wind_gust_db: float = -10.0
@export var wind_hiss_db: float = -17.0
@export var wind_silent_force: float = 0.04
## Shape of the level against the force (1 = linear in amplitude; more = the calm stays quiet longer).
@export var wind_curve: float = 1.6
## The wind is multiplied by (1 + wind_exposure_gain * exposure) on a height (exposure > 0) and (1 + wind_hollow_gain *
## exposure) in a hollow (exposure < 0).
@export var wind_exposure_gain: float = 1.1
@export var wind_hollow_gain: float = 0.5
## The slope against the wind: on the side that faces it (the ground rises along the wind, measured over `wind_slope_distance` m
## each side) the wind at the ear is multiplied by up to (1 + windward_gain), in the lee of a height (the ground falls along
## the wind) by down to (1 - lee_shelter). A slope of `wind_slope_ref` (rise over run) counts for 1.
@export var wind_slope_distance: float = 30.0
@export var wind_slope_ref: float = 0.2
@export var wind_windward_gain: float = 0.6
@export var wind_lee_shelter: float = 0.55
## Headroom (dB): above its reference level (force 1 on the plain) the wind keeps getting louder, softly, up to this many dB
## (a ridge in a gale is louder than the plain in the same gale, and still does not clip the bus).
@export var wind_headroom_db: float = 4.0
## Shelter under the trees: the wind at the ear is multiplied by (1 - shelter * forest density).
@export var wind_forest_shelter: float = 0.7
## Wind in a cave mouth or a tunnel: attenuation (dB) at full enclosure.
@export var enclosed_db: float = -26.0
## How fast the layers follow their target (dB per second, up and down).
@export var layer_rate_db: float = 14.0
## Pitch of the gust layer at force 0 and 1 (a stronger wind whistles higher).
@export var wind_gust_pitch: Vector2 = Vector2(0.92, 1.1)

@export_group("River")
## A river sounds like a line, not a point: the level falls by this many dB each time the distance doubles
## (3 for a line source, 6 for a point), beyond `river_ref_distance`.
@export var river_db_per_doubling: float = 3.0
@export var river_ref_distance: float = 8.0
## Level (dB) of the calm flow and of the rapids at the reference distance.
@export var river_calm_db: float = -6.0
@export var river_rapids_db: float = -3.0
## Beyond this distance (m) from the water nothing is heard: the level also drops by `river_air_db_per_100m` each 100 m.
@export var river_max_distance: float = 240.0
@export var river_air_db_per_100m: float = 8.0
## The flow of the river, 0 (a trickle in a drought) to 1 (a spate): lifts the whole river by up to 14 dB and the rapids with it.
@export_range(0.0, 1.0) var river_flow: float = 0.6
## Spacing (m) along the river of the secondary emitters, and their level relative to the nearest one.
@export var river_spread: float = 38.0
@export var river_side_db: float = -4.5
## Depth (m) at and under which the water is white water (a ford) and over which it flows calm.
@export var river_rapids_depth: float = 0.55
@export var river_calm_depth: float = 1.6
## Pitch of a flowing river against its section: shallow and narrow babbles higher.
@export var river_pitch: Vector2 = Vector2(0.88, 1.08)
## Updates of the emitters' places per second (the places themselves glide: no doppler, no jump).
@export var river_update_hz: float = 8.0
@export var river_glide_speed: float = 60.0
## An emitter farther than this (m) from its new place jumps there (a camera cut) instead of gliding.
@export var emitter_jump_distance: float = 120.0
## Height (m) over the water of the emitter at the bank, and of the point the occlusion is measured to: the middle of the
## water, high enough that the sound passes over a bank of a metre or two (the river is not hidden by its own bank).
@export var river_emitter_height: float = 0.4
@export var river_probe_height: float = 1.8

@export_group("Forest")
## Level (dB) of the leaves at full canopy in a force-1 wind, and its curve.
@export var canopy_db: float = -5.0
@export var canopy_curve: float = 1.2
## Leaves rustle a little even with no wind.
@export var canopy_floor_force: float = 0.18
## The follower of the forest sits at the nearest dense cells; never closer than this (m).
@export var canopy_min_distance: float = 7.0
@export var canopy_search_radius: float = 130.0
@export var canopy_distance_db_per_doubling: float = 4.0

@export_group("Birds")
## Calls per minute at full activity in a lively place (a forest edge, calm all around).
@export var bird_calls_per_minute: float = 14.0
## Ring around the listener where birds are placed (m).
@export var bird_min_distance: float = 9.0
@export var bird_max_distance: float = 95.0
## Candidate places drawn for a call; the habitat weights pick one.
@export var bird_candidates: int = 7
## Habitat weight of: open ground, forest edge (density 0.2 to 0.6), deep forest, the river bank.
@export var bird_open_weight: float = 0.12
@export var bird_edge_weight: float = 1.0
@export var bird_forest_weight: float = 0.55
@export var bird_river_weight: float = 0.3
## Calls per minute fall to this share while the wind is at force 1 (birds sing less in a gale) and in a downpour.
@export var bird_wind_quiet: float = 0.5

@export_group("Noise and flight")
## A sound made by the fight: birds within `noise_radius * loudness` of it fall silent at once, for `noise_hold` seconds,
## then come back gradually over `noise_return` seconds (a long calm).
@export var noise_radius: float = 110.0
@export var noise_hold: float = 35.0
@export var noise_return: float = 110.0
## The memory of the noises forgets the ones that no longer matter this often (s).
@export var noise_prune_seconds: float = 5.0
## Events kept in memory; two noises closer than `noise_merge` metres are one event.
@export var noise_capacity: int = 24
@export var noise_merge: float = 14.0
## A noise this loud, close enough to the listener, makes the birds take off (a flurry of wings and alarm calls),
## at most once every `flush_cooldown` seconds.
@export var flush_min_loudness: float = 0.7
@export var flush_listener_range: float = 95.0
@export var flush_cooldown: float = 18.0
@export var flush_calls: Vector2i = Vector2i(2, 4)
## Loudness (0..1.5) of the noise events: a blade hit, a death, a shot, a shield clash.
@export var loudness_hit: float = 1.0
@export var loudness_heavy: float = 1.4
@export var loudness_death: float = 1.2
@export var loudness_shot: float = 0.9
@export var loudness_clash: float = 0.8

@export_group("Combat ducking of the ambience")
## A fight near the listener lowers the ambience (the layers, on top of the bus ducking of CombatAudio).
## `battle_radius`: noises within it count; each noise adds `battle_gain` to a battle level that falls at `battle_decay`/s.
@export var battle_radius: float = 60.0
@export var battle_gain: float = 0.12
@export var battle_decay: float = 0.12
## Depth (dB) of the duck at battle level 1.
@export var battle_duck_db: float = -9.0

@export_group("Occlusion")
## Rays, budgets and bus levels of the occlusion (shared with the combat sounds).
@export var occlusion := OcclusionSettings.new()

@export_group("Places and reverb")
@export var reverb_open: ReverbPreset
@export var reverb_forest: ReverbPreset
@export var reverb_river: ReverbPreset
@export var reverb_cave: ReverbPreset
## Distance (m) of the river within which the river reverb starts and is full.
@export var river_reverb_far: float = 70.0
@export var river_reverb_near: float = 18.0
## The reverb follows the place at this speed (full change per second).
@export var reverb_rate: float = 0.35
## Map analysis and places are refreshed this many times per second.
@export var analysis_hz: float = 5.0
