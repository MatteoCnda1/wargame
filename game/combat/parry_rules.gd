class_name ParryRules
extends Resource
## Numbers of the parry with a weapon and of the bind (game/data/combat/parry_rules.tres, docs/TECH.md 5.11). Every duration is in ticks.

@export_group("Contact of two blades")
## Two blades whose axes make an angle with a sine under this slide along each other: it is not a contact (an edge never meets an edge).
@export_range(0.0, 1.0) var glance_sin: float = 0.2
## A contact point that moves against the other blade slower than this (m/s) is a brush, not a blow: no effect, no sound.
@export var min_relative_speed: float = 0.4

@export_group("Signals")
## The speed (m/s) at which two blades meet with a `strength` of 1.0 in `Unit.blades_met`.
@export var strength_reference_speed: float = 20.0

@export_group("Power of a blade (docs/TECH.md 5.11)")
## The breath: a fighter with no stamina left pushes with this share of what a fresh one does (it climbs to 1 with the stamina).
@export_range(0.0, 1.0) var stamina_floor: float = 0.45
## A blade whose power is more than this many times the one it meets carries the parry away (a heavy blow on the weak of a light guard).
@export var overpower_ratio: float = 1.6

@export_group("A parry that holds")
## Stamina the one who parries pays for a light blow stopped on the strong; the cost goes with the force of the blow and rises as the blow
## lands nearer the weak (the arm bears the lever): `cost x force x (2 - lever)`.
@export var parry_stamina_cost: float = 10.0
## Pushes (m/s) of the one who parries and of the one whose blow was stopped (the attacker comes back by the same rule as on a shield).
@export var parry_shove: float = 0.5
@export var parry_shove_heavy: float = 2.0
@export var rebound_shove_heavy: float = 1.0

@export_group("A parry carried away")
## Stamina lost by the one whose parry is carried away (times the force of the blow), and the share of its damage a blow keeps when it
## goes on through (the parry took some of it).
@export var overpower_stamina: float = 18.0
@export var overpower_damage_mult: float = 0.6
@export var overpower_shove: float = 2.2
## The one who is beaten (a parry broken with no stamina, or the weaker of two blows that cross) is staggered this long (ticks).
@export var beaten_ticks: int = 22

@export_group("The bind (docs/TECH.md 5.11)")
## How long the bind lasts when nobody chooses (ticks: 24 = 0.4 s), and how long after the first choice the other may still decide: the two
## choices of a bind are simultaneous when they come within this many ticks of each other.
@export var bind_window_ticks: int = 24
@export var commit_grace_ticks: int = 4
## Walking speed and turning speed (degrees per second) of a fighter in a bind: the feet hold, the body pushes.
@export_range(0.0, 1.0) var bind_move_mult: float = 0.2
@export var bind_turn_degrees: float = 120.0
## To force against a blade that holds still, the power must beat it by this factor; two forcing blades within this share of the stronger one lock again.
@export var force_margin: float = 1.15
@export_range(0.0, 1.0) var tie_band: float = 0.1
## The blow that follows a won force or a disengagement starts that many ticks into its preparation (a bind that is won is a blow in advance).
@export var force_skip_ticks: int = 5
@export var disengage_skip_ticks: int = 8
## Stamina each choice costs when it is made, and what a force that fails (the other held) or one that is beaten costs on top.
@export var force_stamina: float = 8.0
@export var disengage_stamina: float = 10.0
@export var break_stamina: float = 6.0
@export var failed_force_stamina: float = 10.0
@export var beaten_stamina: float = 12.0
## Pushes (m/s): the two that are pushed apart, a tie of two forces, the step back of a break.
@export var push_apart_shove: float = 2.4
@export var tie_shove: float = 3.4
@export var break_shove: float = 3.2
