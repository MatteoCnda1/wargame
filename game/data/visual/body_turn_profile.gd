class_name BodyTurnProfile
extends Resource
## How an archer turns the body to stand side on to the target while the bow is up (presentation only: the legs, the
## movement, the look and the line of the arrow are those of the simulation). The angle itself is per weapon
## (`RangedWeaponData.stance_turn_degrees`); this says how it is shared along the body.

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
## Seconds to turn the whole way when the bow goes up, and to come back when it goes down.
@export_range(0.05, 2.0) var turn_seconds: float = 0.35
@export_range(0.05, 2.0) var return_seconds: float = 0.45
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

## The whole upper body is moved by this much (frame of the aim: x to the right, y up, z back; m) while the trunk is turned: the
## archer sits back and away from the string, which is drawn along the line of the arrow and so passes by the side of the head
## and the neck instead of through them (the eye of the simulation is the centre of the head; the face is 10 cm in front of it).
@export var upper_body_shift: Vector3 = Vector3(-0.1, 0.0, 0.0)
