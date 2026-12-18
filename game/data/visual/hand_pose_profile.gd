class_name HandPoseProfile
extends Resource
## The poses of the fingers of the string hand of an archer (presentation only): a curl for every bone of the hand, the time the
## fingers take to go from one pose to the next, and where on the fingers the arrow and the string are held (`HandPose`).
##
## Each pose has 15 entries, in the order of `HandPose.BONES` (thumb: metacarpal, proximal, distal; then index, middle, ring and little:
## proximal, intermediate, distal). An entry is the rotation of the bone from its rest pose, Euler angles in degrees in the frame of the bone
## (for the fingers: x bends the finger towards the palm, z spreads it; the bones of the thumb have their own axes).

## The hand at rest, hanging: the fingers loosely curled.
@export var relaxed: PackedVector3Array = PackedVector3Array()
## The hand open and loose, as it ends after the string is let go.
@export var open: PackedVector3Array = PackedVector3Array()
## The arrow taken from the bag and held by its nock between the thumb and the index, the other fingers folded.
@export var pinch: PackedVector3Array = PackedVector3Array()
## The Mediterranean hook: the index, the middle finger and the ring finger bent round the string, the nock between the index and the middle
## finger, the thumb and the little finger folded and loose.
@export var hook: PackedVector3Array = PackedVector3Array()

## The fist of the sword hand (the right one) closed on the grip of the sword: the four fingers curled (the curls of the idle's grip scaled
## finger by finger) so that their tips lie `grip_tip_radius` from the axis of the handle, whose line is the sword's
## (`UnitVisualTuning.weapon_offset`); the thumb stays as the idle's animation has it.
@export var sword_grip: PackedVector3Array = PackedVector3Array()
## The fist of the shield hand (the left one) closed on the handle behind the shield: the same fit, the axis through the middle of the fist
## (the arm is solved so that this point is on the handle, `UnitVisual._hold_shield_grip`).
@export var shield_grip: PackedVector3Array = PackedVector3Array()
## How far (m) from the axis of a handle the tips of the fingers of a closed fist are (the radius of the grip plus half a pad).
@export_range(0.0, 0.05) var grip_tip_radius: float = 0.017

## How far (degrees) the forearm may be from square to the bar of the shield handle: the wrist gives that much so that the elbow can stay where the
## animation has it (behind and outside the body) instead of turning to wherever it is square.
@export_range(0.0, 60.0) var grip_skew_degrees: float = 25.0

## Where the elbow of the shield arm goes, as a direction from the line shoulder-wrist, in the frame of the soldier (x right, y up, z back): behind, outside
## and a little down. The arm keeps the elbow as near to it as the grip allows. This one is for the shield carried at the flank: the wrist is then
## almost in line with it (the shoulder-wrist line points down and forward), a pole near to that line would tip the elbow from one side to the other.
@export var shield_elbow_pole: Vector3 = Vector3(-0.22, -0.45, 0.86)
## The same for the shield in action (blow, guard, dodge, stagger): the wrist is up in front, the elbow goes outside and down. The carried pole
## fades into it as the shield leaves the flank (`UnitVisual._step_carry_weight`).
@export var shield_elbow_pole_raised: Vector3 = Vector3(-0.35, -0.85, 0.4)

## Where the string lies on the bent index and middle finger: this far along the distal bone (0..1), and this far (m) on the palm side of it.
## The middle of the closed left fist in the frame of the hand bone (measured by `tools/fit_hand_grips.gd` on the fist of the grip pose): what the arm puts on the handle
## (mirrored for the right hand).
@export var fist_centre: Vector3 = Vector3(0.0137, 0.0620, 0.0067)
@export_range(0.0, 1.0) var hook_along: float = 0.8
@export_range(0.0, 0.03) var hook_inside: float = 0.007

## The time constant (s) with which the fingers go to each pose.
@export_range(0.01, 1.0) var pinch_seconds: float = 0.12
@export_range(0.01, 1.0) var hook_seconds: float = 0.12
@export_range(0.01, 1.0) var open_seconds: float = 0.04
@export_range(0.01, 1.0) var relax_seconds: float = 0.3
## The hand stays open this many ticks after the loose (it goes back and out meanwhile), then relaxes.
@export_range(0, 120) var open_ticks: int = 18
