class_name DamageRules
extends Resource
## Global combat rules shared by every unit.

## Damage multiplier per zone: [head, torso, arms, legs].
@export var zone_multipliers: PackedFloat32Array = PackedFloat32Array([2.0, 1.0, 0.6, 0.7])
## Armor never removes more than this fraction of a damage type.
@export_range(0.0, 1.0) var max_resistance: float = 0.9
## An unblocked heavy hit staggers its victim.
@export var heavy_staggers: bool = true
@export var stagger_ticks: int = 36
## Stagger after a guard break (stamina gone while blocking).
@export var block_break_stagger_ticks: int = 60


@export_group("Weapon trace")
## A tick is split into this many sub-steps: the blade is tested at each of them, so a fast swing
## cannot jump over a small hitbox (a head is 34 cm wide, the blade turns up to 42 degrees a tick).
@export_range(1, 16) var trace_substeps: int = 4
## Points tested along the blade (guard to tip, both included).
@export_range(2, 16) var trace_points_per_blade: int = 5
## A single ray can report several units lined up behind each other: at most this many.
@export_range(1, 16) var trace_max_targets_per_ray: int = 4
## A blow that reached a hitbox still does not land when scenery stands between the attacker and the
## impact point: a ray goes from `scenery_ray_height` above the attacker's feet (about its shoulders) to
## the impact point, against these physics layers (1 world, 2 vegetation).
@export_flags_3d_physics var scenery_mask: int = 3
@export_range(0.0, 3.0) var scenery_ray_height: float = 1.3
## The ray stops this far (metres) before the impact point: ground that rises to the target's legs, or the
## surface of a wall the target leans against, must not count as standing between the two.
@export_range(0.0, 0.3) var scenery_ray_margin: float = 0.05


func zone_multiplier(zone: int) -> float:
	if zone < 0 or zone >= zone_multipliers.size():
		return 1.0
	return zone_multipliers[zone]
