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
