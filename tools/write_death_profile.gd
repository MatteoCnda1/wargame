## Writes game/data/visual/death_profile.tres: the death variants and the table of rules that picks
## one from the fatal blow (docs/TECH.md §5.2). The numbers live in the .tres; this script only exists
## so that the table can be regenerated and read in one place. Usage:
##   godot --headless --path . --script res://tools/write_death_profile.gd
extends SceneTree

const PATH := "res://game/data/visual/death_profile.tres"
# Unit.Zone
const HEAD := 0
const LEGS := 3

# [id, label, clip, ragdoll_at, push_scale, impact_share, inherit_share]
const VARIANTS: Array = [
	[&"collapse", "Collapse (no blow)", &"death_collapse", 0.30, 0.6, 0.3, 1.0],
	[&"from_front", "Blow from the front", &"death_front", 0.40, 1.0, 0.5, 1.0],
	[&"from_back", "Blow from the back", &"death_back", 0.35, 1.0, 0.5, 1.0],
	[&"from_left", "Blow from the left", &"death_from_left", 0.40, 1.0, 0.5, 1.0],
	[&"from_right", "Blow from the right", &"death_from_right", 0.40, 1.0, 0.5, 1.0],
	[&"heavy_front", "Heavy blow, front", &"death_heavy_front", 0.55, 1.5, 0.6, 1.0],
	[&"heavy_back", "Heavy blow, back", &"death_heavy_back", 0.55, 1.5, 0.6, 1.0],
	[&"heavy_left", "Heavy blow, left", &"death_from_left", 0.25, 1.6, 0.6, 1.0],
	[&"heavy_right", "Heavy blow, right", &"death_from_right", 0.25, 1.6, 0.6, 1.0],
	[&"head_left", "Head blow, from the left", &"death_head", 0.20, 0.8, 0.4, 1.0],
	[&"head_right", "Head blow, from the right", &"death_head_m", 0.20, 0.8, 0.4, 1.0],
	[&"legs_left", "Legs blow, from the left", &"death_legs", 0.40, 2.2, 0.5, 1.0],
	[&"legs_right", "Legs blow, from the right", &"death_legs_m", 0.40, 2.2, 0.5, 1.0],
	[&"run_left", "Running (clip A)", &"death_run", 0.55, 1.0, 0.4, 1.0],
	[&"run_right", "Running (clip B, mirrored)", &"death_run_m", 0.55, 1.0, 0.4, 1.0],
]

# [zone, sector, blow, heavy, moving, [ids]] - the first rule that holds wins.
# Sector: 0 any, 1 front, 2 back, 3 left, 4 right. Condition: 0 any, 1 yes, 2 no.
const RULES: Array = [
	[-1, 0, 2, 0, 0, [&"collapse"]],
	[LEGS, 3, 0, 0, 0, [&"legs_left"]],
	[LEGS, 4, 0, 0, 0, [&"legs_right"]],
	[LEGS, 0, 0, 0, 0, [&"legs_left", &"legs_right"]],
	[HEAD, 3, 0, 0, 0, [&"head_left"]],
	[HEAD, 4, 0, 0, 0, [&"head_right"]],
	[HEAD, 0, 0, 0, 0, [&"head_left", &"head_right"]],
	[-1, 0, 0, 0, 1, [&"run_left", &"run_right"]],
	[-1, 1, 0, 1, 0, [&"heavy_front"]],
	[-1, 2, 0, 1, 0, [&"heavy_back"]],
	[-1, 3, 0, 1, 0, [&"heavy_left"]],
	[-1, 4, 0, 1, 0, [&"heavy_right"]],
	[-1, 1, 0, 0, 0, [&"from_front"]],
	[-1, 2, 0, 0, 0, [&"from_back"]],
	[-1, 3, 0, 0, 0, [&"from_left"]],
	[-1, 4, 0, 0, 0, [&"from_right"]],
	[-1, 0, 0, 0, 0, [&"collapse"]],
]


func _init() -> void:
	var profile := DeathProfile.new()
	for row: Array in VARIANTS:
		var v := DeathVariant.new()
		v.id = row[0]
		v.label = row[1]
		v.clip = row[2]
		v.ragdoll_at = row[3]
		v.push_scale = row[4]
		v.impact_share = row[5]
		v.inherit_share = row[6]
		profile.variants.append(v)
	for row: Array in RULES:
		var r := DeathRule.new()
		r.zone = row[0]
		r.sector = row[1]
		r.blow = row[2]
		r.heavy = row[3]
		r.moving = row[4]
		var ids: Array[StringName] = []
		for id: StringName in row[5]:
			ids.append(id)
		r.variants = ids
		profile.rules.append(r)
	var err: Error = ResourceSaver.save(profile, PATH)
	print("death profile written: ", error_string(err), " (", profile.variants.size(), " variants, ", profile.rules.size(), " rules)")
	quit(0 if err == OK else 1)
