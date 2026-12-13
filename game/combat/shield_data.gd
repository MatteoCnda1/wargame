class_name ShieldData
extends Resource
## Shield balance data. Durations in physics ticks.

enum ShieldMaterial { WOOD, METAL }

@export var display_name: String = "Round shield"
## Size of the shield face (metres): drawn at this size, and in first person the bigger it is the
## more of the screen it hides. A round shield has the same width and height.
@export var width: float = 0.66
@export var height: float = 0.66
## What the shield is made of, for the sound of a blocked hit (UnitSoundSet).
@export var material: ShieldMaterial = ShieldMaterial.WOOD
## Fraction of damage removed by a blocked hit (0.85 = the unit takes 15 %).
@export_range(0.0, 1.0) var damage_reduction: float = 0.85
## Stamina paid per impact, multiplied by the attack multiplier of the incoming hit.
@export var stamina_cost_per_impact: float = 14.0
## Total angle (degrees) in front of the unit in which attackers can be blocked.
@export_range(0.0, 360.0) var block_arc_degrees: float = 140.0
## The shield only protects once it has been raised this long.
@export var raise_ticks: int = 6
## Duration of the BLOCK_IMPACT reaction.
@export var impact_ticks: int = 8
@export var move_speed_mult: float = 0.5
## Where the solid shield is in each state (the simulation never reads it from the animation). Null: the default stance.
@export var stance: ShieldStance
## Stamina regeneration multiplier while blocking.
@export var stamina_regen_mult: float = 0.4
