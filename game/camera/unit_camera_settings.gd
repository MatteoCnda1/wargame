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
@export var arm_length: float = 3.0
## Distance of the pivot to the side. +1 side = right shoulder.
@export var shoulder_offset: float = 1.3
## +1 = over the right shoulder, -1 = left.
@export_range(-1, 1, 2) var shoulder_side: int = 1
## Extra pitch (degrees, negative = looking down) added to the unit's look pitch.
@export var pitch_offset_degrees: float = -14.0
## Third person: the arm that holds the camera behind the unit turns up and down with the look only this far (degrees); beyond it
## the camera stays where it is and only its view goes on turning. Looking straight up would swing the camera behind the feet,
## under the ground, and the ground would shorten the arm to nothing.
@export_range(0.0, 89.0) var arm_pitch_limit_degrees: float = 35.0
@export var fov: float = 72.0
## Layers the camera cannot go through: 1 `world` and 2 `vegetation`, not the units.
@export_flags_3d_physics var collision_mask: int = 3
@export var collision_radius: float = 0.25
@export var collision_margin: float = 0.05
## How fast the shoulder offset may shrink next to an obstacle (metres per second): without a limit a
## thin trunk beside the pivot makes the camera jump a metre in one frame.
@export var shoulder_shrink_speed: float = 12.0
## How fast the shoulder offset grows back once the wall is gone (metres per second). It shrinks at `shoulder_shrink_speed`.
@export var shoulder_return_speed: float = 4.0

@export_group("First person")
@export var first_person_fov: float = 85.0
## Used when the visual has no `head` socket (metres above the unit's origin).
@export var fallback_eye_height: float = 1.6

@export_group("Clipping planes")
## Near and far plane of the camera (metres), for both views. Near is small so that the shield and the
## sword held in front of the eyes are not cut; far covers the whole map.
@export var near_plane: float = 0.05
@export var far_plane: float = 4000.0

@export_group("Aim")
## How fast the view goes into the aim of a bow or a crossbow and comes out of it (blend per second).
@export var aim_blend_per_second: float = 7.0
## Third person while aiming: the camera stays over the right shoulder, this far to the side of the pivot (metres; the
## shoulder offset above is for walking). The arrow does not leave from the camera: the controller turns the command
## towards the point the reticle covers (see AimConvergence).
@export var aim_shoulder_offset: float = 0.55
## Third person while aiming: the pivot is this high above the head socket (metres), lower than walking so that the
## camera looks along the arm that holds the bow.
@export var aim_pivot_above_head: float = 0.08
## Layers the reticle ray looks at: 1 `world`, 2 `vegetation` and 4 `units`.
@export_flags_3d_physics var aim_probe_mask: int = 7
## How far the reticle ray looks for something to aim at (metres); beyond, or on nothing, the arrow is pointed at the sighting
## distance of the weapon.
@export var aim_probe_distance: float = 400.0
## While aiming the camera keeps at least this far (metres) from the middle of the head, whatever lies behind the archer: a wall that
## shortens the arm would otherwise bring the camera into the zone where the body dissolves (ProximityFade `fade_max_distance` + the
## radius of the head + a hand). The head is never see-through in the aim.
@export var aim_head_clearance: float = 0.85
## The reticle changes its look (RangedHud) when something stops the arrow between the bow and the point the reticle covers
## although the camera sees past it. A thing the camera ray met is itself on the line of the arrow a little before the point
## when the line comes in at a slant: the line has to be blocked by more than this many metres before the point to count.
@export var aim_blocked_margin: float = 0.4
## The test of the arrow's way (the arc against the world, the volumes and the shields of the units near it) costs about 0.15 to 0.6 ms
## at 150 units; the reticle only shows the state, so it is worked out once every this many ticks (the last answer is kept in between).
@export var aim_blocked_every_ticks: int = 3

@export_group("Look")
## Local player: read the controller's live look instead of the tick-sampled one.
@export var use_live_look: bool = true

@export_group("Shake")
## Camera shake when the unit hits or is hit, parries or clashes (a trauma that decays; the
## HitReaction of the blow says how much it adds). Light and sober on purpose.
@export var shake_enabled: bool = true
## Rotation (degrees) at full trauma; the shake grows with trauma squared.
@export_range(0.0, 6.0) var shake_max_degrees: float = 1.6
## Trauma lost per second.
@export_range(0.5, 10.0) var shake_decay_per_second: float = 3.2
## Speed of the noise (cycles per second).
@export_range(1.0, 40.0) var shake_frequency: float = 17.0
## Share of the shake kept in first person (the camera is the eyes: a little more is felt there).
@export_range(0.0, 2.0) var shake_first_person_scale: float = 1.0
