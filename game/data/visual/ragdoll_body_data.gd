class_name RagdollBodyData
extends Resource
## One physical body of the ragdoll (a bone of the humanoid profile and its joint).

enum Joint { ROOT, BALL, HINGE }

@export var bone: StringName = &"Hips"
## Child bone: gives the length of the body along the bone. Empty = use `length`.
@export var to: StringName = &""
@export var radius: float = 0.1
@export var mass: float = 5.0
@export var joint: Joint = Joint.BALL
## BALL: swing x, twist y, swing z (degrees, symmetric).
@export var limits: Vector3 = Vector3(45, 30, 45)
## HINGE: natural flexion range in degrees, and the model-space axis whose positive rotation bends it.
@export var flexion_range: Vector2 = Vector2(-10, 150)
@export var flexion_axis: Vector3 = Vector3.RIGHT
## Box body (replaces the capsule) when non-zero, metres.
@export var box: Vector3 = Vector3.ZERO
@export var sphere: bool = false
## Length along the bone when `to` is empty, metres.
@export var length: float = 0.0
