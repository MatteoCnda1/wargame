class_name ParrySegment
extends Resource
## A part of a weapon that can stop another blade (docs/TECH.md 5.13): the blade of a sword, later the shaft or the iron of a
## polearm. Distances run along the baked axis of the weapon from its origin (the hand), the way `grip_length` does. Along the
## segment `u` goes from 0 (the end nearest the hand: the strong, the *forte* of Fiore) to 1 (the far end: the weak, the *debole*).

@export var segment_name: StringName = &"blade"
## `follows_blade`: the segment is the blade itself, from the guard (`grip_length`) to the tip (`grip_length + blade_length`) of the weapon that carries
## it: the distances below are then not read (a blade that changes length cannot leave its parry behind). Read the ends through `WeaponData.segment_from`
## and `segment_to`, never these two directly.
@export var follows_blade: bool = false
@export var from_distance: float = 0.2
@export var to_distance: float = 1.1
## Half thickness for a contact (m): two blades touch when the distance between their lines is under the sum of their radii.
@export var radius: float = 0.025
## Whether the part cuts: a shaft parries but does not cut (used by the polearms of later lots).
@export var edged: bool = true
@export_group("Strong and weak")
## The strong lasts up to this share of the segment, the weak starts at `weak_from`; the middle is in between.
@export_range(0.0, 1.0) var strong_until: float = 0.33
@export_range(0.0, 1.0) var weak_from: float = 0.66
## The leverage at the strong end and at the weak end (the middle goes smoothly from one to the other).
@export var lever_strong: float = 1.0
@export var lever_weak: float = 0.35


## The leverage of the point `u` (0 to 1) of the segment.
func lever_at(u: float) -> float:
	if u <= strong_until:
		return lever_strong
	if u >= weak_from:
		return lever_weak
	var span := maxf(weak_from - strong_until, 0.00001)
	return lerpf(lever_strong, lever_weak, smoothstep(0.0, 1.0, (u - strong_until) / span))


## 0 strong, 1 middle, 2 weak.
func part_at(u: float) -> int:
	if u <= strong_until:
		return 0
	if u >= weak_from:
		return 2
	return 1
