extends TestSuite
## The match settings and the data behind the menus (docs/TECH.md 5.12): the catalog is consistent, a setup survives a round
## trip through a dictionary, a bad one is refused with a reason, the seed is mixed the same way every time, and the placement
## of the armies is a pure function of the setup.


func _catalog() -> MatchCatalog:
	return MatchCatalog.current()


func test_catalog_is_consistent() -> bool:
	var catalog := _catalog()
	check(catalog != null, "the catalog loads")
	check(not catalog.modes.is_empty() and not catalog.maps.is_empty() and not catalog.army_templates.is_empty(), "it lists modes, maps and armies")
	var seen: Dictionary = {}
	for mode: ModeData in catalog.modes:
		check(not seen.has(mode.id), "mode id '%s' is unique" % mode.id)
		seen[mode.id] = true
		check(not mode.display_name.is_empty(), "mode '%s' has a name" % mode.id)
		if not mode.available:
			check(not mode.coming_soon.is_empty(), "unavailable mode '%s' says what it waits for" % mode.id)
			continue
		check(mode.army_sizes.has(mode.default_army_size), "mode '%s': the default size is offered" % mode.id)
		check(mode.durations_seconds.has(mode.default_duration_seconds), "mode '%s': the default duration is offered" % mode.id)
		check(not mode.player_template_ids.is_empty() and not mode.enemy_template_ids.is_empty(), "mode '%s' offers armies" % mode.id)
		for template_id: StringName in mode.player_template_ids + mode.enemy_template_ids:
			check(catalog.army_template(template_id) != null, "mode '%s': template '%s' exists" % [mode.id, template_id])
		check(not catalog.maps_for(mode).is_empty(), "mode '%s' has a map" % mode.id)
		for map: MapData in catalog.maps_for(mode):
			check(map.available == false or ResourceLoader.exists(map.scene_path), "map '%s' has its scene" % map.id)
	seen.clear()
	for map: MapData in catalog.maps:
		check(not seen.has(map.id), "map id '%s' is unique" % map.id)
		seen[map.id] = true
	for template: ArmyTemplate in catalog.army_templates:
		check(template.commander_role() != null, "template '%s' has a commander" % template.id)
		if template.roles.is_empty():
			continue # a one-soldier army (the duel's): the commander only
		for total: int in [1, 2, 6, 25, 75]:
			var counts := template.role_counts(total)
			var sum: int = 0
			for count: int in counts:
				sum += count
			check_eq(sum, total - 1, "template '%s': %d soldiers are a commander and %d others" % [template.id, total, total - 1])
	for difficulty: DifficultyData in catalog.difficulties:
		check(not difficulty.display_name.is_empty(), "difficulty '%s' has a name" % difficulty.id)
	check(not catalog.tips.is_empty(), "there are loading tips")
	check(catalog.difficulty(catalog.default_difficulty_id) != null, "the default difficulty exists")
	return true


func test_default_setups_are_valid_and_round_trip() -> bool:
	var catalog := _catalog()
	for mode: ModeData in catalog.modes:
		if not mode.available:
			continue
		var setup := catalog.default_setup(mode.id, 123)
		check_eq(setup.validate(catalog).size(), 0, "the default setup of '%s' can be launched" % mode.id)
		var back := MatchSetup.from_dict(setup.to_dict())
		check_eq(back.to_dict(), setup.to_dict(), "'%s': a setup survives a trip through a dictionary" % mode.id)
		check_eq(setup.copy().to_dict(), setup.to_dict(), "'%s': a copy is the same setup" % mode.id)
		check(setup.local_army() != null and setup.local_army().is_human(), "'%s': the local player has an army" % mode.id)
		check_eq(setup.rng_seed, 123, "'%s': the seed is the one asked for" % mode.id)
	return true


func test_a_bad_setup_says_why() -> bool:
	var catalog := _catalog()
	var good := catalog.default_setup(&"battle", 5)
	var tests := {
		"unknown mode": func(s: MatchSetup) -> void: s.mode_id = &"nope",
		"unavailable mode": func(s: MatchSetup) -> void: s.mode_id = &"siege",
		"unavailable map": func(s: MatchSetup) -> void: s.map_id = &"generated",
		"unknown map": func(s: MatchSetup) -> void: s.map_id = &"nope",
		"unknown difficulty": func(s: MatchSetup) -> void: s.difficulty_id = &"nope",
		"seed too big": func(s: MatchSetup) -> void: s.rng_seed = MatchSetup.MAX_SEED + 1,
		"negative seed": func(s: MatchSetup) -> void: s.rng_seed = -1,
		"no army": func(s: MatchSetup) -> void: s.armies.clear(),
		"too many armies": func(s: MatchSetup) -> void: s.armies.append(ArmySetup.make(7, 0, &"balanced", 6)),
		"army twice": func(s: MatchSetup) -> void: s.armies[1].army_id = s.armies[0].army_id,
		"unknown template": func(s: MatchSetup) -> void: s.armies[0].template_id = &"nope",
		"empty army": func(s: MatchSetup) -> void: s.armies[0].size = 0,
		"army too large": func(s: MatchSetup) -> void: s.armies[0].size = 100000,
		"negative duration": func(s: MatchSetup) -> void: s.duration_seconds = -1,
		"unknown end rule": func(s: MatchSetup) -> void: s.end_rule = &"nope",
		"end rule not made yet": func(s: MatchSetup) -> void: s.end_rule = &"charge_exhaustion",
		"end rule the mode does not offer": func(s: MatchSetup) -> void: s.mode_id = &"training_duel",
	}
	check_eq(good.validate(catalog).size(), 0, "the reference setup is valid")
	for label: String in tests:
		var broken := good.copy()
		(tests[label] as Callable).call(broken)
		check(broken.validate(catalog).size() > 0, "%s is refused" % label)
	return true


func test_the_end_rule_of_the_time_is_a_choice_of_the_setup() -> bool:
	var catalog := _catalog()
	var battle := catalog.default_setup(&"battle", 3)
	check_eq(battle.end_rule, &"survivors", "the default rule is the survivors")
	var offered: Array[StringName] = catalog.mode(&"battle").end_rule_ids
	check(offered.has(&"survivors") and offered.has(&"charge_exhaustion"), "the battle lists both rules")
	check(catalog.end_rule(&"survivors").available, "the survivors rule exists")
	var coming := catalog.end_rule(&"charge_exhaustion")
	check(not coming.available and not coming.coming_soon.is_empty(), "the charge and exhaustion rule is announced, with what it waits for")
	check_eq(MatchSetup.from_dict(battle.to_dict()).end_rule, &"survivors", "the rule survives a dictionary")
	var old_format := battle.to_dict()
	old_format.erase("end_rule")
	check_eq(MatchSetup.from_dict(old_format).end_rule, &"survivors", "a setup saved before the choice reads as the survivors")
	check_eq(MatchSetup.from_dict(old_format).validate(catalog).size(), 0, "and is valid")
	return true


func test_seeds_are_mixed_the_same_way_and_differ() -> bool:
	var setup := _catalog().default_setup(&"battle", 777)
	var again := setup.copy()
	var seen: Dictionary = {}
	for army_id: int in [0, 1, 2]:
		for index: int in 40:
			var value := setup.seed_for(army_id, index)
			check_eq(value, again.seed_for(army_id, index), "seed_for is a function of the setup")
			check(value >= 0, "a seed is not negative")
			seen[value] = true
	check(seen.size() > 110, "the seeds of 120 soldiers are (nearly all) different: %d" % seen.size())
	again.rng_seed = 778
	check(again.seed_for(1, 3) != setup.seed_for(1, 3), "another match seed gives other soldier seeds")
	check(setup.seed_for(1, 3, 1) != setup.seed_for(1, 3, 0), "the salt separates uses of the same soldier's seed")
	return true


func test_the_plan_is_pure_and_places_everyone() -> bool:
	var catalog := _catalog()
	for map_id: StringName in [&"battle_01", &"training_ground"]:
		var setup := catalog.default_setup(&"battle", 31)
		setup.map_id = map_id
		var first := MatchPlan.build(setup, catalog)
		var second := MatchPlan.build(setup.copy(), catalog)
		check_eq(first.size(), setup.total_soldiers(), "%s: everybody is placed" % map_id)
		check_eq(first.size(), second.size(), "%s: same count twice" % map_id)
		var ids: Dictionary = {}
		var humans: int = 0
		var commanders: Dictionary = {}
		var same: bool = true
		for i: int in first.size():
			var soldier := first[i]
			ids[soldier.unit_id] = true
			if soldier.is_player:
				humans += 1
			if soldier.is_commander:
				commanders[soldier.army_id] = true
			if soldier.to_array() != second[i].to_array():
				same = false
		check(same, "%s: the same setup places the same soldiers" % map_id)
		check_eq(ids.size(), first.size(), "%s: unit ids are unique" % map_id)
		check_eq(humans, 1, "%s: exactly one player's soldier" % map_id)
		check_eq(commanders.size(), setup.armies.size(), "%s: one commander per army" % map_id)
		# Armies face each other: the two commanders are about `start_distance` apart, and nobody overlaps.
		var map := catalog.map(map_id)
		var positions: Array[Vector2] = []
		for soldier: PlannedSoldier in first:
			positions.append(soldier.position)
		var min_gap: float = INF
		for i: int in positions.size():
			for j: int in range(i + 1, positions.size()):
				min_gap = minf(min_gap, positions[i].distance_to(positions[j]))
		check(min_gap >= minf(map.spacing.x, map.spacing.y) * 0.9, "%s: soldiers do not overlap (gap %.2f m)" % [map_id, min_gap])
	var other := catalog.default_setup(&"battle", 31)
	other.rng_seed = 32
	var a := MatchPlan.build(catalog.default_setup(&"battle", 31), catalog)
	var b := MatchPlan.build(other, catalog)
	check_eq(a[0].position, b[0].position, "the seed does not move the soldiers")
	check(a[0].ai_seed != b[0].ai_seed, "but it changes their AI seeds")
	return true


func test_command_carries_the_setup() -> bool:
	var setup := _catalog().default_setup(&"training_duel", 9)
	var command := MatchCommand.start(1, setup)
	var back := MatchCommand.from_dict(command.to_dict())
	check_eq(back.kind, MatchCommand.Kind.START, "kind survives")
	check_eq(back.player_id, 1, "the player who gave it survives")
	check_eq(back.setup.to_dict(), setup.to_dict(), "and the setup, seed included")
	check_eq(back.new_seed, -1, "a command with no new seed keeps -1")
	var again := MatchCommand.from_dict(MatchCommand.restart(2, 31415).to_dict())
	check(again.kind == MatchCommand.Kind.RESTART and again.player_id == 2 and again.new_seed == 31415, "a rematch carries the seed it was drawn with")
	check_eq(MatchCommand.from_dict({"kind": int(MatchCommand.Kind.RESTART), "player_id": 1}).new_seed, -1, "a command without the field reads as 'keep the seed'")
	return true


## A shooter aims a flat line at the nearest enemy: at the start, no soldier of his army may stand on that line (nearer than
## the enemy), whatever armies face each other, whatever their sizes (the review of 17/12 found friends in 33 such cases
## with a second row on the wings).
func test_nobody_stands_in_a_shooters_line_of_fire() -> bool:
	var catalog := _catalog()
	var templates: Array[StringName] = [&"balanced", &"archers", &"heavy"]
	var checked: int = 0
	for left: StringName in templates:
		for right: StringName in templates:
			for size: int in [6, 25, 50, 75]:
				var setup := catalog.default_setup(&"battle", 5)
				setup.armies[0].template_id = left
				setup.armies[1].template_id = right
				setup.armies[0].size = size
				setup.armies[1].size = size if size != 50 else 75
				var plan := MatchPlan.build(setup, catalog)
				var blocked: int = 0
				for shooter: PlannedSoldier in plan:
					if shooter.role.weapon_slot == Unit.WeaponSlot.SWORD:
						continue
					var target: PlannedSoldier = null
					for other: PlannedSoldier in plan:
						if other.army_id != shooter.army_id and (target == null or other.position.distance_squared_to(shooter.position) < target.position.distance_squared_to(shooter.position)):
							target = other
					var line := target.position - shooter.position
					var length := line.length()
					var forward := line / length
					checked += 1
					for friend: PlannedSoldier in plan:
						if friend == shooter or friend.army_id != shooter.army_id:
							continue
						var offset := friend.position - shooter.position
						var ahead := offset.dot(forward)
						if ahead > 0.0 and ahead < length and absf(offset.cross(forward)) < 0.8:
							blocked += 1
				check_eq(blocked, 0, "%s against %s, %d: no friend on a shooter's line of fire" % [left, right, size])
	check(checked > 500, "many lines of fire were looked at (%d)" % checked)
	return true


func test_the_formation_is_data() -> bool:
	var catalog := _catalog()
	check(catalog.formation != null, "the catalog has a formation (game/data/match/formation.tres)")
	var setup := catalog.default_setup(&"battle", 5)
	var plan := MatchPlan.build(setup, catalog)
	var narrow := catalog.formation.duplicate() as FormationData
	narrow.wing_gap = 6.0
	var saved := catalog.formation
	catalog.formation = narrow
	var wider := MatchPlan.build(setup, catalog)
	catalog.formation = saved
	var moved: bool = false
	for i: int in plan.size():
		if plan[i].position != wider[i].position:
			moved = true
	check(moved, "changing the formation's data moves the soldiers")
	return true


## A confirms and B goes back, for every gamepad: the project file lists them (tools/write_input_map.gd), they are not a binding
## made at run time.
func test_menu_actions_are_in_the_project_file() -> bool:
	for entry: Array in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var saved: Dictionary = ProjectSettings.get_setting("input/" + String(entry[0]), {}) as Dictionary
		var found: bool = false
		for event: InputEvent in saved.get("events", []):
			var pad := event as InputEventJoypadButton
			if pad != null and pad.button_index == entry[1]:
				found = true
				check_eq(pad.device, -1, "%s: the button answers on every gamepad" % entry[0])
		check(found, "%s has its gamepad button in project.godot" % entry[0])
	return true


func test_an_army_is_described_with_plurals() -> bool:
	var balanced := _catalog().army_template(&"balanced")
	check_eq(balanced.describe(25), "1 capitaine, 15 épéistes, 6 archers, 3 arbalétriers", "several soldiers of a kind take an s")
	check_eq(balanced.describe(6), "1 capitaine, 3 épéistes, 1 archer, 1 arbalétrier", "one does not")
	return true
