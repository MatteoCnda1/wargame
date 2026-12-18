class_name SoldierBodyProfile
extends Resource
## What makes one soldier's body differ from another's (game/data/visual/soldier_body_profile.tres): the height and the skin, both drawn from
## a seed, and the levels of detail of the MPFB2 body. Presentation only: nothing here reaches the simulation.
##
## `height_for` and `skin_for` are pure functions of (`body_seed`, `unit_id`): the same soldier always has the same body, on any machine
## (RandomNumberGenerator is a fixed algorithm), and the two draws are independent of each other.

## Height of the average soldier (m): the body is modelled at this height (`tools/blender/mpfb_soldier.py`). 1.72 m: the skeletons of the
## battle of Towton (1461); decision of 16/12/2026, GDD 14.
@export var base_height: float = 1.72
## The tallest and the shortest soldier differ from the average by this much at most (m): about +-6 cm, drawn from a normal law
## whose standard deviation is half of it (so that two soldiers out of three are within +-3 cm), drawn again beyond the limit.
@export var height_spread: float = 0.06
## The skins, with the relative weight of each in the draw (same order and size).
@export var skins: Array[Material] = []
@export var skin_weights: PackedFloat32Array = PackedFloat32Array()
@export var face_material: Material
@export var cloth_material: Material
## Distance from the camera (m) where level 1 takes over from level 0, and level 2 from level 1.
@export var lod_distances: PackedFloat32Array = PackedFloat32Array([14.0, 38.0])
## Hysteresis around each of those distances (m): a soldier who stands on the limit does not flicker between two levels.
@export var lod_margin: float = 2.0
## Different battles give different crowds: changed in `body_seed` of the scene, mixed with the unit's number.
@export var salt: int = 7301


## The height of soldier `unit_id` (m).
func height_for(unit_id: int, body_seed: int = 0) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([salt, body_seed, unit_id, "height"])
	# Drawn again where it falls beyond the limit (4.5 % of the draws): cutting it there would put one soldier in twenty-two at exactly +-6 cm.
	for attempt: int in 16:
		var drawn: float = rng.randfn(0.0, height_spread * 0.5)
		if absf(drawn) <= height_spread:
			return base_height + drawn
	return base_height


## The index in `skins` of the skin of soldier `unit_id`.
func skin_for(unit_id: int, body_seed: int = 0) -> int:
	if skins.is_empty():
		return -1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([salt, body_seed, unit_id, "skin"])
	var total: float = 0.0
	for i: int in skins.size():
		total += _weight(i)
	var pick: float = rng.randf() * total
	for i: int in skins.size():
		pick -= _weight(i)
		if pick < 0.0:
			return i
	return skins.size() - 1


func _weight(index: int) -> float:
	return skin_weights[index] if index < skin_weights.size() else 1.0
