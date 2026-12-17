class_name BirdSpecies
extends Resource
## One kind of bird call of the ambience: its recorded variants, how loud and how high it is, and where it sings.

@export var species_name: StringName = &"bird"
## The variants of the call (short mono clips). One is picked by the seeded generator, never by the engine's own.
@export var calls: Array[AudioStream] = []
## Level of the call (dB) at the nominal distance `unit_size`.
@export var volume_db: float = -8.0
@export var pitch_range: Vector2 = Vector2(0.95, 1.05)
## How well it likes: open ground, a forest edge, deep forest, the river bank (relative weights, 0..1).
@export var affinity: Vector4 = Vector4(0.2, 1.0, 0.6, 0.3)
## How common it is among the others.
@export var weight: float = 1.0
## Height (m) of the singer above the ground: a tree top, or the ground.
@export var height_range: Vector2 = Vector2(4.0, 12.0)
## Distance (m) at which the call is at its nominal level, and beyond which it is not heard.
@export var unit_size: float = 6.0
@export var max_distance: float = 130.0
## An alarm call: used when the birds take off (not for the ordinary song).
@export var alarm: bool = false
## How many calls a bird gives from one perch before it flies to another (min, max). A skylark sings its whole song at once,
## a cuckoo calls a dozen times from the same branch.
@export var calls_per_perch: Vector2i = Vector2i(2, 5)
## A bird that gathers on the dead after a fight (carrion crow, raven).
@export var scavenger: bool = false
