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


@export_group("Scenery")
## A blow that reached a volume still does not land when scenery stands between the attacker and the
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
