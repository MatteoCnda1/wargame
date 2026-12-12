class_name UnitHitboxes
extends Node
## Registry of the unit's damage zones. The visual owns the Hitbox nodes (greybox: Area3D on the
## capsule; real model: areas attached to bones); this component finds them and gives the weapon
## traces what they need.

var unit: Unit
var hitboxes: Array[Hitbox] = []
var _rids: Array[RID] = []


func setup(owner_unit: Unit) -> void:
	unit = owner_unit


## Registers every Hitbox under the unit. Call again if the visual changes.
func collect() -> void:
	hitboxes.clear()
	_rids.clear()
	for node: Node in unit.find_children("*", "Hitbox", true, false):
		var hitbox := node as Hitbox
		hitbox.unit = unit
		hitboxes.append(hitbox)
		_rids.append(hitbox.get_rid())


## RIDs of the unit's own hitboxes, excluded from its weapon traces.
func rids() -> Array[RID]:
	return _rids


func set_enabled(enabled: bool) -> void:
	for hitbox: Hitbox in hitboxes:
		hitbox.set_active(enabled)


## Pushes the hitbox transforms to the physics server now (the engine otherwise does it at the
## end of the tick). Tests that step units by hand call this once every unit has ticked.
func flush_transforms() -> void:
	for hitbox: Hitbox in hitboxes:
		hitbox.force_update_transform()
