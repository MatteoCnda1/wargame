class_name ProjectileData
extends Resource
## One kind of arrow or bolt: what it weighs, how the air slows it, what it does to a body and to a shield.
## Balance data (game/data/ranged/*.tres). Every field is written in the .tres, not only the ones that differ.

@export var display_name: String = "Bodkin arrow"
## Ammunition class: weapons that use the same id share one quiver count ("arrow", "bolt").
@export var ammo_id: StringName = &"arrow"

@export_group("Flight")
## Mass in kilograms (a war arrow with its head: 55 to 80 g).
@export var mass: float = 0.065
## Drag coefficient times frontal area (m^2), fletching and a little yaw included. With the air density of
## ProjectileRules it gives the drag per metre k = rho * CdA / (2 m) of Ballistics.
@export var drag_area: float = 0.0002
## The speed at which `damage_*` is dealt. The damage is scaled by (speed / reference_speed) ^ damage_exponent
## (kinetic energy for 2), clamped to [min_energy_scale, max_energy_scale].
@export var reference_speed: float = 53.0
@export var damage_exponent: float = 2.0
@export var min_energy_scale: float = 0.15
@export var max_energy_scale: float = 1.25
## Below this speed (m/s) a hit does no damage: the shaft only falls (a spent arrow).
@export var min_damage_speed: float = 9.0

@export_group("Damage (per damage type, at the reference speed)")
@export var slash_damage: float = 0.0
@export var blunt_damage: float = 0.0
@export var pierce_damage: float = 34.0
## Fraction of the armour resistance this projectile ignores (0 = none, 1 = all): a bodkin point or a bolt
## finds the gaps and pierces the plate better than a thrust of the sword.
@export_range(0.0, 1.0) var armor_piercing: float = 0.1
## Attack force for the reactions of the victim (Unit.AttackKind: 0 light, 1 heavy). A heavy hit staggers.
@export_range(0, 1) var attack_kind: int = 0
## Stagger of the victim in ticks when the hit goes through (0 = none; only for a heavy projectile).
@export var stagger_ticks: int = 0
## Push of the victim along the flight direction (m/s), the same small shove as a blow.
@export var shove_speed: float = 0.35

@export_group("Shield")
## Stamina the shield bearer pays when this projectile lands in the shield.
@export var shield_stamina_cost: float = 4.0

@export_group("Geometry (stuck projectile)")
## Length of the shaft with its head (metres): the drawing and the part left outside the target.
@export var length: float = 0.82
## How deep it goes into a body, a shield, the ground (metres).
@export var embed_body: float = 0.16
@export var embed_shield: float = 0.07
@export var embed_ground: float = 0.18


## Drag per metre in air of `air_density` (kg/m^3).
func drag_k(air_density: float) -> float:
	return Ballistics.drag_per_meter(mass, drag_area, air_density)


## Damage of one type at `speed` m/s (before zone and armour).
func damage_for_type(damage_type: int) -> float:
	match damage_type:
		0:
			return slash_damage
		1:
			return blunt_damage
		2:
			return pierce_damage
	return 0.0


## The energy factor of a hit at `speed`: 1.0 at the reference speed.
func energy_scale(speed: float) -> float:
	if not is_finite(speed) or speed < min_damage_speed or reference_speed <= 0.0:
		return 0.0
	return clampf(pow(speed / reference_speed, damage_exponent), min_energy_scale, max_energy_scale)
