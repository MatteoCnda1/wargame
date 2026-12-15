class_name HitVolumeProfile
extends Resource
## The hit volumes of a unit (game/data/combat/hit_volume_profile.tres): a head sphere and capsules for the torso, the arms and
## the legs, in the frame of the unit (x right, y up, the unit looks towards -z). They are computed from the state of the simulation
## only: where the unit stands, its heading, standing or crouching, what its combat state does with the arms (guard, swing, a bow
## drawn). Never from the skeleton on screen, so a shot or a blow gives the same result at every animation level and with no visual.
## Every field is written in the .tres.
##
## The numbers of the rest pose and of the guard are MEASURED on the mannequin at animation level 0 (`tools/measure_hit_volumes.gd`
## prints, per key pose, where each volume end is and where the skeleton has it, in centimetres): the volumes follow the pose that is
## DRAWN, not an idealised body. The fighting stance is not symmetric (shield foot forward, sword shoulder back), and the shoulders
## are already turned at rest.

@export_group("Standing")
## The centre of the head is this far from the point of the eyes (x right, y up, z back, m) at rest; the sphere has this radius.
@export var head_offset: Vector3 = Vector3(0.03, 0.02, -0.04)
@export var head_radius: float = 0.13
## Torso: a vertical capsule between these heights (m), standing, this wide. Its ends sit this far behind the foot point (the fighting
## stance leans the trunk behind it: the hips are 9 cm back, the chest 6 cm).
@export var torso_bottom: float = 0.95
## It stops where the head begins: its rounded top (+ the radius) must not rise in front of the head sphere, or a shot at the
## chin would be a body shot and the band of the head would be too thin.
@export var torso_top: float = 1.3
@export var torso_radius: float = 0.2
@export var torso_bottom_back: float = 0.1
@export var torso_top_back: float = 0.06
@export var arm_radius: float = 0.07
@export var leg_radius: float = 0.1

@export_group("Rest pose (the shoulders turned, the hands hanging, the feet in the fighting stance)")
## The line between the shoulders at rest, seen from above: it is turned about the vertical (the left shoulder, the shield's, forward)
## by this angle, is this long over two, and its middle is here (x right, z back, m) at this height. Measured on the upper arm bones.
@export var rest_shoulder_turn_degrees: float = 18.4
@export var rest_shoulder_half_width: float = 0.191
@export var rest_shoulder_centre: Vector2 = Vector2(-0.0105, 0.0755)
@export var shoulder_height: float = 1.4
## Where the hands hang (x right, y up, z back, m), the left one is the shield's.
@export var rest_hand_left: Vector3 = Vector3(-0.339, 0.891, -0.003)
@export var rest_hand_right: Vector3 = Vector3(0.288, 0.914, 0.19)
## The legs: hip and foot of each side (the shield foot forward, the sword foot back).
@export var hip_left: Vector3 = Vector3(-0.074, 0.893, 0.018)
@export var hip_right: Vector3 = Vector3(0.099, 0.893, 0.059)
@export var foot_left: Vector3 = Vector3(-0.195, 0.103, -0.127)
@export var foot_right: Vector3 = Vector3(0.162, 0.104, 0.267)

@export_group("Guard (BLOCKING, BLOCK_IMPACT)")
## The shoulders turn further, the shield hand goes up and in front of the chest. The guard is reached as the shield is raised
## (`state_progress` of BLOCKING; 1 in BLOCK_IMPACT).
@export var guard_shoulder_turn_degrees: float = 38.0
@export var guard_shoulder_half_width: float = 0.19
@export var guard_shoulder_centre: Vector2 = Vector2(-0.01, 0.065)
@export var guard_hand_left: Vector3 = Vector3(0.115, 1.22, -0.33)
@export var guard_hand_right: Vector3 = Vector3(0.25, 0.9, 0.26)
## The lift of the shield arm (ShieldStance.guard_lift) the left hand above was measured with. A shield held with another lift (the pointed shield
## is held lower in its face, so the arm goes higher for the same guard) moves the guard hand by the difference.
@export var guard_lift_reference: Vector3 = Vector3(0.0, 0.22, 0.0)

@export_group("Crouch (crouched, no guard up)")
## The crouched pose, measured the same way: the head leans forward, the knees are bent, the hips go back. The guard and a weapon in
## the hands use the standing pose lowered to the crouched eye height instead.
@export var crouch_head: Vector3 = Vector3(-0.08, 0.95, -0.26)
@export var crouch_trunk_bottom: Vector3 = Vector3(-0.06, 0.58, 0.25)
@export var crouch_trunk_top: Vector3 = Vector3(-0.08, 0.82, 0.08)
@export var crouch_shoulder_left: Vector3 = Vector3(-0.3, 0.86, -0.04)
@export var crouch_shoulder_right: Vector3 = Vector3(0.11, 0.9, -0.04)
@export var crouch_hand_left: Vector3 = Vector3(-0.46, 0.44, 0.18)
@export var crouch_hand_right: Vector3 = Vector3(0.31, 0.53, 0.06)
@export var crouch_hip_left: Vector3 = Vector3(-0.12, 0.46, 0.22)
@export var crouch_hip_right: Vector3 = Vector3(0.05, 0.49, 0.23)
@export var crouch_foot_left: Vector3 = Vector3(-0.2, 0.1, -0.22)
@export var crouch_foot_right: Vector3 = Vector3(0.16, 0.19, 0.32)

@export_group("Arms in action")
## (The sword arm of a blow is not here: it is baked tick by tick, BakedBlow, docs/TECH.md 5.10.)
## The hands of a bow (measured at the full stance of the longbow: its shift is in them): the bow hand held out, the string hand on the nock
## before the string is drawn.
@export var bow_hand: Vector3 = Vector3(0.03, 1.45, -0.54)
@export var bow_nock_hand: Vector3 = Vector3(0.06, 1.47, -0.32)
## A crossbow held against the chest: the shoulders, and the two hands (the fore end, the grip).
@export var crossbow_shoulder_turn_degrees: float = 22.7
@export var crossbow_shoulder_half_width: float = 0.233
@export var crossbow_shoulder_centre: Vector2 = Vector2(0.015, -0.03)
@export var crossbow_shoulder_height: float = 1.345
@export var crossbow_hand_left: Vector3 = Vector3(0.04, 1.32, -0.61)
@export var crossbow_hand_right: Vector3 = Vector3(0.08, 1.28, -0.18)
## The string hand of a bow, once the string is drawn from this tension (0..1) on: it is at the anchor, by the face (measured on the
## mannequin at full draw: 18 cm to the right of the eye's line of the unit once the upper body has shifted back, 10 cm below the eye,
## 4 cm behind it, with the head), not out in front of the chest.
@export_range(0.0, 1.0) var string_hand_from_tension: float = 0.25
@export var string_hand_side: float = 0.18
@export var string_hand_below_eye: float = 0.10
@export var string_hand_back: float = 0.04

@export_group("Archer standing side on (UnitRanged.stance_angle)")
## The angle the trunk turns by is the weapon's (`stance_turn_degrees`) on top of the rest angle; the shoulder joints turn this much
## more (the collar bones go with the chest: the upper arm line is at 91.5 degrees on screen for a body turned by 60 + 18.4).
## At the full stance the line between the shoulders is this long over two and its middle is here (x right, z back, m), before the
## `stance_shift` of the weapon moves the whole upper body.
@export var stance_shoulder_extra_degrees: float = 13.1
@export var stance_shoulder_half_width: float = 0.225
@export var stance_shoulder_centre: Vector2 = Vector2(0.005, 0.005)
