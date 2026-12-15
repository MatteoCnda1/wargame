class_name BodyTurnProfile
extends Resource
## How an archer turns the body to stand side on to the target while the bow is up (the angle, the time it takes and the
## shift of the upper body are the simulation's, per weapon: `UnitRanged.stance_angle`, `RangedWeaponData.stance_*`); this says how
## the angle is shared along the body on screen.

## Shares of the angle (0..1 each, their sum is what turns the chest; they need not add up to 1) turned by the bones of the trunk,
## from the hips up. The hips turn the legs too: the legs are turned back (their bones take the opposite share), so that the
## feet stay where the simulation has them.
@export_range(0.0, 1.0) var pelvis_share: float = 0.2
@export_range(0.0, 1.0) var spine_share: float = 0.3
@export_range(0.0, 1.0) var chest_share: float = 0.3
@export_range(0.0, 1.0) var upper_chest_share: float = 0.2
@export_range(0.0, 1.0) var neck_share: float = 0.0
## How much of the turn of the body the head turns back: 1 = the head looks where the body looked before (the target).
@export_range(0.0, 1.0) var head_gaze_share: float = 1.0
## The collar of the string arm swings towards the hand less than the default of the arm solve (`FirstPersonView.collar_*`): an
## archer keeps the shoulder down and back, the hand coming to the face, not the shoulder to the hand (a shrugged shoulder puts
## the elbow high above the arrow). Reached over `collar_blend_seconds` once the string is drawn.
@export_range(0.0, 1.0) var string_collar_share: float = 0.15
@export_range(0.0, 35.0) var string_collar_max_degrees: float = 8.0
@export_range(0.05, 2.0) var collar_blend_seconds: float = 0.25

## The quiver on the hip and the hand at rest follow the turn of the body by this part of it (the quiver: the pelvis and the
## spine; the arm hangs from the shoulder, which has turned all the way), so that the hand reaches the quiver and rests without
## crossing the trunk.
@export_range(0.0, 1.0) var quiver_share: float = 0.6
@export_range(0.0, 1.0) var rest_hand_share: float = 0.9
## A unit that dies turned side on (and is not thrown into a ragdoll) lets the trunk back to the straight in this time instead of
## in one tick: the angle of the moment of the death, brought back along the death clip.
@export_range(0.1, 3.0) var death_return_seconds: float = 1.0

