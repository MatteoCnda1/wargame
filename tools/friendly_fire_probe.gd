extends SceneTree
## Counts the friendly hits of a battle played by the AI alone (the default battle, on the flat map): by shooters, by
## swordsmen, and how many deaths are due to an ally. The numbers of the review of 17/12 (TECH 5.13, "Reste à faire")
## come from it.
##   godot --headless --audio-driver Dummy --path . --script res://tools/friendly_fire_probe.gd -- [size=25] [ticks=1200] [seed=4242]
## Prints one line starting with FRIENDLY.

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var size: int = int(args[0]) if args.size() > 0 else 25
	var ticks: int = int(args[1]) if args.size() > 1 else 1200
	var rng_seed: int = int(args[2]) if args.size() > 2 else 4242
	var flow := GameFlow.new()
	flow.real_exit = false
	flow.loading_min_override = 0.0
	root.add_child(flow)
	await process_frame
	var battle := MatchCatalog.current().default_setup(&"battle", rng_seed)
	battle.map_id = &"training_ground"
	battle.local_player_id = 0
	for entry: ArmySetup in battle.armies:
		entry.player_id = 0
		entry.size = size
	flow.execute(MatchCommand.start(1, battle))
	while flow.state != GameFlow.State.PLAYING:
		await process_frame
	var rules := flow.session.rules
	var counts: Dictionary = {"shot": 0, "sword": 0, "first_shot": -1, "first_sword": -1}
	for unit: Unit in flow.session.soldiers:
		unit.hit_received.connect(func(info: HitInfo) -> void:
			if not info.friendly or info.attacker == null:
				return
			var key := "sword" if info.attacker.equipment.slot == Unit.WeaponSlot.SWORD else "shot"
			counts[key] = int(counts[key]) + 1
			if int(counts["first_" + key]) < 0:
				counts["first_" + key] = rules.elapsed_ticks)
	while rules.elapsed_ticks < ticks and not rules.ended:
		await physics_frame
	var friendly_deaths: int = 0
	var deaths: int = 0
	for army_id: int in rules._deaths:
		deaths += int(rules._deaths[army_id])
		friendly_deaths += int(rules._friendly_kills.get(army_id, 0))
	print("FRIENDLY size=%d ticks=%d: friendly hits by shooters=%d (first tick %d), by swordsmen=%d (first tick %d); deaths=%d of which by an ally=%d" % [
		size, rules.elapsed_ticks, counts.shot, counts.first_shot, counts.sword, counts.first_sword, deaths, friendly_deaths])
	flow.execute(MatchCommand.abandon(1))
	await process_frame
	root.remove_child(flow)
	flow.free()
	quit(0)
