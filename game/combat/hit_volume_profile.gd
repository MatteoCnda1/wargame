class_name HitVolumeProfile
extends Resource
## The hit volumes of a unit for projectiles (game/data/combat/hit_volume_profile.tres): a head sphere and capsules for
## the torso, the arms and the legs, in the frame of the unit (x right, y up, the unit looks towards -z). They are
## computed from the state of the simulation only: where the unit stands, its heading, standing or crouching, what its
## combat state does with the arms (guard, swing, a bow drawn). Never from the skeleton on screen, so a shot gives the same
## result at every animation level and with no visual. Every field is written in the .tres.

@export_group("Standing")
## The centre of the head is this far under the eye (m); the sphere has this radius.
@export var head_below_eye: float = 0.04
@export var head_radius: float = 0.13
## Torso: a vertical capsule between these heights (m), standing, this wide.
@export var torso_bottom: float = 0.95
## It stops where the head begins: its rounded top (+ the radius) must not rise in front of the head sphere, or a shot at the
## chin would be a body shot and the band of the head would be too thin.
@export var torso_top: float = 1.3
@export var torso_radius: float = 0.2
## Shoulders and arms.
@export var shoulder_height: float = 1.4
@export var shoulder_half_width: float = 0.24
@export var arm_radius: float = 0.07
## Where a hanging hand is (m below the shoulder, and out to the side).
@export var hand_hang_drop: float = 0.62
@export var hand_hang_out: float = 0.05
## Legs: from the hip to the foot, this far from the middle.
@export var hip_height: float = 0.95
@export var foot_height: float = 0.06
@export var leg_half_gap: float = 0.1
@export var leg_radius: float = 0.1

@export_group("Arms in action")
## The shield arm in guard: the hand is this far forward and this high (m).
@export var guard_hand_forward: float = 0.5
@export var guard_hand_height: float = 1.2
## ... and this far to the side of the middle (m).
@export var guard_hand_side: float = 0.1
## The sword arm during a swing.
@export var swing_hand_forward: float = 0.55
@export var swing_hand_height: float = 1.35
@export var swing_hand_side: float = 0.1
## Both hands forward with a bow or a crossbow.
@export var ranged_hand_forward: float = 0.55
@export var ranged_hand_height: float = 1.3
@export var ranged_hand_side: float = 0.12
## The string hand of a bow, once the string is drawn from this tension (0..1) on: it is at the anchor, by the face (measured on the
## mannequin: about 6 cm to the right of the eye, 12 cm below it, 10 cm behind it, with the head), not out in front of the chest.
@export_range(0.0, 1.0) var string_hand_from_tension: float = 0.25
@export var string_hand_side: float = 0.06
@export var string_hand_below_eye: float = 0.12
@export var string_hand_back: float = 0.10
## An archer standing side on (UnitRanged.stance_angle): the shoulders turn about the spine, that far behind the foot point (m); the
## head, the top of the trunk and the shoulders also move by `UnitRanged.stance_offset`.
@export var stance_pivot_back: float = 0.065
