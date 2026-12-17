class_name WeaponData
extends Resource
## Melee weapon balance data. Every duration is in physics ticks (60 per second).
## Per-combo arrays hold one value per light attack of the chain (index = combo_index).

const KIND_HEAVY: int = 1  ## Same value as Unit.AttackKind.HEAVY (checked by a test).

@export var display_name: String = "Arming sword"

@export_group("Damage per type")
@export var slash_damage: float = 30.0
@export var blunt_damage: float = 0.0
@export var pierce_damage: float = 0.0

@export_group("Attack multipliers")
@export var light_damage_mult: PackedFloat32Array = PackedFloat32Array([1.0, 1.0, 1.35])
@export var heavy_damage_mult: float = 2.2

@export_group("Light attack timings (ticks)")
@export var light_windup_ticks: PackedInt32Array = PackedInt32Array([10, 10, 14])
@export var light_active_ticks: PackedInt32Array = PackedInt32Array([6, 6, 7])
@export var light_recovery_ticks: PackedInt32Array = PackedInt32Array([16, 16, 34])
## A press in the last N ticks of a recovery (or N ticks after it) continues the chain.
@export var combo_window_ticks: int = 12

@export_group("Heavy attack timings (ticks)")
## Holding the attack button this long (from the press) turns the attack into a heavy one.
@export var heavy_hold_threshold_ticks: int = 18
## Charge time after the upgrade; release is possible once it has elapsed.
@export var heavy_windup_ticks: int = 24
## Auto-release after this many ticks of extra holding.
@export var heavy_max_hold_ticks: int = 60
@export var heavy_active_ticks: int = 9
@export var heavy_recovery_ticks: int = 40

@export_group("Stamina")
@export var light_stamina_cost: PackedFloat32Array = PackedFloat32Array([10.0, 10.0, 14.0])
## Paid when the attack becomes heavy (on top of the light cost paid at the press).
@export var heavy_extra_stamina_cost: float = 16.0

@export_group("Movement while attacking")
@export var light_move_mult: float = 0.5
@export var heavy_move_mult: float = 0.35

@export_group("Geometry (reach and trace length)")
## Id of the modelled weapon in assets/models/weapons/ (`arming_sword`). Empty: the grey box sword of the greybox, sized from the two
## lengths below. With a model, the lengths must be those of the model (a test compares them with its markers and its mesh).
@export var model_id: StringName = &""
## Distance from the hand to the guard. The visual places TraceGuard here along the blade axis.
@export var grip_length: float = 0.2
## Distance from the guard to the tip (TraceTip). Reach is balance data: the visual follows it.
@export var blade_length: float = 0.9

@export_group("Blade (baked blows, docs/TECH.md 5.10)")
## The blows of this weapon baked from the animation (tools/bake_blades.gd): where the weapon is at every sub-step of every tick of
## the active phase. The reach is NOT in it: the simulation puts the guard at `grip_length` and the tip at `grip_length + blade_length`
## along the baked axis, so the numbers above and below decide how far a blow goes.
@export var baked_blows: BladeBake
## Width of the blade between its two edges, and the thickness the blade has for a contact (metres, a margin round the blade line).
@export var blade_width: float = 0.05
@export var blade_contact_radius: float = 0.02
## A blow is a thrust when the blade moves along its own axis at least this much (the share of its speed) and touches with the last
## `thrust_tip_fraction` of the blade: the point, not the edge.
@export_range(0.0, 1.0) var thrust_axis_ratio: float = 0.65
@export_range(0.0, 1.0) var thrust_tip_fraction: float = 0.25
## What a thrust does, instead of the damage per type above (0 = a thrust cuts like a cut): armour that stops a cut may not stop a point.
@export var thrust_pierce_damage: float = 0.0
## A blow is flat when the blade moves across its thickness at least this much (the share of its speed): the flat leads, not an edge.
@export_range(0.0, 1.0) var flat_motion_ratio: float = 0.8
## A cut that lands with the flat of the blade (the blade moves across its width, not along its edge) does this share of its damage.
@export_range(0.0, 1.0) var flat_damage_mult: float = 1.0

@export_group("Parry (docs/TECH.md 5.13)")
## The parts of the weapon that stop another blade (the blade of a sword, the shaft and the iron of a polearm). The first one is the part
## that strikes: its leverage is the one of a blow. A weapon with none does not parry and meets no blade.
@export var parry_segments: Array[ParrySegment] = []
## A guard made with the weapon (no shield needed) only covers once it has been raised this long (ticks).
@export var parry_raise_ticks: int = 8
## The force of a guard made with this weapon, against the damage multiplier of a blow (1.0 = a light blow).
@export var parry_force: float = 1.0
## The guard made with the weapon alone (no shield: with one the weapon is where the animation `Block` draws it, baked in the BladeBake): the
## origin of the weapon (the hand, unit frame, x right, y up, the unit looks towards -z) and the direction of the blade from the guard to the
## tip. No clip draws this guard yet: the visual follows it by reach. The pose is a high diagonal ward (a hanging guard): the hand at the right
## of the chest and ahead of it, the blade rising ahead and across to the left, so that a cut comes onto it before it reaches the body. It is the
## pose of a grid that, from 1.2 to 1.8 m, meets first (before any body part) the most baked blows: the second horizontal cut (left to right),
## the overhead cut and the heavy blow. The first cut (right to left, at the belt) goes under it: one ward does not cover every line.
@export var parry_grip: Vector3 = Vector3(0.3, 1.2, -0.4)
@export var parry_axis: Vector3 = Vector3(-0.366, 0.658, -0.658)
## Duration of the reaction of a guard made with the weapon that took a blow (ticks).
@export var parry_impact_ticks: int = 8

@export_group("Fallbacks for incomplete data")
## Used when a per-combo array is empty, so a half-filled .tres still behaves sensibly.
@export var fallback_windup_ticks: int = 10
@export var fallback_active_ticks: int = 6
@export var fallback_recovery_ticks: int = 16
@export var fallback_stamina_cost: float = 10.0
@export var fallback_attack_multiplier: float = 1.0


func damage_for_type(damage_type: int) -> float:
	match damage_type:
		0:
			return slash_damage
		1:
			return blunt_damage
		2:
			return pierce_damage
	return 0.0


func combo_count() -> int:
	return light_windup_ticks.size()


func attack_multiplier(attack_kind: int, combo_index: int) -> float:
	if attack_kind == KIND_HEAVY:
		return heavy_damage_mult
	return _at(light_damage_mult, combo_index, fallback_attack_multiplier)


func windup_ticks(attack_kind: int, combo_index: int) -> int:
	if attack_kind == KIND_HEAVY:
		return heavy_windup_ticks
	return _at_int(light_windup_ticks, combo_index, fallback_windup_ticks)


func active_ticks(attack_kind: int, combo_index: int) -> int:
	if attack_kind == KIND_HEAVY:
		return heavy_active_ticks
	return _at_int(light_active_ticks, combo_index, fallback_active_ticks)


func recovery_ticks(attack_kind: int, combo_index: int) -> int:
	if attack_kind == KIND_HEAVY:
		return heavy_recovery_ticks
	return _at_int(light_recovery_ticks, combo_index, fallback_recovery_ticks)


func stamina_cost(combo_index: int) -> float:
	return _at(light_stamina_cost, combo_index, fallback_stamina_cost)


func move_mult(attack_kind: int) -> float:
	return heavy_move_mult if attack_kind == KIND_HEAVY else light_move_mult


func _at(values: PackedFloat32Array, index: int, fallback: float) -> float:
	if values.is_empty():
		return fallback
	return values[clampi(index, 0, values.size() - 1)]


func _at_int(values: PackedInt32Array, index: int, fallback: int) -> int:
	if values.is_empty():
		return fallback
	return values[clampi(index, 0, values.size() - 1)]


## Where a parry segment starts and ends along the baked axis of the weapon (from its origin, the hand): for the blade, the guard and the tip of this
## weapon, so that the parry follows the blade when its length changes; otherwise the distances of the segment.
func segment_from(segment: ParrySegment) -> float:
	return grip_length if segment.follows_blade else segment.from_distance


func segment_to(segment: ParrySegment) -> float:
	return grip_length + blade_length if segment.follows_blade else segment.to_distance
