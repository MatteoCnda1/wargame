class_name ShieldStance
extends Resource
## Where the solid shield of a unit is, per state of the SIMULATION: carried low, raised in guard, held out
## during a swing. Never read from the pose on screen: the pose depends on the animation level of detail
## and on the camera, the simulation must not (docs/TECH.md 5.3), and a server with no visual has no pose.
## The values were measured on the mannequin (tools/measure_shield_poses.gd) and are checked against the
## render with a board of the collision shape drawn over the picture (tests/duel/shield_solid_board.tscn).
##
## Frame of the unit: x to the right, y up, z forward, metres, from the foot point. Angles are degrees:
## `yaw` turns the face of the shield (the way it looks) to the left when positive, 0 = straight ahead;
## `pitch` tilts the face upwards when positive.

@export_group("Carried (idle, walking, dodging, staggered)")
@export var carry_position: Vector3 = Vector3(-0.39, 1.05, 0.0)
@export var carry_yaw_degrees: float = 66.0
@export var carry_pitch_degrees: float = 17.0

@export_group("Raised in guard (BLOCKING, BLOCK_IMPACT)")
@export var raised_position: Vector3 = Vector3(-0.04, 1.24, 0.42)
@export var raised_yaw_degrees: float = 0.0
@export var raised_pitch_degrees: float = 0.0
## How much higher the guard is held than the clip holds the shield (unit frame, x right, y up, z forward): `raised_position` has it
## already, and so has `HitVolumeProfile.guard_hand_left`; UnitVisual puts the arm that far up, so the drawn shield is the solid one.
@export var guard_lift: Vector3 = Vector3(0.0, 0.12, 0.0)
## BLOCK_IMPACT: the raised shield is shoved back by this much (metres) and comes back as the reaction ends.
@export var impact_pushback: float = 0.10

@export_group("Held out during a swing (WINDUP, ACTIVE, RECOVERY)")
@export var strike_position: Vector3 = Vector3(-0.45, 0.98, 0.28)
@export var strike_yaw_degrees: float = 30.0
@export var strike_pitch_degrees: float = 38.0

@export_group("Slung on the back (a bow or a crossbow in the hands)")
## The shield hangs on the back, its outer face behind: it still stops an arrow that reaches it from either side, but it is
## no obstacle on the ground (UnitContacts ignores it) and is not a guard. `slung_*` is where the VISUAL hangs it (on the upper chest
## bone at rest, UnitVisual._set_shield_slung); what the simulation uses is `back_*`, the pose that is DRAWN once the animation has
## moved that bone (the chest of the fighting stance leans back and turns): measured in absolute position on the mannequin at level 0
## (tools/measure_hit_volumes.gd), the solid is no longer "the pose of the visual, moved by the turn".
@export var slung_position: Vector3 = Vector3(0.0, 1.12, -0.24)
@export var slung_yaw_degrees: float = 180.0
@export var slung_pitch_degrees: float = 0.0
## As drawn, the trunk facing the target (a crossbow in the hands).
@export var back_position: Vector3 = Vector3(-0.06, 1.17, -0.34)
@export var back_yaw_degrees: float = 167.0
@export var back_pitch_degrees: float = 19.0
## As drawn, the archer side on (UnitRanged.stance_fraction() = 1, the longbow: its shift is in the numbers): the pose goes from
## `back_*` to this one with the eased stance.
@export var back_turned_position: Vector3 = Vector3(-0.39, 1.16, -0.115)
@export var back_turned_yaw_degrees: float = 107.0
@export var back_turned_pitch_degrees: float = 17.0

@export_group("Solid")
## Thickness of the shield with its boss and rim (metres). Half of it is on each side of the face.
@export var thickness: float = 0.06
## How much of the depth a tilted disc takes in the horizontal plane (half its height times the sine of the tilt) the
## solid counts: a slanted disc is a slanted line, not a slab; 1.0 would make a shield held out in a swing a fat wall.
@export_range(0.0, 1.0) var tilt_depth_share: float = 0.3
## Largest step of the solid per tick towards its pose (metres, degrees): the raise takes about 6 ticks, and a
## pose that changes at once never makes the shield jump through somebody.
@export var move_per_tick: float = 0.09
@export var turn_per_tick_degrees: float = 12.0
## The shield sinks by this much when its unit crouches.
@export var crouch_drop: float = 0.46
## A shield carried while crouched is where the animation puts it, measured: down by `crouch_drop`, then shifted and turned.
@export var crouch_carry_shift: Vector3 = Vector3(-0.11, 0.0, -0.15)
@export var crouch_carry_yaw_degrees: float = 70.0
@export var crouch_carry_pitch_degrees: float = 10.0
