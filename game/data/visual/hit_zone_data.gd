class_name HitZoneData
extends Resource
## One damage zone of a humanoid: a simple shape riding on a bone (docs/TECH.md §5.2).
## The shape is expressed in the bone's own frame: +Y runs along the bone (towards its child for
## the limbs, up for the spine and head), the origin is the bone's joint.

enum Shape { SPHERE, CAPSULE, BOX }

@export var bone: StringName = &"Chest"
## Unit.Zone value: 0 HEAD, 1 TORSO, 2 ARMS, 3 LEGS (same order as the simulation's enum).
@export_range(0, 3) var zone: int = 1
@export var shape: Shape = Shape.BOX
## Sphere and capsule radius, metres.
@export var radius: float = 0.1
## Capsule length along the bone, from its joint (metres).
@export var length: float = 0.3
## Box size, metres (bone frame).
@export var size: Vector3 = Vector3(0.3, 0.3, 0.2)
## Centre of a sphere or box in the bone frame (a capsule starts at the joint and runs along +Y).
@export var center: Vector3 = Vector3.ZERO
