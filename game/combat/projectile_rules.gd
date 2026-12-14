class_name ProjectileRules
extends Resource
## Global rules of the projectiles (game/data/combat/projectile_rules.tres): the world they fly in, how many
## there can be, how a stuck one is picked up. Every field is written in the .tres.

@export_group("World")
@export var gravity: float = 9.81
## kg/m^3 at 15 degrees Celsius, sea level.
@export var air_density: float = 1.225

@export_group("Handling")
## Walking speed multiplier while the weapon is being changed.
@export_range(0.0, 1.0) var swap_move_mult: float = 0.7

@export_group("Limits")
## Projectiles in the air at once: a volley above it is refused (the oldest keeps flying).
@export var max_in_flight: int = 300
## Stuck projectiles (bodies, shields, ground, walls): beyond it the oldest disappear.
@export var max_stuck: int = 300
## A projectile that has not hit anything after this many ticks is removed (ten seconds).
@export var max_flight_ticks: int = 600
## The projectile is removed when it falls below this height (m), off the map.
@export var kill_height: float = -60.0

@export_group("Collisions")
## Physics layers a flight is swept against: 1 world, 2 vegetation (layer values 1 and 2). Units are not swept as
## physics bodies: their hit volumes come from the simulation (HitVolumes).
@export_flags_3d_physics var world_mask: int = 3
## The shooter's own hit zones are skipped this many ticks after the shot (the shaft leaves from its face).
@export var self_hit_grace_ticks: int = 8
## A shield face counts this much larger than its disc (metres): the radius of the shaft.
@export var shield_margin: float = 0.02
## A wall between the eye and the muzzle puts the start of the arrow this far (m) in front of it.
@export var muzzle_wall_clearance: float = 0.03

## A projectile too slow to wound falls to the ground within this distance under the place it struck (m), leaning this
## share of its flat direction (the rest is straight down).
@export var drop_search_distance: float = 4.0
@export_range(0.0, 1.0) var drop_forward_share: float = 0.3

@export_group("Grid")
## Cell of the grid that finds the units near a projectile (m).
@export var grid_cell: float = 4.0
## Units farther than this from the path of the projectile (m) are not looked at (the grid reach), and the cheap rejection
## before the hit volumes: the path must pass within `near_unit_radius` of the axis of the unit (horizontally) and overlap
## the band from `near_unit_below` under its feet to `near_unit_above` over them.
@export var unit_reach: float = 1.6
@export var near_unit_radius: float = 1.3
@export var near_unit_above: float = 2.2
@export var near_unit_below: float = 0.3

@export_group("Pick up")
## `interact` takes the stuck projectiles within this distance (m) of the unit (from its chest).
@export var pickup_range: float = 2.2
@export var pickup_max_per_press: int = 12
## A projectile stuck in a living hostile unit or in its shield cannot be pulled out.
@export var pickup_from_hostile_living: bool = false
## Height of the chest (m above the feet): where a pick up reaches from, and what the duel AI looks at an arrow's path against.
@export var chest_height: float = 1.2

@export_group("Perception")
## What the units may look at (ProjectileSystem.seen_near): the flat path of every projectile over the next
## `seen_horizon_ticks` is put in a grid of cells of `seen_cell` metres, so a unit reads only the projectiles that pass
## near it instead of all of them. The horizon is the longest look-ahead an AI may use (DuelAIDifficulty.arrow_horizon_ticks).
@export var seen_cell: float = 16.0
@export var seen_horizon_ticks: int = 60
