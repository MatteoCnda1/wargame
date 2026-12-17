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
## Exponents of the gust layer and of the hiss against the wind (the body's is `wind_curve`), and how much the flutter of the
## plants lifts the hiss. In a cave only this share of the wind is left.
@export var wind_gust_exponent: float = 0.7
@export var wind_hiss_curve_scale: float = 1.2
@export var wind_hiss_flutter_gain: float = 1.6
@export var wind_enclosed_share: float = 0.25
## Shelter under the trees: the wind at the ear is multiplied by (1 - shelter * forest density).
@export var wind_forest_shelter: float = 0.7
## Wind in a cave mouth or a tunnel: attenuation (dB) at full enclosure.
@export var enclosed_db: float = -26.0
## How fast the layers follow their target (dB per second, up and down).
@export var layer_rate_db: float = 14.0
## A layer that has just been switched on starts at a random second of its loop, up to this one (s).
@export var layer_start_offset_max: float = 20.0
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
## The flow lifts the river by this many dB at flow 0 and at flow 1; white water takes this share off the calm layer; the
## rapids' pitch at flow 0 and 1.
@export var river_flow_db: Vector2 = Vector2(-10.0, 4.0)
@export var river_calm_turbulence_loss: float = 0.7
@export var river_rapids_pitch: Vector2 = Vector2(0.96, 1.04)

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
## The free wind of the canopy grows by this share with the exposure of the place; the listener counts as inside the forest
## when its density times `canopy_inside_gain` reaches 1; the follower floats this high (m) over the listener.
@export var canopy_exposure_gain: float = 0.4
@export var canopy_inside_gain: float = 1.6
@export var canopy_height: float = 3.0
## A cell of this density (0..1) or more counts as dense forest for the follower.
@export var canopy_cell_min_density: float = 0.25

@export_group("Birds")
## Calls per minute at full activity in a lively place (a forest edge, calm all around).
@export var bird_calls_per_minute: float = 14.0
## Ring around the listener where birds are placed (m).
@export var bird_min_distance: float = 9.0
@export var bird_max_distance: float = 95.0
## Candidate places drawn for a call; the habitat weights pick one.
@export var bird_candidates: int = 7
## Habitat from the forest density: open ground fades out between x and y; a forest edge is centred on `habitat_edge_centre`
## and `habitat_edge_width` wide; deep forest rises between x and y; the river bank fades out between x and y metres from the water.
@export var habitat_open_fade: Vector2 = Vector2(0.05, 0.3)
@export var habitat_edge_centre: float = 0.35
@export var habitat_edge_width: float = 0.3
@export var habitat_forest_rise: Vector2 = Vector2(0.45, 0.8)
@export var habitat_river_fade: Vector2 = Vector2(8.0, 45.0)
## A call is kept with probability (habitat weight * `bird_accept_gain`); its level varies by `bird_level_jitter_db` (min, max).
@export var bird_accept_gain: float = 1.4
@export var bird_level_jitter_db: Vector2 = Vector2(-2.0, 1.0)
## The air takes the highs off a distant bird: attenuation filter cutoff (Hz) and level (dB).
@export var bird_air_cutoff_hz: float = 7000.0
@export var bird_air_db: float = -8.0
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
## The birds of a take-off rise from `flush_ring` metres (min, max) around the noise, at `flush_height` m (min, max) over the
## ground; each starts `flush_delay_max` s at the latest after the noise and `flush_stagger` s after the one before. A place
## where `flush_min_cover` (edge + forest + water share) is not reached has nothing to rise from. The take-off is heard up to
## `flush_audible_range` m: the clatter at `wing_pitch` and its reach (unit size, max distance); the alarm call rises `flush_alarm_lift` m.
## A noise has "calmed" a place when its disturbance is under `flush_calm_disturbance`.
## Places tried for each bird of the take-off before it is given up.
@export var flush_attempts: int = 4
@export var flush_ring: Vector2 = Vector2(8.0, 40.0)
@export var flush_height: Vector2 = Vector2(2.0, 9.0)
@export var flush_delay_max: float = 0.5
@export var flush_stagger: float = 0.12
@export var flush_min_cover: float = 0.15
@export var flush_audible_range: float = 90.0
@export var flush_calm_disturbance: float = 0.2
@export var flush_alarm_lift: float = 2.0
@export var wing_pitch: Vector2 = Vector2(0.9, 1.1)
@export var wing_unit_size: float = 6.0
@export var wing_max_distance: float = 100.0
## Silence radius of a noise as a share of its alarm radius (noise_radius * loudness).
@export var silence_share: float = 0.5
## Loudness (0..1.5) of the noise events: a blade hit, a death, a shot, a shield clash.
@export var loudness_hit: float = 1.0
@export var loudness_heavy: float = 1.4
@export var loudness_death: float = 1.2
@export var loudness_shot: float = 0.9
@export var loudness_clash: float = 0.8

@export_group("Perches")
## A bird sings several times from one perch, then changes (docs/TECH.md 5.12): at each call the chorus goes on with a perch
## it holds with this probability (a new one otherwise); at most `perch_max` perches are held, each for `perch_timeout` s
## without a call, and the same bird does not call again before `perch_min_gap` s. The last perch used is `perch_stick`
## times more likely than another.
@export_range(0.0, 1.0) var perch_reuse: float = 0.8
@export var perch_max: int = 5
@export var perch_timeout: float = 120.0
@export var perch_min_gap: float = 2.5
@export var perch_stick: float = 3.0
## A perch whose place is this disturbed (0..1) is abandoned: the bird flew off.
@export var perch_abandon_disturbance: float = 0.5

@export_group("Troops")
## Marching soldiers silence and scare the birds near them (not a combat noise: no duck of the ambience). Their steps
## (CombatAudio.footstep_made) are counted per cell of `troop_cell` m with a memory of `troop_memory` s; a man walks
## `troop_steps_per_second` steps a second, a runner counts `troop_run_weight` steps, a man in a crouch `troop_crouch_weight`.
@export var troop_cell: float = 30.0
@export var troop_memory: float = 4.0
@export var troop_steps_per_second: float = 1.8
@export var troop_run_weight: float = 1.6
@export var troop_crouch_weight: float = 0.5
## Fewer soldiers than this (counted over the 3 x 3 cells around) disturb no bird.
@export var troop_min_soldiers: float = 0.6
## Radius (m) of the disturbance of one man, growing with the number of men (exponent) and with the pace (a run adds up to
## this share), at most `troop_radius_max`.
@export var troop_radius_one: float = 14.0
@export var troop_radius_exponent: float = 0.33
@export var troop_run_radius_gain: float = 0.6
@export var troop_radius_max: float = 90.0
## The birds stay silent `troop_hold` s after the troop has gone by and come back over `troop_return` s more.
@export var troop_hold: float = 6.0
@export var troop_return: float = 45.0
## The troops are looked at (and the birds scared) this often (s), at most `troop_max_clusters` clusters at a time.
@export var troop_report_seconds: float = 1.0
@export var troop_max_clusters: int = 6
## A troop makes birds take off when it comes within `troop_flush_range` m of the listener's birds; one more bird per
## `troop_soldiers_per_flush` soldiers, at most `troop_flush_max` more.
@export var troop_soldiers_per_flush: float = 25.0
@export var troop_flush_max: int = 4

@export_group("Carrion birds")
## After a fight calms, crows come to the dead (docs/TECH.md 5.12; purely audio, nothing is displayed): `carrion_delay` s
## after the last fight noise near a group of bodies (within `carrion_fight_radius`) a first bird arrives, then one more
## every `carrion_arrival_interval` s, up to 1 + bodies / `carrion_bodies_per_bird` (at most `carrion_max_birds`). Bodies
## closer than `carrion_cluster_radius` m make one group. Each bird perches within `carrion_spread` m of the group
## (`carrion_ground_share` on the ground, the others up in a tree) and calls every `carrion_call_interval` s.
@export var carrion_delay: float = 75.0
@export var carrion_arrival_interval: float = 22.0
@export var carrion_bodies_per_bird: float = 3.0
@export var carrion_max_birds: int = 5
@export var carrion_cluster_radius: float = 28.0
@export var carrion_fight_radius: float = 70.0
@export var carrion_spread: float = 12.0
@export var carrion_ground_share: float = 0.65
@export var carrion_ground_height: Vector2 = Vector2(0.3, 0.7)
## A crow takes a high perch only where the forest density is at least this (else it stands on the ground).
@export var carrion_tree_min_density: float = 0.12
@export var carrion_tree_height: Vector2 = Vector2(5.0, 9.0)
@export var carrion_call_interval: Vector2 = Vector2(5.0, 18.0)
## They fly off when a fight starts within `carrion_scare_radius` m of the group, or when `carrion_flee_soldiers` men
## walk within `carrion_flee_radius`; they come back no sooner than `carrion_return_delay` s after.
@export var carrion_scare_radius: float = 45.0
@export var carrion_flee_radius: float = 30.0
@export var carrion_flee_soldiers: float = 0.5
## Living men (read from the hub's list of units, standing still or not) within `carrion_flee_radius` count this much each, and are
## looked for every `carrion_presence_interval` s: crows neither land among them nor stay.
@export var carrion_men_weight: float = 1.0
@export var carrion_presence_interval: float = 0.5
## A crow's first call after landing comes between these many seconds; the bird's place on the site is drawn from this nearest radius (m).
@export var carrion_first_call: Vector2 = Vector2(0.5, 3.0)
@export var carrion_perch_min_radius: float = 2.0
@export var carrion_return_delay: float = 120.0
## Simultaneous calls of these birds (a pool of their own: the songbirds keep theirs).
@export var scavenger_voices: int = 2
## Level (dB) added to a call of a carrion bird (a flock is louder than a lone bird).
@export var carrion_call_db: float = 0.0
## The birds of a group leave the sooner the bigger the scare: their take-off is spread over this many s.
@export var carrion_flush_spread: float = 1.2

@export_group("Horses")
## The horse lines of the map (data: behind each army). Their sounds are the hub's (CombatAudio), at a low priority.
@export var horse_lines: Array[HorseLine] = []
## Seconds between two sounds of a line of `horse_reference_horses` horses, calm and agitated (fewer horses: longer; more: shorter).
@export var horse_calm_mean: float = 13.0
@export var horse_agitated_mean: float = 2.0
@export var horse_reference_horses: int = 12
## The weights of each kind of sound (snort, nicker, neigh, paw, stamp, tack) of a calm line and of a frightened one, blended by the
## agitation.
@export var horse_calm_weights: PackedFloat32Array = PackedFloat32Array([0.40, 0.10, 0.0, 0.25, 0.0, 0.25])
@export var horse_agitated_weights: PackedFloat32Array = PackedFloat32Array([0.15, 0.10, 0.35, 0.05, 0.30, 0.05])
## The fight is heard by the horses up to `horse_hear_radius` m. Each noise adds loudness * (1 - d / radius)^`horse_distance_exponent`
## to the perceived intensity of the line, which fades with a time constant of `horse_noise_memory` s; the line is driven toward
## 1 - exp(-intensity / `horse_intensity_scale`) (a duel far off: a little uneasy; a melee near: frightened). The agitation rises
## toward that target over `horse_rise_seconds` and falls again over `horse_calm_seconds`.
@export var horse_hear_radius: float = 320.0
@export var horse_distance_exponent: float = 2.0
@export var horse_noise_memory: float = 8.0
@export var horse_intensity_scale: float = 8.0
@export var horse_rise_seconds: float = 12.0
@export var horse_calm_seconds: float = 70.0
## A line sounds only while a living man of its army exists (the hub's list of units); `false` (a demo, a test) always. Men of another
## army within `horse_danger_radius` m of the line frighten it fully (checked every `horse_presence_interval` s).
@export var horse_need_army: bool = true
@export var horse_danger_radius: float = 25.0
@export var horse_presence_interval: float = 0.5
## Height (m) of a horse's head over the ground, where its sounds come from; a frightened horse is this many dB louder and this
## much higher (pitch) at full agitation; each sound varies in level between these two (dB).
@export var horse_height: float = 1.4
@export var horse_agitated_db: float = 2.0
@export var horse_agitated_pitch: float = 0.06
## The lowest pitch of a calm horse, and how much of the pitch between that and the agitated one comes from the agitation (the rest is the draw).
@export var horse_calm_pitch_low: float = 0.97
@export var horse_pitch_by_agitation: float = 0.5
@export var horse_level_jitter_db: Vector2 = Vector2(-2.0, 1.0)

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
## Share of the wet signal of each bus (SFX, Voice, Ambient: the beds' own recording already has its space).
@export var reverb_wet_scale: Vector3 = Vector3(1.0, 1.0, 0.3)
## The reverb follows the place at this speed (full change per second).
@export var reverb_rate: float = 0.35
## Map analysis and places are refreshed this many times per second.
@export var analysis_hz: float = 5.0
