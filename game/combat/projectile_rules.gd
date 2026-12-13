class_name ProjectileRules
extends Resource
## Global rules of the projectiles (game/data/combat/projectile_rules.tres): the world they fly in, how many
## there can be, how a stuck one is picked up. Every field is written in the .tres.

@export_group("World")
@export var gravity: float = 9.81
## kg/m^3 at 15 degrees Celsius, sea level.
@export var air_density: float = 1.225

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
## Physics layers a flight is swept against: 1 world, 2 vegetation, 4 hitboxes (layer values 1, 2 and 8).
@export_flags_3d_physics var sweep_mask: int = 11
## The shooter's own hit zones are skipped this many ticks after the shot (the shaft leaves from its face).
@export var self_hit_grace_ticks: int = 8
## A shield face counts this much larger than its disc (metres): the radius of the shaft.
@export var shield_margin: float = 0.02

@export_group("Hit zones of the mannequin")
## A unit this close (m) to a projectile in flight has its damage zones woken up (they are off otherwise).
@export var wake_radius: float = 15.0
## Cell of the grid that finds the units near a projectile (m).
@export var grid_cell: float = 4.0
## The units near a projectile are looked for every N ticks.
@export var wake_interval_ticks: int = 3
## Ticks a woken unit keeps its zones up to date after the last projectile went by.
@export var wake_hold_ticks: int = 24

@export_group("Pick up")
## `interact` takes the stuck projectiles within this distance (m) of the unit (from its chest).
@export var pickup_range: float = 2.2
@export var pickup_max_per_press: int = 12
## A projectile stuck in a living hostile unit or in its shield cannot be pulled out.
@export var pickup_from_hostile_living: bool = false

@export_group("Perception")
## Distance (m) a projectile is seen at by the AI, and the time (ticks) it is looked ahead.
@export var seen_range: float = 90.0
