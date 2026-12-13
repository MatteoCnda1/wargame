class_name HitReaction
extends Resource
## One way to react to a blow that does not kill: the clip the body plays (when nothing else holds
## it), how far the torso, the head and the shield arm are pushed on top of the animation, and how
## the camera of the local player shakes. Presentation only: the simulation never reads it (what the
## blow does to the fight is in HitReactionRules, game/data/combat/hit_reaction_rules.tres).
## A set of reactions and the rules that choose among them make a HitReactionProfile
## (game/data/visual/hit_reaction_profile.tres).

@export var id: StringName = &""
@export var label: String = ""
## Logical state of UnitAnimationTree played while the unit is idle ("HitFront", "HitBack", "HitLeft",
## "HitRight"), or empty for a reaction made of the additive push alone (a parry, a unit in guard).
@export var clip_state: StringName = &""
## Torso lean away from the blow, in degrees, spread over the spine (a pull back when the blow comes
## from the front).
@export_range(0.0, 30.0) var lean_degrees: float = 6.0
## Torso twist, in degrees, turning the chest away from the blow (a side blow only).
@export_range(0.0, 30.0) var twist_degrees: float = 0.0
## Extra snap of the neck and the head along the blow.
@export_range(0.0, 40.0) var head_degrees: float = 4.0
## The shield arm is driven back along the blow (a parry); degrees at the shoulder.
@export_range(0.0, 40.0) var arm_degrees: float = 0.0
## Time to reach the full push, the time it is held and the time it takes to let go (seconds).
@export var rise_seconds: float = 0.05
@export var hold_seconds: float = 0.04
@export var settle_seconds: float = 0.22
## Shake of the camera of the unit the player controls, 0..1 (CameraRig trauma added by this reaction).
@export_range(0.0, 1.0) var camera_shake: float = 0.0
## The blade that struck (or was parried) stops at the surface it met for this long, and is thrown
## back by `blade_rebound` metres in the first `rebound_seconds` (the attacker's side of the table).
@export var blade_stop_seconds: float = 0.0
@export var blade_rebound: float = 0.0
@export var rebound_seconds: float = 0.12


## Ticks the whole reaction lasts.
func total_ticks() -> int:
	return maxi(1, ceili((rise_seconds + hold_seconds + settle_seconds) * 60.0 - 0.001))


## Strength 0..1 of the push `age_ticks` ticks after the blow (a pure function of the age: whatever
## the animation level of detail, the same tick gives the same pose).
func envelope(age_ticks: int) -> float:
	var t: float = float(age_ticks) / 60.0
	if t < 0.0:
		return 0.0
	if t < rise_seconds:
		return t / maxf(rise_seconds, 0.001)
	t -= rise_seconds
	if t < hold_seconds:
		return 1.0
	t -= hold_seconds
	if t < settle_seconds:
		var k: float = 1.0 - t / maxf(settle_seconds, 0.001)
		return k * k * (3.0 - 2.0 * k)
	return 0.0
