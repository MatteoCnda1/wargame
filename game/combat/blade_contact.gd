class_name BladeContact
extends RefCounted
## Two blades met in the sweep of a blow (docs/TECH.md 5.13): who, when (sub-step), where on each blade (0 at the guard, 1 at the tip),
## how the two met (the angle between the blades, the speed of one against the other) and what each part of each blade is worth.

var attacker: Unit
var target: Unit
## Sub-step of the tick of the first contact (0 to `samples_per_tick`).
var sub_step: int = 0
## Where on the blade of the attacker and on the parry segment of the target (0 the guard, the strong end, to 1 the tip, the weak end).
var u_attacker: float = 0.0
var u_target: float = 0.0
## `ParrySegment.part_at`: 0 strong, 1 middle, 2 weak.
var part_attacker: int = 0
var part_target: int = 0
var lever_attacker: float = 1.0
var lever_target: float = 1.0
## Sine of the angle between the two blades (1 = they cross at a right angle) and the speed of the contact point of one against the other (m/s).
var sin_angle: float = 0.0
var relative_speed: float = 0.0
## Where, in the world.
var point: Vector3 = Vector3.ZERO
## Index of the segment of the target weapon that was met.
var segment: int = 0
## The target was itself in the active phase of a blow (two blows crossing) and not in a guard.
var crossing: bool = false
## Power of each blade (force x lever x breath) and the first over the second: ParryJudge.
var power_attacker: float = 1.0
var power_target: float = 1.0
var ratio: float = 1.0
## ParryJudge.Outcome.
var outcome: int = 0
