class_name MatchPlan
extends RefCounted
## Works out who stands where at the start of a match, from the setup, the catalog and nothing else: no node, no random
## draw. The same setup always gives the same list (a test compares two), which is what lets a rematch with the same seed
## start the same battle. Armies face each other around the centre of the map, each in ranks: the commander at the
## front in the middle, the swordsmen in front, the crossbowmen behind them and the archers at the back.

## `Unit.unit_id` of a soldier is `army_id * UNIT_ID_STRIDE + index + 1`: no two soldiers share one.
const UNIT_ID_STRIDE: int = 1000
## Width over depth of a block of soldiers: a battle line is wider than deep.
const BLOCK_ASPECT: float = 1.6
const _DEPTH_ORDER: Array[int] = [0, 2, 1] # weapon slot (sword, bow, crossbow) -> rank order: sword, crossbow, bow


static func build(setup: MatchSetup, catalog: MatchCatalog) -> Array[PlannedSoldier]:
	var soldiers: Array[PlannedSoldier] = []
	var map := catalog.map(setup.map_id)
	if map == null:
		return soldiers
	var armies := setup.armies.size()
	for i: int in armies:
		var entry := setup.armies[i]
		var template := catalog.army_template(entry.template_id)
		if template == null:
			continue
		var angle := deg_to_rad(map.axis_degrees + 360.0 * float(i) / float(armies))
		var toward_army := Vector2(sin(angle), cos(angle)) # from the centre of the field to this army
		var across := Vector2(cos(angle), -sin(angle))
		var front := map.field_centre + toward_army * (map.start_distance * 0.5)
		var yaw := atan2(toward_army.x, toward_army.y) # faces the centre
		var roles := _roles_in_order(template, entry.size)
		var slots := _slots(roles.size())
		for k: int in roles.size():
			var role: ArmyRole = roles[k]
			var slot := slots[k]
			var soldier := PlannedSoldier.new()
			soldier.army_id = entry.army_id
			soldier.index = k
			soldier.unit_id = entry.army_id * UNIT_ID_STRIDE + k + 1
			soldier.role = role
			soldier.is_commander = k == 0
			soldier.is_player = k == 0 and entry.is_human()
			soldier.player_id = entry.player_id if soldier.is_player else 0
			var lateral := (float(slot.x) - float(_columns(roles.size()) - 1) * 0.5) * map.spacing.x
			var depth := float(slot.y) * map.spacing.y
			soldier.position = front + toward_army * depth + across * lateral
			soldier.yaw = yaw
			soldier.ai_seed = setup.seed_for(entry.army_id, k)
			soldiers.append(soldier)
	return soldiers


## The roles of an army of `total`, the commander first, then by rank order.
static func _roles_in_order(template: ArmyTemplate, total: int) -> Array[ArmyRole]:
	var result: Array[ArmyRole] = []
	var lead := template.commander_role()
	if lead == null or total < 1:
		return result
	result.append(lead)
	var counts := template.role_counts(total)
	var order: Array[int] = []
	for i: int in template.roles.size():
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		var ka: int = _DEPTH_ORDER.find(template.roles[a].weapon_slot)
		var kb: int = _DEPTH_ORDER.find(template.roles[b].weapon_slot)
		return ka < kb or (ka == kb and a < b))
	for i: int in order:
		for n: int in counts[i]:
			result.append(template.roles[i])
	# A template with no other role fills the rest with its commander's kind (a lone soldier needs nothing).
	while result.size() < total:
		result.append(lead)
	return result


static func _columns(count: int) -> int:
	return maxi(1, ceili(sqrt(float(count) * BLOCK_ASPECT)))


## The places of a block of `count` soldiers as (column, rank), the front middle first, then outward and backward.
static func _slots(count: int) -> Array[Vector2i]:
	var columns := _columns(count)
	var slots: Array[Vector2i] = []
	for rank: int in ceili(float(count) / float(columns)):
		for column: int in columns:
			slots.append(Vector2i(column, rank))
	var middle := float(columns - 1) * 0.5
	slots.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if a.y != b.y:
			return a.y < b.y
		var da := absf(float(a.x) - middle)
		var db := absf(float(b.x) - middle)
		return da < db or (da == db and a.x < b.x))
	return slots.slice(0, count)
