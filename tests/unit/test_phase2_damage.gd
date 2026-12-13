extends TestSuite
## Phase 2: damage model (pure function), combat data files and enum contracts.

const ARMOR_DIR := "res://game/data/combat/"
const EPS := 0.001

var rules: DamageRules
var shield: ShieldData
var sword: WeaponData
var mace: WeaponData
var spear: WeaponData
var mixed: WeaponData


func before_all() -> void:
	rules = load(ARMOR_DIR + "damage_rules.tres") as DamageRules
	shield = load(ARMOR_DIR + "round_shield.tres") as ShieldData
	sword = load(ARMOR_DIR + "arming_sword.tres") as WeaponData
	mace = WeaponData.new()
	mace.slash_damage = 0.0
	mace.blunt_damage = 36.0
	spear = WeaponData.new()
	spear.slash_damage = 0.0
	spear.pierce_damage = 24.0
	mixed = WeaponData.new()
	mixed.slash_damage = 20.0
	mixed.pierce_damage = 10.0


func _armor(armor_name: String) -> ArmorData:
	return load(ARMOR_DIR + armor_name + ".tres") as ArmorData


func _damage(weapon: WeaponData, armor: ArmorData, kind: int, combo: int, zone: int, blocked: bool = false) -> DamageResult:
	return DamageModel.compute(weapon, rules, armor, shield, kind, combo, zone, blocked)


func test_enum_values_match_the_data_scripts() -> bool:
	check_eq(WeaponData.KIND_HEAVY, int(Unit.AttackKind.HEAVY), "heavy kind value shared with Unit")
	check_eq(int(Unit.Zone.HEAD), 0, "zone 0 is head")
	check_eq(int(Unit.Zone.TORSO), 1, "zone 1 is torso")
	check_eq(int(Unit.Zone.ARMS), 2, "zone 2 is arms")
	check_eq(int(Unit.Zone.LEGS), 3, "zone 3 is legs")
	check_eq(int(Unit.DamageType.SLASH), 0, "type 0 is slash")
	check_eq(int(Unit.DamageType.BLUNT), 1, "type 1 is blunt")
	check_eq(int(Unit.DamageType.PIERCE), 2, "type 2 is pierce")
	return true


func test_zone_and_attack_multipliers_without_armor() -> bool:
	# [kind, combo, zone, expected]
	var cases: Array = [
		[Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO, 30.0],
		[Unit.AttackKind.LIGHT, 0, Unit.Zone.HEAD, 60.0],
		[Unit.AttackKind.LIGHT, 0, Unit.Zone.ARMS, 18.0],
		[Unit.AttackKind.LIGHT, 0, Unit.Zone.LEGS, 21.0],
		[Unit.AttackKind.LIGHT, 1, Unit.Zone.TORSO, 30.0],
		[Unit.AttackKind.LIGHT, 2, Unit.Zone.TORSO, 40.5],
		[Unit.AttackKind.LIGHT, 2, Unit.Zone.HEAD, 81.0],
		[Unit.AttackKind.HEAVY, 0, Unit.Zone.TORSO, 66.0],
		[Unit.AttackKind.HEAVY, 0, Unit.Zone.HEAD, 132.0],
		[Unit.AttackKind.HEAVY, 0, Unit.Zone.LEGS, 46.2],
	]
	for row: Array in cases:
		var result := _damage(sword, null, row[0], row[1], row[2])
		check(absf(result.damage - float(row[3])) < EPS, "sword kind %d combo %d zone %d = %s (got %s)" % [row[0], row[1], row[2], row[3], result.damage])
		check(not result.blocked, "unblocked case %s" % [row])
	return true


func test_armor_resistance_per_type_and_zone() -> bool:
	# [weapon, armor file, zone, expected] for a light first hit.
	var cases: Array = [
		[sword, "gambeson", Unit.Zone.TORSO, 30.0 * 0.88],
		[sword, "gambeson", Unit.Zone.HEAD, 60.0 * 0.90],
		[sword, "mail", Unit.Zone.TORSO, 30.0 * 0.45],
		[sword, "mail", Unit.Zone.LEGS, 21.0 * 0.65],
		[sword, "plate_full", Unit.Zone.TORSO, 30.0 * 0.15],
		[mace, "gambeson", Unit.Zone.TORSO, 36.0 * 0.65],
		[mace, "mail", Unit.Zone.TORSO, 36.0 * 0.85],
		[mace, "plate_full", Unit.Zone.HEAD, 72.0 * 0.35],
		[spear, "plate_partial", Unit.Zone.TORSO, 24.0 * 0.75],
		[spear, "mail", Unit.Zone.LEGS, 24.0 * 0.7 * 0.85],
		[spear, "gambeson", Unit.Zone.ARMS, 24.0 * 0.6 * 0.95],
		# Mixed weapon: each damage type meets its own resistance, then they add up.
		[mixed, "mail", Unit.Zone.TORSO, 20.0 * 0.45 + 10.0 * 0.70],
	]
	for row: Array in cases:
		var weapon: WeaponData = row[0]
		var result := _damage(weapon, _armor(row[1]), Unit.AttackKind.LIGHT, 0, row[2])
		check(absf(result.damage - float(row[3])) < EPS, "%s zone %d vs %s = %s (got %s)" % [weapon.display_name, row[2], row[1], row[3], result.damage])
	return true


func test_armor_matches_the_gdd_roles() -> bool:
	var mail := _armor("mail")
	var gambeson := _armor("gambeson")
	var partial := _armor("plate_partial")
	var full := _armor("plate_full")
	check(mail.resistance(Unit.DamageType.SLASH, Unit.Zone.TORSO) > mail.resistance(Unit.DamageType.BLUNT, Unit.Zone.TORSO), "mail is strong against slashing, weak against blunt")
	check(gambeson.resistance(Unit.DamageType.BLUNT, Unit.Zone.TORSO) > gambeson.resistance(Unit.DamageType.SLASH, Unit.Zone.TORSO), "gambeson is better against blunt")
	check(partial.resistance(Unit.DamageType.PIERCE, Unit.Zone.TORSO) < partial.resistance(Unit.DamageType.SLASH, Unit.Zone.TORSO), "partial plate is weak against piercing")
	check(full.speed_mult < partial.speed_mult and partial.speed_mult < mail.speed_mult and mail.speed_mult < 1.0, "heavier armor is slower")
	check(full.stamina_cost_mult > partial.stamina_cost_mult and partial.stamina_cost_mult > mail.stamina_cost_mult, "heavier armor costs more stamina")
	check_eq(gambeson.speed_mult, 1.0, "gambeson has no speed penalty")
	return true


func test_blocked_hits() -> bool:
	var light := _damage(sword, null, Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO, true)
	check(light.blocked, "shield blocks")
	check(absf(light.damage - 4.5) < EPS, "blocked light torso hit = 0.15 x 30 (got %s)" % light.damage)
	check(absf(light.block_stamina_cost - 14.0) < EPS, "block cost of a light hit = 14 (got %s)" % light.block_stamina_cost)
	var heavy := _damage(sword, null, Unit.AttackKind.HEAVY, 0, Unit.Zone.TORSO, true)
	check(absf(heavy.damage - 9.9) < EPS, "blocked heavy torso hit (got %s)" % heavy.damage)
	check(absf(heavy.block_stamina_cost - 14.0 * 2.2) < EPS, "a heavy hit costs 2.2x the stamina to block (got %s)" % heavy.block_stamina_cost)
	var finisher := _damage(sword, null, Unit.AttackKind.LIGHT, 2, Unit.Zone.TORSO, true)
	check(absf(finisher.block_stamina_cost - 14.0 * 1.35) < EPS, "the finisher costs 1.35x to block")
	var armored := _damage(sword, _armor("mail"), Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO, true)
	check(absf(armored.damage - 30.0 * 0.45 * 0.15) < EPS, "armor and shield stack (got %s)" % armored.damage)
	var no_shield := DamageModel.compute(sword, rules, null, null, Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO, true)
	check(not no_shield.blocked, "no shield, no block")
	check(absf(no_shield.damage - 30.0) < EPS, "no shield: full damage")
	return true


func test_edge_cases() -> bool:
	var silly_armor := ArmorData.new()
	silly_armor.resist_slash = PackedFloat32Array([1.0, 1.0, 1.0, 1.0])
	var capped := _damage(sword, silly_armor, Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO)
	check(absf(capped.damage - 30.0 * (1.0 - rules.max_resistance)) < EPS, "armor cannot absorb more than max_resistance (got %s)" % capped.damage)
	var nothing := WeaponData.new()
	nothing.slash_damage = 0.0
	check_eq(_damage(nothing, null, Unit.AttackKind.LIGHT, 0, Unit.Zone.HEAD).damage, 0.0, "a weapon without damage deals none")
	var out_of_range_zone := _damage(sword, null, Unit.AttackKind.LIGHT, 0, 17)
	check(absf(out_of_range_zone.damage - 30.0) < EPS, "unknown zone counts as 1x")
	check_eq(_damage(sword, null, Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO).damage_type, int(Unit.DamageType.SLASH), "dominant type of a sword is slash")
	check_eq(_damage(mace, null, Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO).damage_type, int(Unit.DamageType.BLUNT), "dominant type of a mace is blunt")
	check_eq(_damage(spear, null, Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO).damage_type, int(Unit.DamageType.PIERCE), "dominant type of a spear is pierce")
	# Same inputs, same output (pure function).
	var first := _damage(sword, _armor("mail"), Unit.AttackKind.HEAVY, 0, Unit.Zone.HEAD, true)
	var second := _damage(sword, _armor("mail"), Unit.AttackKind.HEAVY, 0, Unit.Zone.HEAD, true)
	check_eq(first.damage, second.damage, "compute() is deterministic")
	return true


func test_combat_data_files_are_sane() -> bool:
	check(rules != null and shield != null and sword != null, "combat resources load")
	check_eq(sword.combo_count(), 3, "the sword has a 3-hit chain")
	check_eq(sword.light_active_ticks.size(), 3, "active ticks per combo")
	check_eq(sword.light_recovery_ticks.size(), 3, "recovery ticks per combo")
	check_eq(sword.light_stamina_cost.size(), 3, "stamina cost per combo")
	check_eq(sword.light_damage_mult.size(), 3, "damage multiplier per combo")
	check(sword.heavy_hold_threshold_ticks >= sword.light_windup_ticks[0], "heavy threshold is not shorter than the light windup")
	check(sword.heavy_damage_mult > sword.light_damage_mult[2], "heavy hits harder than the finisher")
	check(sword.light_recovery_ticks[2] > sword.light_recovery_ticks[0], "the finisher recovers more slowly")
	check_eq(rules.zone_multipliers.size(), 4, "four zone multipliers")
	check(rules.zone_multiplier(Unit.Zone.HEAD) > rules.zone_multiplier(Unit.Zone.TORSO), "head hits harder than torso")
	check(rules.zone_multiplier(Unit.Zone.ARMS) < rules.zone_multiplier(Unit.Zone.TORSO), "arms hurt less than torso")
	for armor_file: String in ["gambeson", "mail", "plate_partial", "plate_full"]:
		var armor := _armor(armor_file)
		check(armor != null, "%s loads" % armor_file)
		check_eq(armor.resist_slash.size(), 4, "%s slash has 4 zones" % armor_file)
		check_eq(armor.resist_blunt.size(), 4, "%s blunt has 4 zones" % armor_file)
		check_eq(armor.resist_pierce.size(), 4, "%s pierce has 4 zones" % armor_file)
	var stats := load("res://game/data/units/infantry_stats.tres") as UnitStats
	check(stats != null, "infantry stats load")
	check(stats.walk_speed < stats.run_speed and stats.run_speed < stats.sprint_speed, "walk < run < sprint")
	check(stats.crouch_height < stats.stand_height, "crouching shrinks the capsule")
	return true


func test_command_sanitize() -> bool:
	var cmd := UnitCommand.new()
	cmd.move = Vector2(3.0, 4.0)
	cmd.look_pitch = 9.0
	cmd.look_yaw = NAN
	cmd.sanitize()
	check(absf(cmd.move.length() - 1.0) < EPS, "move clamped to unit length")
	check(absf(cmd.look_pitch - PI * 0.5) < EPS, "pitch clamped")
	check_eq(cmd.look_yaw, 0.0, "NaN yaw replaced")
	var copy := cmd.duplicate_command()
	check_eq(copy.to_array(), cmd.to_array(), "duplicate_command copies every field")
	return true
