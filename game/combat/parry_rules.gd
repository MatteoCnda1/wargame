class_name ParryRules
extends Resource
## Numbers of the parry with a weapon and of the bind (game/data/combat/parry_rules.tres, docs/TECH.md 5.11). Every duration is in ticks.

@export_group("Contact of two blades")
## Two blades whose axes make an angle with a sine under this slide along each other: it is not a contact (an edge never meets an edge).
@export_range(0.0, 1.0) var glance_sin: float = 0.2
## A contact point that moves against the other blade slower than this (m/s) is a brush, not a blow: no effect, no sound.
@export var min_relative_speed: float = 0.4
