class_name ArmyTemplate
extends Resource
## A ready-made army (GDD 5.1 and 14: composition by templates, not by points): its name, its kinds of soldier and the
## commander. The size of the army is chosen at the setup; `role_counts` shares the soldiers between the kinds.

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
## The soldiers that are not the commander, by kind.
@export var roles: Array[ArmyRole] = []
## The commander: the best equipped soldier, the one the player plays in his army (GDD 3). Null: the first role.
@export var commander: ArmyRole


## The soldiers of each kind for an army of `total` (the commander counted in the total): the shares of `weight`, the
## remainders given to the largest shares first, ties to the first kind. Always sums to `total - 1` for the roles.
func role_counts(total: int) -> PackedInt32Array:
	var counts := PackedInt32Array()
	counts.resize(roles.size())
	var rest: int = maxi(total - 1, 0)
	var weights: int = 0
	for role: ArmyRole in roles:
		weights += maxi(role.weight, 0)
	if rest == 0 or weights == 0:
		return counts
	var remainders: Array[Vector2i] = [] # (remainder, index)
	var given: int = 0
	for i: int in roles.size():
		var part: int = rest * maxi(roles[i].weight, 0)
		counts[i] = part / weights
		given += counts[i]
		remainders.append(Vector2i(part % weights, i))
	remainders.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x > b.x or (a.x == b.x and a.y < b.y))
	var left: int = rest - given
	for k: int in left:
		counts[remainders[k % remainders.size()].y] += 1
	return counts


func commander_role() -> ArmyRole:
	if commander != null:
		return commander
	return roles[0] if not roles.is_empty() else null


## "5 épéistes, 2 archers" for a size, for the setup screen.
func describe(total: int) -> String:
	var counts := role_counts(total)
	var parts := PackedStringArray()
	var lead := commander_role()
	if lead != null:
		parts.append("1 %s" % lead.display_name.to_lower())
	for i: int in roles.size():
		if counts[i] > 0:
			parts.append("%d %s" % [counts[i], roles[i].display_name.to_lower()])
	return ", ".join(parts)
