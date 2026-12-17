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
## A shield that is not raised (carried at the side, slung on the back) is still solid: with this on, a blade that meets it stops there
## like an arrow does (damage_reduction, no guard reaction, no stamina). Off: only a shield in guard (BLOCKING, BLOCK_IMPACT) stops
## a blade, as before the baked blades; a carried shield is then a body part that does not matter to a sword (balance decision, TECH 5.10).
@export var stops_blade_when_carried: bool = false
## The shield only protects once it has been raised this long.
@export var raise_ticks: int = 6
## Duration of the BLOCK_IMPACT reaction.
@export var impact_ticks: int = 8
@export var move_speed_mult: float = 0.5
## Where the solid shield is in each state (the simulation never reads it from the animation). Null: the default stance.
@export var stance: ShieldStance
## Stamina regeneration multiplier while blocking.
@export var stamina_regen_mult: float = 0.4

@export_group("Model and shape (phase 2b, weapons-in-hand)")
## Id of the modelled shield in assets/models/weapons/ (`shield_round` or `shield_heater`). Empty: the grey disc of the greybox.
@export var model_id: StringName = &""
## The outline of the face the simulation counts as solid, a CONVEX polygon in metres around the centre of the face (x right and y up
## as seen from the front, counter-clockwise). Empty: an ellipse of `width` x `height` (the round shield). The pointed shield is not a
## disc: its width is that of the top, it narrows to a point (see game/data/combat/scutcheon_shield.tres for the choice). The box of the
## outline is `width` x `height`, centred on the face (a test checks it, and checks the outline against the collision hull of the model).
@export var outline: PackedVector2Array = PackedVector2Array()
## Where the face centre (the middle of the box of the outline, in the thickness of the plank) is in the frame of the model.
@export var face_in_model: Vector3 = Vector3.ZERO
## Where the face centre of THIS shield is, relative to the one of the round shield, when both are held by the same hand (the hand holds the
## model by its `Grip`, whose place in the face differs): in the frame of the shield (x right, y up, z out of the face). The baked blows hold
## the pose of the round shield; the simulation adds this offset, turned with the shield, to follow the other (tools/bake_blades.gd). A test
## recomputes it from the `Grip` markers of the two models.
@export var hold_offset: Vector3 = Vector3.ZERO
## Where the fist closes on the shield, in the frame of its face (x right along the face, y up it, z out of it, m): the handle behind the face.
## The hand of the soldier is there (`UnitVisual._hold_shield_grip`), and so is the end of the volume of his shield arm (`HitVolumes`).
@export var grip_in_face: Vector3 = Vector3.ZERO
