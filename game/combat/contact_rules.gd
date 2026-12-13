class_name ContactRules
extends Resource
## How bodies, shields and weapons push each other (UnitContacts), and what a shield clash does.
## Balance data (default instance: game/data/combat/contact_rules.tres); nothing here is read from the visuals.

@export_group("Separation")
## Size of the cells of the grid that finds the neighbours (metres): larger than two units' reach.
@export_range(1.0, 8.0) var cell_size: float = 2.0
## Passes of the solver over the touching pairs: a unit shoved out of one pair may enter another.
@export_range(1, 6) var iterations: int = 3
## A unit is never moved by more than this (metres) in one tick: a spawn on top of another unit, or a
## teleport, sorts itself out over a few ticks instead of throwing bodies about.
@export_range(0.01, 1.0) var max_correction: float = 0.12
## Who gives way when two solids overlap: the one that walks INTO the other. Each side's share of the
## overlap is (approach speed + `stiffness`) / mass, so a walker is stopped by a unit that stands still
## and two units that stand still give way by halves. `stiffness` (m/s) is the speed a standing unit
## "resists" with: the larger it is, the more a standing unit is moved by a walker.
@export_range(0.01, 10.0) var stiffness: float = 0.1
## Solids that do not overlap vertically by at least this much (metres) do not touch (one on a ledge above the other).
@export var min_vertical_overlap: float = 0.15

## False: the shield of a unit is solid for its enemies only (allies of the same army only push each other with
## their bodies). Much cheaper in a dense formation, where every neighbour is an ally; true keeps every shield solid.
@export var allied_shields_solid: bool = true

@export_group("Shield clash")
## Closing speed (m/s) of the two shield faces from which touching shields make a clash (below it they only stop each other).
@export var clash_min_speed: float = 0.7
## Shields closer than this (metres) of touching count as touching for a clash.
@export var clash_gap: float = 0.03
## The faces of the two shields must look at each other: the cosine of the angle between the two normals must be
## below minus this (0.6: within about 53 degrees of head-on).
@export_range(0.0, 1.0) var clash_facing: float = 0.6
## Ticks before the same two units can clash again.
@export var clash_cooldown_ticks: int = 20
## Ticks the two shields must have been apart before they can clash again: guards that keep pressing into each
## other touch at every tick and so clash once, at the moment they meet.
@export var clash_rearm_ticks: int = 30
## How bouncy the clash is (0: the two stop dead, 1: they bounce off at the closing speed).
@export_range(0.0, 1.0) var clash_restitution: float = 0.5
## Speed (m/s) every clash adds to the shove of both units, on top of the impulse of the closing speed.
@export var clash_base_push: float = 0.8
## Stamina each side pays: base + per m/s of closing speed (times the stamina cost of its armor).
@export var clash_stamina_base: float = 3.0
@export var clash_stamina_per_speed: float = 2.0
## Closing speed (m/s) used for the strength 1.0 of the clash (sound level, shake, reaction).
@export var clash_reference_speed: float = 3.0

@export_group("Shove")
## A shove (a push that comes from a blow or a clash) decays by this factor each tick: the distance covered
## is speed / 60 / (1 - decay). 0.88 gives 0.14 m for a 1 m/s shove.
@export_range(0.5, 0.99) var shove_decay: float = 0.88
## Below this speed (m/s) a shove stops.
@export var shove_min_speed: float = 0.05
## A unit is never shoved faster than this (m/s): however many pushes add up, a body is never flung.
@export var shove_max_speed: float = 4.0
