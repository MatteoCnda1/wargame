class_name RagdollProfile
extends Resource
## Bodies, joints and damping of the humanoid ragdoll (game/data/visual/ragdoll_humanoid.tres).
## Collision: layer 5 `ragdoll`, mask 1 `world` (ragdolls push neither units nor each other).

@export var bodies: Array[RagdollBodyData] = []
@export var linear_damp: float = 0.05
@export var angular_damp: float = 3.0
@export var friction: float = 0.9


func total_mass() -> float:
	var sum: float = 0.0
	for body: RagdollBodyData in bodies:
		sum += body.mass
	return sum
