class_name UnitCameraSettings
extends Resource
## Balance of the unit camera (docs/TECH.md 5.1). Third person: the pivot sits above the head of the
## unit, the view looks a little downwards and the camera is pushed to the side, so that an enemy
## standing right in front of the unit stays readable instead of hiding behind its back.

@export_group("Third person")
## The pivot is this high above the `head` socket (metres). The head is at 1.62 m, so 0.28 gives a
## pivot at about 1.9 m: above the head, so the unit's body does not cut the view horizontally.
@export var pivot_above_head: float = 0.28
## Distance behind the pivot.
@export var arm_length: float = 3.4
## Distance of the pivot to the side. +1 side = right shoulder.
@export var shoulder_offset: float = 1.05
## +1 = over the right shoulder, -1 = left.
@export_range(-1, 1, 2) var shoulder_side: int = 1
## Extra pitch (degrees, negative = looking down) added to the unit's look pitch.
@export var pitch_offset_degrees: float = -9.0
@export var fov: float = 72.0
## Layers the camera cannot go through: 1 `world` and 2 `vegetation`, not the units.
@export_flags_3d_physics var collision_mask: int = 3
@export var collision_radius: float = 0.25
@export var collision_margin: float = 0.05
## A wall closer than `shoulder_offset` plus this to the pivot (to the side) pulls the shoulder back.
@export var wall_clearance: float = 0.3
## How fast the shoulder offset grows back once the wall is gone (metres per second). It shrinks at once.
@export var shoulder_return_speed: float = 4.0

@export_group("First person")
@export var first_person_fov: float = 85.0
## Used when the visual has no `head` socket (metres above the unit's origin).
@export var fallback_eye_height: float = 1.6

@export_group("Look")
## Local player: read the controller's live look instead of the tick-sampled one.
@export var use_live_look: bool = true
