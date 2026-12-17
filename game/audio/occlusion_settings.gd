class_name OcclusionSettings
extends Resource
## How sounds are hidden by the world (docs/TECH.md 5.12): the rays of SoundOcclusion, their budget and the three levels of
## bus (clear, muffled, blocked). Shared by the combat sounds (CombatAudio) and the ambience; the values live in a .tres
## (an AmbienceSettings holds one), never in the code.

## Rays per physics tick: for the ambience's own sources, and for the combat sounds (a measure is 3 rays).
@export var ray_budget_per_tick: int = 6
@export var combat_ray_budget_per_tick: int = 6
## The ambience re-measures a source after this long (s).
@export var refresh: float = 0.6
## The first measures of the ambience's layers are staggered over `refresh`, in this many slots (so they do not all fall in one tick).
@export var stagger_slots: int = 8
## Lateral offsets (m) of the two extra rays around the source, in the horizontal plane.
@export var spread: float = 1.6
## Full occlusion lowers the level by this much (dB).
@export var occlusion_db: float = -16.0
## Share of occlusion for a ray that meets a tree trunk (leaves and trunks only dull a sound). A ray that meets a trunk
## is cast again over the relief alone, so a trunk in front of the listener cannot hide a hill behind it.
@export var trunk_occlusion: float = 0.2
## A ray that meets the ground is graded by how much ground rises above the line (a ridge that barely grazes it hides little):
## `relief_samples` points along the ray are compared with the height of the ground; an excess of `relief_full_excess` m or more is a
## full occlusion. A hit more than `relief_ground_tolerance` m above the ground at that spot is a wall or a rock: full.
@export var relief_full_excess: float = 4.0
@export var relief_samples: int = 10
@export var relief_ground_tolerance: float = 1.0
## Occlusion above which a source plays on the muffled bus, and on the blocked bus.
@export var muffled_from: float = 0.2
@export var blocked_from: float = 0.6
## Hysteresis (a source does not flip between buses for a small change).
@export var hysteresis: float = 0.08
## A sound closer than this to the listener is never measured (what is next to you is heard).
@export var min_distance: float = 12.0
## Combat sounds: a measured cell is kept this long (s) and has this side (m).
@export var combat_cache_seconds: float = 0.5
@export var combat_cell: float = 3.0
## Layers of the physics world a ray meets: terrain, rocks and walls (world), trunks (vegetation).
@export_flags_3d_physics var world_mask: int = 1
@export_flags_3d_physics var trunk_mask: int = 2
