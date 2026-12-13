## Writes game/data/visual/hit_reaction_profile.tres: the reactions to a blow that does not kill and the
## table of rules that picks one from the facts of the blow (docs/TECH.md §5.3). The numbers live in the
## .tres; this script only exists so that the table can be regenerated and read in one place. Usage:
##   godot --headless --path . --script res://tools/write_hit_reaction_profile.gd
extends SceneTree

const PATH := "res://game/data/visual/hit_reaction_profile.tres"
# Unit.Zone
const HEAD := 0
const LEGS := 3
# HitReactionRule.Role
const STRUCK := 1
const PARRIED_BY_ME := 2
const MY_BLADE_PARRIED := 3
const MY_BLADE_LANDED := 4
const CLASH := 5
# HitReactionRule.Sector
const ANY := 0
const FRONT := 1
const BACK := 2
const LEFT := 3
const RIGHT := 4
# HitReactionRule.Condition
const MAYBE := 0
const YES := 1
const NO := 2

# [id, label, clip, lean, twist, head, arm, rise, hold, settle, shake, blade_stop, blade_rebound, rebound_s]
const REACTIONS: Array = [
	[&"front_light", "Struck in front, light", &"HitFront", 16.0, 0.0, 14.0, 0.0, 0.06, 0.08, 0.4, 0.22, 0.0, 0.0, 0.12],
	[&"front_heavy", "Struck in front, heavy", &"HitFront", 28.0, 0.0, 24.0, 0.0, 0.07, 0.16, 0.61, 0.5, 0.0, 0.0, 0.12],
	[&"back_light", "Struck in the back, light", &"HitBack", 16.0, 0.0, 13.0, 0.0, 0.06, 0.08, 0.4, 0.2, 0.0, 0.0, 0.12],
	[&"back_heavy", "Struck in the back, heavy", &"HitBack", 28.0, 0.0, 24.0, 0.0, 0.07, 0.16, 0.61, 0.45, 0.0, 0.0, 0.12],
	[&"left_light", "Struck on the left, light", &"HitLeft", 14.0, 20.0, 14.0, 0.0, 0.06, 0.08, 0.4, 0.2, 0.0, 0.0, 0.12],
	[&"left_heavy", "Struck on the left, heavy", &"HitLeft", 24.0, 28.0, 24.0, 0.0, 0.07, 0.16, 0.61, 0.45, 0.0, 0.0, 0.12],
	[&"right_light", "Struck on the right, light", &"HitRight", 14.0, 20.0, 14.0, 0.0, 0.06, 0.08, 0.4, 0.2, 0.0, 0.0, 0.12],
	[&"right_heavy", "Struck on the right, heavy", &"HitRight", 24.0, 28.0, 24.0, 0.0, 0.07, 0.16, 0.61, 0.45, 0.0, 0.0, 0.12],
	[&"head_left", "Struck on the head (head snaps left)", &"HitLeft", 12.0, 14.0, 34.0, 0.0, 0.05, 0.1, 0.5, 0.35, 0.0, 0.0, 0.12],
	[&"head_right", "Struck on the head (head snaps right)", &"HitRight", 12.0, 14.0, 34.0, 0.0, 0.05, 0.1, 0.5, 0.35, 0.0, 0.0, 0.12],
	[&"head_heavy", "Struck on the head, heavy", &"HitFront", 22.0, 18.0, 44.0, 0.0, 0.06, 0.16, 0.68, 0.65, 0.0, 0.0, 0.12],
	[&"legs", "Struck on the legs", &"HitFront", 18.0, 0.0, 6.0, 0.0, 0.07, 0.12, 0.54, 0.2, 0.0, 0.0, 0.12],
	[&"parry_light", "Parried, light blow", &"", 7.0, 0.0, 5.0, 22.0, 0.05, 0.04, 0.36, 0.1, 0.0, 0.0, 0.12],
	[&"parry_heavy", "Parried, heavy blow", &"", 16.0, 0.0, 10.0, 45.0, 0.06, 0.12, 0.54, 0.4, 0.0, 0.0, 0.12],
	[&"blade_parried_light", "Own blade parried, light", &"", 5.0, 0.0, 4.0, 0.0, 0.05, 0.04, 0.32, 0.0, 0.07, 0.18, 0.15],
	[&"blade_parried_heavy", "Own blade parried, heavy", &"", 10.0, 0.0, 8.0, 0.0, 0.06, 0.1, 0.5, 0.0, 0.1, 0.32, 0.2],
	[&"blade_landed", "Own blade lands", &"", 0.0, 0.0, 0.0, 0.0, 0.04, 0.04, 0.22, 0.0, 0.08, 0.1, 0.12],
	[&"clash", "Shield clash", &"", 9.0, 0.0, 5.0, 28.0, 0.05, 0.06, 0.4, 0.28, 0.0, 0.0, 0.12],
]

# [role, zone, sector, heavy, [ids]] - the first rule that holds wins.
const RULES: Array = [
	[CLASH, -1, ANY, MAYBE, [&"clash"]],
	[MY_BLADE_PARRIED, -1, ANY, YES, [&"blade_parried_heavy"]],
	[MY_BLADE_PARRIED, -1, ANY, NO, [&"blade_parried_light"]],
	[MY_BLADE_LANDED, -1, ANY, MAYBE, [&"blade_landed"]],
	[PARRIED_BY_ME, -1, ANY, YES, [&"parry_heavy"]],
	[PARRIED_BY_ME, -1, ANY, NO, [&"parry_light"]],
	[STRUCK, HEAD, LEFT, MAYBE, [&"head_left"]],
	[STRUCK, HEAD, RIGHT, MAYBE, [&"head_right"]],
	[STRUCK, HEAD, ANY, YES, [&"head_heavy"]],
	[STRUCK, HEAD, ANY, NO, [&"head_left", &"head_right"]],
	[STRUCK, LEGS, ANY, MAYBE, [&"legs"]],
	[STRUCK, -1, FRONT, YES, [&"front_heavy"]],
	[STRUCK, -1, FRONT, NO, [&"front_light"]],
	[STRUCK, -1, BACK, YES, [&"back_heavy"]],
	[STRUCK, -1, BACK, NO, [&"back_light"]],
	[STRUCK, -1, LEFT, YES, [&"left_heavy"]],
	[STRUCK, -1, LEFT, NO, [&"left_light"]],
	[STRUCK, -1, RIGHT, YES, [&"right_heavy"]],
	[STRUCK, -1, RIGHT, NO, [&"right_light"]],
]


func _init() -> void:
	var profile := HitReactionProfile.new()
	for row: Array in REACTIONS:
		var r := HitReaction.new()
		r.id = row[0]
		r.label = row[1]
		r.clip_state = row[2]
		r.lean_degrees = row[3]
		r.twist_degrees = row[4]
		r.head_degrees = row[5]
		r.arm_degrees = row[6]
		r.rise_seconds = row[7]
		r.hold_seconds = row[8]
		r.settle_seconds = row[9]
		r.camera_shake = row[10]
		r.blade_stop_seconds = row[11]
		r.blade_rebound = row[12]
		r.rebound_seconds = row[13]
		profile.reactions.append(r)
	for row: Array in RULES:
		var rule := HitReactionRule.new()
		rule.role = row[0]
		rule.zone = row[1]
		rule.sector = row[2]
		rule.heavy = row[3]
		var ids: Array[StringName] = []
		for id: StringName in row[4]:
			ids.append(id)
		rule.reactions = ids
		profile.rules.append(rule)
	var err: Error = ResourceSaver.save(profile, PATH)
	print("hit reaction profile written: ", error_string(err), " (", profile.reactions.size(), " reactions, ", profile.rules.size(), " rules)")
	quit(0 if err == OK else 1)
