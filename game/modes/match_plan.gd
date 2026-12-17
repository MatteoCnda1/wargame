class_name MatchPlan
extends RefCounted
## Works out who stands where at the start of a match, from the setup, the catalog and nothing else: no node, no random
## draw. The same setup always gives the same list (a test compares two), which is what lets a rematch with the same seed
## start the same battle. Armies face each other around the centre of the map. Each has a block of swordsmen in ranks,
## the commander at the front in the middle, and its bowmen and crossbowmen on the two wings, beside the block, in one row
## each (the English longbowmen stood on the flanks of the men-at-arms). The shooters aim a flat line at the nearest enemy,
## and a soldier of their own army in front of them takes the shot (seen on the first run of the menus: the commanders were
## shot dead from behind, in the first second): with no soldier in front of them at the start, the line is clear whatever
## enemy is nearest. The shape (aspect of the block, gap, width of a wing) is `FormationData`, game/data/match/formation.tres.

## `Unit.unit_id` of a soldier is `army_id * UNIT_ID_STRIDE + index + 1`: no two soldiers share one.
const UNIT_ID_STRIDE: int = 1000


static func build(setup: MatchSetup, catalog: MatchCatalog) -> Array[PlannedSoldier]:
	var soldiers: Array[PlannedSoldier] = []
	var map := catalog.map(setup.map_id)
	if map == null:
		return soldiers
	var formation := catalog.formation if catalog.formation != null else FormationData.new()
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
		var roles := _roles_in_order(template, entry.size, formation)
		var places := _places(roles, map.spacing, formation)
		for k: int in roles.size():
			var role: ArmyRole = roles[k]
			var soldier := PlannedSoldier.new()
			soldier.army_id = entry.army_id
			soldier.index = k
			soldier.unit_id = entry.army_id * UNIT_ID_STRIDE + k + 1
			soldier.role = role
			soldier.is_commander = k == 0
			soldier.is_player = k == 0 and entry.is_human()
			soldier.player_id = entry.player_id if soldier.is_player else 0
			soldier.position = front + toward_army * places[k].y + across * places[k].x
			soldier.yaw = yaw
			soldier.ai_seed = setup.seed_for(entry.army_id, k)
			soldiers.append(soldier)
	return soldiers


## The roles of an army of `total`, the commander first, then by rank order.
static func _roles_in_order(template: ArmyTemplate, total: int, formation: FormationData) -> Array[ArmyRole]:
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
		var ka: int = formation.role_order.find(template.roles[a].weapon_slot)
		var kb: int = formation.role_order.find(template.roles[b].weapon_slot)
		return ka < kb or (ka == kb and a < b))
	for i: int in order:
		for n: int in counts[i]:
			result.append(template.roles[i])
	# A template with no other role fills the rest with its commander's kind (a lone soldier needs nothing).
	while result.size() < total:
		result.append(lead)
	return result


## Where each soldier stands in his army, as (lateral, depth) in metres from the middle of the front line: the block of the
## commander and the swordsmen in ranks, then the shooters alternately on the left and the right wing.
static func _places(roles: Array[ArmyRole], spacing: Vector2, formation: FormationData) -> Array[Vector2]:
	var places: Array[Vector2] = []
	places.resize(roles.size())
	var block: Array[int] = [0]
	var shooters: Array[int] = []
	for k: int in range(1, roles.size()):
		if roles[k].weapon_slot == Unit.WeaponSlot.SWORD:
			block.append(k)
		else:
			shooters.append(k)
	var columns := _columns(block.size(), formation.block_aspect)
	var slots := _slots(block.size(), formation.block_aspect)
	for i: int in block.size():
		places[block[i]] = Vector2((float(slots[i].x) - float(columns - 1) * 0.5) * spacing.x, float(slots[i].y) * spacing.y)
	var half_width := float(columns - 1) * 0.5 * spacing.x
	var per_side := ceili(float(shooters.size()) / 2.0)
	# One row a wing: nobody is in front of a shooter, whatever enemy he aims at. A wing wider than `wing_max_columns` gets a
	# second row shifted by `wing_row_stagger`.
	var wing_columns := clampi(per_side, 1, formation.wing_max_columns)
	for i: int in shooters.size():
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var index := i / 2
		var row := index / wing_columns
		var column := index % wing_columns
		var stagger := formation.wing_row_stagger * spacing.x if row % 2 == 1 else 0.0
		places[shooters[i]] = Vector2(side * (half_width + formation.wing_gap * spacing.x + float(column) * spacing.x + stagger), float(row) * spacing.y)
	return places


static func _columns(count: int, aspect: float) -> int:
	return maxi(1, ceili(sqrt(float(count) * aspect)))


## The places of a block of `count` soldiers as (column, rank), the front middle first, then outward and backward.
static func _slots(count: int, aspect: float) -> Array[Vector2i]:
	var columns := _columns(count, aspect)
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
