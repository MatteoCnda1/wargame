extends TestSuite
## The flow of the game without a window (docs/TECH.md 5.12): title, mode, settings, loading, a small match on the flat map,
## the pause menu, the forced end, the end screen, the rematch and the way back to the menu, all driven with the events of a
## gamepad. Also the mouse (free in the menus, captured while a soldier is played), what a command may start, and that a match
## leaves nothing behind.

var _settings: MenuSettings
var _saved_end_delay: float = 0.0
var _saved_takeover: float = 0.0
var _saved_deaf: float = 0.0
var _flow: GameFlow
var _driver: MenuDriver


func before_all() -> void:
	_settings = MenuSettings.current()
	_saved_end_delay = _settings.end_delay_seconds
	_saved_takeover = _settings.takeover_delay_seconds
	_saved_deaf = _settings.end_input_delay_seconds
	_settings.end_input_delay_seconds = 0.0
	_settings.end_delay_seconds = 0.1
	_settings.takeover_delay_seconds = 0.2


func after_all() -> void:
	_settings.end_delay_seconds = _saved_end_delay
	_settings.takeover_delay_seconds = _saved_takeover
	_settings.end_input_delay_seconds = _saved_deaf
	await _free_flow()


func _new_flow() -> void:
	await _free_flow()
	_flow = GameFlow.new()
	_flow.real_exit = false
	_flow.loading_min_override = 0.0
	tree.root.add_child(_flow)
	_driver = MenuDriver.new(tree.root, tree)
	await tree.process_frame


func _free_flow() -> void:
	if _flow != null and is_instance_valid(_flow):
		tree.paused = false
		tree.root.remove_child(_flow)
		_flow.free()
		await tree.process_frame
	_flow = null


func _small_setup(mode_id: StringName = &"battle", soldiers: int = 3) -> MatchSetup:
	var catalog := MatchCatalog.current()
	var setup := catalog.default_setup(mode_id, 4242)
	setup.map_id = &"training_ground"
	for entry: ArmySetup in setup.armies:
		entry.size = soldiers
	return setup


func _wait_state(state: GameFlow.State, seconds: float = 30.0) -> bool:
	return await wait_until(func() -> bool: return _flow.state == state, seconds)


func test_title_screen_has_focus_and_a_free_mouse() -> bool:
	await _new_flow()
	check_eq(_flow.state, GameFlow.State.TITLE, "the game starts on the title screen")
	check(_driver.focus_owner() == _flow.title_screen.play_button, "the first button has the focus")
	check_eq(GameMouse.requested, Input.MOUSE_MODE_VISIBLE, "the mouse is free in the menus")
	check(tree.root.content_scale_mode == Window.CONTENT_SCALE_MODE_CANVAS_ITEMS, "the interface scaling is applied to the window")
	check(_flow.title_screen.options_button.theme_type_variation == GameTheme.UNAVAILABLE_BUTTON, "options are shown greyed (phase 9)")
	return true


func test_gamepad_walks_title_modes_and_back() -> bool:
	await _new_flow()
	await _driver.pad(MenuDriver.JOY_A)
	check_eq(_flow.state, GameFlow.State.MODE, "A on Jouer opens the modes")
	var buttons: Dictionary = _flow.mode_screen.buttons
	check(_driver.focus_owner() == buttons[&"battle"], "the first mode has the focus")
	check(await _driver.walk_to(buttons[&"siege"] as Control, MenuDriver.JOY_DOWN), "the focus reaches the last mode, greyed or not")
	var siege := buttons[&"siege"] as Button
	check(siege.theme_type_variation == GameTheme.UNAVAILABLE_BUTTON, "an unavailable mode is greyed")
	check(siege.text.to_lower().contains("à venir"), "and says so (in capitals, like every button)")
	await _driver.pad(MenuDriver.JOY_A)
	check_eq(_flow.state, GameFlow.State.MODE, "A on a mode that is not made does not leave the screen")
	await _driver.pad(MenuDriver.JOY_B)
	check_eq(_flow.state, GameFlow.State.TITLE, "B goes back to the title")
	await _driver.pad(MenuDriver.JOY_B)
	check_eq(_flow.state, GameFlow.State.TITLE, "B on the title screen does nothing")
	return true


func test_settings_screen_follows_the_mode_and_the_launch_is_a_command() -> bool:
	await _new_flow()
	await _driver.pad(MenuDriver.JOY_A)
	await _driver.pad(MenuDriver.JOY_A) # first mode: the battle
	check_eq(_flow.state, GameFlow.State.SETUP, "the settings of the battle")
	var setup_screen := _flow.setup_screen
	check(setup_screen.rows.has("size") and setup_screen.rows.has("duration") and setup_screen.rows.has("map"), "the battle offers size, duration and map")
	var map_row := setup_screen.rows["map"] as OptionSelector
	await _driver.walk_to(map_row, MenuDriver.JOY_DOWN)
	check(_driver.focus_owner() == map_row, "the focus is on the map row")
	var start_index := map_row.index
	await _driver.pad(MenuDriver.JOY_RIGHT)
	check(map_row.index != start_index, "right changes the value")
	check_eq(setup_screen.draft.map_id, MatchCatalog.current().maps_for(MatchCatalog.current().mode(&"battle"))[map_row.index].id, "the draft follows the row")
	# The generated map is listed greyed and cannot be launched.
	var catalog := MatchCatalog.current()
	var maps := catalog.maps_for(catalog.mode(&"battle"))
	var generated_index: int = -1
	for i: int in maps.size():
		if maps[i].id == &"generated":
			generated_index = i
	map_row.index = generated_index
	map_row.changed.emit(generated_index)
	check(not setup_screen.is_launchable(), "a map that is not made cannot be launched")
	map_row.index = 0
	map_row.changed.emit(0)
	check(setup_screen.is_launchable(), "the first map can")
	# What decides the match when time is up: the survivors, and the rule to come greyed.
	check(setup_screen.rows.has("end_rule"), "the battle offers the rule of the end of time")
	var rule_row := setup_screen.rows["end_rule"] as OptionSelector
	check_eq(setup_screen.draft.end_rule, &"survivors", "the survivors by default")
	rule_row.step(1)
	check_eq(setup_screen.draft.end_rule, &"charge_exhaustion", "the draft follows the row")
	check(rule_row.text.contains("à venir") and rule_row.theme_type_variation == GameTheme.UNAVAILABLE_SELECTOR, "the rule to come is greyed and says so")
	check(not setup_screen.is_launchable(), "and cannot be launched")
	check(setup_screen.status_text().contains("règle"), "the screen says which choice is the problem")
	var launched: Array[MatchSetup] = []
	setup_screen.launch_requested.connect(func(chosen: MatchSetup) -> void: launched.append(chosen))
	setup_screen.launch_button.pressed.emit()
	check(launched.is_empty(), "nothing is launched with it")
	rule_row.step(1)
	check(setup_screen.is_launchable() and setup_screen.status_text().is_empty(), "back on the survivors the match can go")
	await _driver.pad(MenuDriver.JOY_B)
	check_eq(_flow.state, GameFlow.State.MODE, "B goes back from the settings")
	# The training duel has its own rows: no size, one map.
	await _driver.walk_to(_flow.mode_screen.buttons[&"training_duel"] as Control, MenuDriver.JOY_DOWN)
	await _driver.pad(MenuDriver.JOY_A)
	check_eq(_flow.state, GameFlow.State.SETUP, "the settings of the training duel")
	check(not setup_screen.rows.has("size"), "a duel has no size to choose")
	check(setup_screen.rows.has("enemy"), "but an opponent to choose")
	return true


func test_a_command_with_a_bad_setup_is_refused() -> bool:
	await _new_flow()
	var refusals: Array[String] = []
	_flow.command_rejected.connect(func(reason: String) -> void: refusals.append(reason))
	var bad := _small_setup()
	bad.map_id = &"generated"
	check(not _flow.execute(MatchCommand.start(1, bad)), "an unavailable map is refused")
	var worse := _small_setup()
	worse.armies.clear()
	check(not _flow.execute(MatchCommand.start(1, worse)), "a match with no army is refused")
	check(not _flow.execute(MatchCommand.restart(1)), "no restart before a first match")
	check_eq(refusals.size(), 3, "each refusal says why")
	check_eq(_flow.state, GameFlow.State.TITLE, "and nothing started")
	return true


func test_a_small_match_from_loading_to_the_end_screen_and_the_way_back() -> bool:
	await _new_flow()
	check(_flow.execute(MatchCommand.start(1, _small_setup())), "the command is accepted")
	check_eq(_flow.state, GameFlow.State.LOADING, "the loading screen comes first")
	check(_flow.loading_screen.visible, "and is shown")
	check_eq(GameMouse.requested, Input.MOUSE_MODE_VISIBLE, "the mouse is free while loading")
	check(await _wait_state(GameFlow.State.PLAYING), "the match starts")
	var session := _flow.session
	check_eq(session.soldiers.size(), 6, "three soldiers a side")
	check(session.has_player() and session.local_unit.controller is PlayerController, "the human plays the commander")
	check_eq(session.local_unit.player_id, 1, "with his player id")
	check_eq(GameMouse.requested, Input.MOUSE_MODE_CAPTURED, "the mouse is captured while a soldier is played")
	check(not _flow.menu_layer.visible, "no menu over the match")
	for i: int in 20:
		await tree.physics_frame
	check(session.rules.elapsed_ticks > 0, "the match ticks")
	# Pause and resume with the keyboard, then with the gamepad.
	await _driver.key(KEY_ESCAPE)
	check_eq(_flow.state, GameFlow.State.PAUSED, "Esc opens the pause menu")
	check(tree.paused, "the match is stopped")
	check(_flow.pause_screen.visible and _driver.focus_owner() == _flow.pause_screen.resume_button, "the pause menu has the focus on Reprendre")
	check_eq(GameMouse.requested, Input.MOUSE_MODE_VISIBLE, "the mouse is free in the pause menu")
	var frozen := session.rules.elapsed_ticks
	for i: int in 10:
		await tree.process_frame
	check_eq(session.rules.elapsed_ticks, frozen, "nothing ticks while paused")
	await _driver.pad(MenuDriver.JOY_START)
	check_eq(_flow.state, GameFlow.State.PLAYING, "the Menu button resumes")
	check(not tree.paused, "the match runs again")
	check_eq(GameMouse.requested, Input.MOUSE_MODE_CAPTURED, "the mouse is captured again")
	await _driver.key(KEY_ESCAPE)
	await _driver.pad(MenuDriver.JOY_B)
	check_eq(_flow.state, GameFlow.State.PLAYING, "B resumes too")
	# The end.
	session.rules.force_end(0)
	check(await _wait_state(GameFlow.State.ENDED), "the end screen comes")
	check(_flow.end_screen.visible and _driver.focus_owner() == _flow.end_screen.rematch_button, "with the focus on Revanche")
	check_eq(GameMouse.requested, Input.MOUSE_MODE_VISIBLE, "the mouse is free on the end screen")
	check(tree.paused, "the match is frozen behind it")
	# A rematch starts the same setup again.
	var first_seed := _flow.last_setup.rng_seed
	await _driver.pad(MenuDriver.JOY_A)
	check(await _wait_state(GameFlow.State.PLAYING), "the rematch starts a new match")
	check(_flow.session != session, "a new session")
	check(_flow.last_setup.rng_seed != first_seed, "with another seed (a rematch is another game)")
	check(_flow.last_setup.rng_seed >= 0 and _flow.last_setup.rng_seed <= MatchSetup.MAX_SEED, "inside the range the settings screen accepts")
	check_eq(_flow.session.soldiers.size(), 6, "and the same armies")
	# The pause menu's « Recommencer » replays the same game; an explicit seed in the command is the one used.
	var kept_seed := _flow.last_setup.rng_seed
	check(_flow.execute(MatchCommand.restart(1)), "a restart with no seed")
	check(await _wait_state(GameFlow.State.LOADING), "the old match is released first")
	check(await _wait_state(GameFlow.State.PLAYING), "starts")
	check_eq(_flow.last_setup.rng_seed, kept_seed, "the same game again, same seed")
	check(_flow.execute(MatchCommand.restart(1, 271828)), "a restart with a seed")
	check(await _wait_state(GameFlow.State.LOADING), "the old match is released first, again")
	check(await _wait_state(GameFlow.State.PLAYING), "starts too")
	check_eq(_flow.last_setup.rng_seed, 271828, "the seed of the command is the match's")
	check(not _flow.execute(MatchCommand.restart(1, MatchSetup.MAX_SEED + 1)), "a seed out of range is refused")
	check_eq(_flow.last_setup.rng_seed, 271828, "and nothing changed")
	check_eq(_flow.state, GameFlow.State.PLAYING, "the match goes on")

	# Leave by the pause menu.
	await _driver.key(KEY_ESCAPE)
	await _driver.walk_to(_flow.pause_screen.menu_button, MenuDriver.JOY_DOWN)
	await _driver.pad(MenuDriver.JOY_A)
	await tree.process_frame
	check_eq(_flow.state, GameFlow.State.TITLE, "Quitter vers le menu goes to the title screen")
	check(_flow.session == null and not tree.paused, "nothing of the match is left, the game runs")
	check_eq(_flow.world.get_child_count(), 0, "the world is empty")
	check_eq(GameMouse.requested, Input.MOUSE_MODE_VISIBLE, "and the mouse is free")
	check(_driver.focus_owner() == _flow.title_screen.play_button, "the title has the focus")
	return true


func test_end_screen_leads_to_the_settings_and_to_the_menu() -> bool:
	await _new_flow()
	_flow.execute(MatchCommand.start(1, _small_setup(&"battle", 2)))
	check(await _wait_state(GameFlow.State.PLAYING), "the match starts")
	_flow.session.rules.force_end(1)
	check(await _wait_state(GameFlow.State.ENDED), "the end screen comes")
	check_eq(_flow.end_screen.rematch_button.theme_type_variation, GameTheme.PRIMARY_BUTTON, "Revanche is the main action")
	await _driver.walk_to(_flow.end_screen.settings_button, MenuDriver.JOY_RIGHT)
	await _driver.pad(MenuDriver.JOY_A)
	await tree.process_frame
	check_eq(_flow.state, GameFlow.State.SETUP, "Modifier les réglages goes to the settings")
	check_eq(_flow.setup_screen.draft.map_id, &"training_ground", "with the settings of the match just played")
	check_eq(_flow.setup_screen.draft.rng_seed, 4242, "and its seed")
	await _driver.pad(MenuDriver.JOY_B)
	check_eq(_flow.state, GameFlow.State.MODE, "B goes back to the modes")
	await _driver.pad(MenuDriver.JOY_B)
	check_eq(_flow.state, GameFlow.State.TITLE, "and to the title")
	return true


func test_giving_up_while_loading_goes_back_to_the_settings() -> bool:
	await _new_flow()
	await _driver.pad(MenuDriver.JOY_A)
	await _driver.pad(MenuDriver.JOY_A)
	check_eq(_flow.state, GameFlow.State.SETUP, "on the settings")
	_flow.execute(MatchCommand.start(1, _small_setup(&"battle", 30)))
	check_eq(_flow.state, GameFlow.State.LOADING, "loading")
	check(_driver.focus_owner() == _flow.loading_screen.cancel_button, "the loading screen has a focus too")
	await _driver.pad(MenuDriver.JOY_B)
	await tree.process_frame
	await tree.process_frame
	check_eq(_flow.state, GameFlow.State.SETUP, "B cancels the loading")
	for i: int in 30:
		await tree.process_frame
	check(_flow.session == null, "the session being made was dropped")
	check_eq(_flow.world.get_child_count(), 0, "nothing of it stays in the world")
	return true


func test_player_takes_another_soldier_when_his_falls() -> bool:
	await _new_flow()
	var setup := _small_setup(&"battle", 4)
	_flow.execute(MatchCommand.start(1, setup))
	check(await _wait_state(GameFlow.State.PLAYING), "the match starts")
	var session := _flow.session
	var first := session.local_unit
	var changes: Array[Unit] = []
	session.player_unit_changed.connect(func(unit: Unit) -> void: changes.append(unit))
	# The player's soldier dies: after the delay he plays another one of his army.
	first.combat.kill()
	var took := await wait_until(func() -> bool: return session.local_unit != first, 10.0)
	check(took, "the player takes another soldier")
	check(session.local_unit.army_id == first.army_id and not session.local_unit.is_dead, "of his army, alive")
	check(session.local_unit.controller is PlayerController and not first.controller is PlayerController, "the controller followed")
	check_eq(session.rig.target, session.local_unit, "so did the camera")
	check_eq(changes.size(), 1, "announced once")
	check(session.rules.result == null, "the match goes on")
	return true



## The real map, through the real loading: the soldiers stand on the terrain, and the first seconds of the battle cost no
## soldier a blow from his own army (the armies' shooters used to stand behind their commander and shoot him in the head).
func test_real_map_battle_has_no_friendly_fire_at_the_start() -> bool:
	await _new_flow()
	var setup := MatchCatalog.current().default_setup(&"battle", 4242)
	for entry: ArmySetup in setup.armies:
		entry.size = 12
	_flow.execute(MatchCommand.start(1, setup))
	check(await _wait_state(GameFlow.State.PLAYING, 120.0), "the real map loads and the match starts")
	if _flow.state != GameFlow.State.PLAYING:
		return true
	var friendly: Array[String] = []
	for unit: Unit in _flow.session.soldiers:
		unit.hit_received.connect(func(info: HitInfo) -> void:
			if info.friendly:
				friendly.append("%d by %d at tick %d" % [unit.unit_id, info.attacker.unit_id if info.attacker != null else -1, _flow.session.rules.elapsed_ticks]))
	for i: int in 300:
		await tree.physics_frame
	check_eq(friendly, [], "no friendly hit in the first five seconds")
	var local := _flow.session.local_unit
	check(local != null and local.health.value > 50.0, "the player's soldier is whole")
	return true


## Giving up while the soldiers are being made (the session exists and is building): it is freed once, nothing of it stays, and a
## new match made at once has its own soldiers (a duplicate unit_id would be refused by the spawner).
func test_giving_up_while_the_armies_are_being_made() -> bool:
	for use_cancel: bool in [true, false]:
		await _new_flow()
		_flow.execute(MatchCommand.start(1, _small_setup(&"battle", 30)))
		var building := await wait_until(func() -> bool: return _flow.session != null and _flow.session.state == MatchSession.State.BUILDING, 30.0)
		check(building, "the session is being built (cancel %s)" % use_cancel)
		if not building:
			continue
		if use_cancel:
			await _driver.pad(MenuDriver.JOY_B)
			var back := await wait_until(func() -> bool: return _flow.state != GameFlow.State.LOADING, 10.0)
			check(back, "B gives up the loading")
			check(_flow.session == null, "the session is gone")
			check_eq(_flow.world.get_child_count(), 0, "nothing of it stays in the world")
			check_eq(UnitContacts.units().size(), 0, "and none of its soldiers is registered")
		else:
			# A new start while building replaces the match being made.
			_flow.execute(MatchCommand.start(1, _small_setup(&"battle", 2)))
			check(await _wait_state(GameFlow.State.PLAYING), "the second match starts")
			check_eq(_flow.world.get_child_count(), 1, "only one match in the world")
			check_eq(_flow.session.soldiers.size(), 4, "with its own soldiers")
			check_eq(UnitContacts.units().size(), 4, "and no soldier of the first one")
	return true


## The end screen comes up while the player still fights: his presses (B dodge, A jump, Esc, Enter, a click) must not answer it
## for the first moments, and B is never a way out of it.
func test_end_screen_ignores_the_input_of_the_fight() -> bool:
	_settings.end_input_delay_seconds = 0.6
	await _new_flow()
	_flow.execute(MatchCommand.start(1, _small_setup(&"battle", 2)))
	check(await _wait_state(GameFlow.State.PLAYING), "the match starts")
	_flow.session.rules.force_end(0)
	check(await _wait_state(GameFlow.State.ENDED), "the end screen comes")
	var starts: Array[int] = []
	_flow.state_changed.connect(func(new_state: GameFlow.State) -> void: starts.append(new_state))
	await _driver.pad(MenuDriver.JOY_B)
	await _driver.pad(MenuDriver.JOY_A)
	await _driver.key(KEY_ESCAPE)
	await _driver.key(KEY_ENTER)
	await _driver.key(KEY_SPACE)
	check_eq(_flow.state, GameFlow.State.ENDED, "no press of the first moments answers the screen")
	check(starts.is_empty(), "and nothing started")
	check(_driver.focus_owner() == _flow.end_screen.rematch_button, "the focus did not move")
	await get_tree_wait(0.7)
	await _driver.pad(MenuDriver.JOY_B)
	check_eq(_flow.state, GameFlow.State.ENDED, "later, B does not leave for the title either")
	check(_driver.focus_owner() == _flow.end_screen.menu_button, "it takes the focus to Menu principal")
	await _driver.pad(MenuDriver.JOY_B)
	check_eq(_flow.state, GameFlow.State.ENDED, "a second B does nothing more")
	await _driver.pad(MenuDriver.JOY_A)
	await tree.process_frame
	check_eq(_flow.state, GameFlow.State.TITLE, "A on Menu principal leaves")
	_settings.end_input_delay_seconds = 0.0
	return true


func get_tree_wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await tree.process_frame


## A map that does not load: the player is back on the settings and is told so (not just a warning in a log).
func test_a_map_that_does_not_load_is_announced() -> bool:
	await _new_flow()
	var map := MatchCatalog.current().map(&"training_ground")
	var saved := map.scene_path
	map.scene_path = "res://maps/nope/nope.tscn"
	await _driver.pad(MenuDriver.JOY_A)
	await _driver.pad(MenuDriver.JOY_A)
	var rejected: Array[String] = []
	_flow.command_rejected.connect(func(reason: String) -> void: rejected.append(reason))
	_flow.execute(MatchCommand.start(1, _small_setup(&"battle", 2)))
	var back := await wait_until(func() -> bool: return _flow.state == GameFlow.State.SETUP, 10.0)
	map.scene_path = saved
	check(back, "the flow is back on the settings")
	check_eq(rejected.size(), 1, "the failure was announced as a signal")
	check(_flow.setup_screen.status_text().contains("n'a pas pu démarrer"), "and on the screen: '%s'" % _flow.setup_screen.status_text())
	check(_flow.session == null and _flow.world.get_child_count() == 0, "nothing of the match stays")
	return true


## Giving up while the map is being read leaves nothing with the loader: the result is collected when it arrives, and a restart
## of the same map takes the reading over (one request, one collection).
func test_a_map_read_that_was_given_up_is_collected() -> bool:
	await _new_flow()
	var path := MatchCatalog.current().map(&"battle_01").scene_path
	await _driver.pad(MenuDriver.JOY_A)
	await _driver.pad(MenuDriver.JOY_A)
	_flow.execute(MatchCommand.start(1, MatchCatalog.current().default_setup(&"battle", 1)))
	check_eq(_flow.state, GameFlow.State.LOADING, "the real map is loading")
	await _driver.pad(MenuDriver.JOY_B)
	check(await wait_until(func() -> bool: return _flow.state == GameFlow.State.SETUP, 5.0), "B gives up")
	check(await wait_until(func() -> bool: return _flow._draining.is_empty(), 120.0), "the reading that went on was collected")
	check_eq(ResourceLoader.load_threaded_get_status(path), ResourceLoader.THREAD_LOAD_INVALID_RESOURCE, "the loader holds nothing")
	# Give up and start again at once: the second start takes the reading over and plays.
	var small := MatchCatalog.current().default_setup(&"battle", 2)
	for entry: ArmySetup in small.armies:
		entry.size = 2
	_flow.execute(MatchCommand.start(1, small))
	await _driver.pad(MenuDriver.JOY_B)
	await tree.process_frame
	_flow.execute(MatchCommand.start(1, small))
	check(await _wait_state(GameFlow.State.PLAYING, 120.0), "the second start plays")
	check_eq(_flow.session.soldiers.size(), 4, "with its soldiers")
	_flow.execute(MatchCommand.abandon(1))
	await tree.process_frame
	check_eq(ResourceLoader.load_threaded_get_status(path), ResourceLoader.THREAD_LOAD_INVALID_RESOURCE, "and the loader holds nothing at the end")
	return true


## Pause, resume and the rest are commands of a player of the match: stamped with the tick, refused from a stranger.
func test_pause_and_the_other_commands_come_from_a_player_of_the_match() -> bool:
	await _new_flow()
	_flow.execute(MatchCommand.start(1, _small_setup(&"battle", 2)))
	check(await _wait_state(GameFlow.State.PLAYING), "the match starts")
	for i: int in 30:
		await tree.physics_frame
	var rejected: Array[String] = []
	_flow.command_rejected.connect(func(reason: String) -> void: rejected.append(reason))
	var stranger := MatchCommand.pause(7)
	check(not _flow.execute(stranger), "a player who is not in the match cannot pause it")
	check_eq(_flow.state, GameFlow.State.PLAYING, "and nothing paused")
	check_eq(rejected.size(), 1, "the refusal is announced")
	check(not _flow.execute(MatchCommand.abandon(7)), "nor can he abandon it")
	check(not _flow.execute(MatchCommand.restart(0)), "nor a command with no player")
	var pause := MatchCommand.pause(1)
	check(_flow.execute(pause), "the player pauses")
	check_eq(_flow.state, GameFlow.State.PAUSED, "paused")
	check(pause.tick >= 30, "the command carries the tick it reached (%d)" % pause.tick)
	var round_trip := MatchCommand.from_dict(pause.to_dict())
	check(round_trip.kind == MatchCommand.Kind.PAUSE and round_trip.player_id == 1 and round_trip.tick == pause.tick, "and survives a dictionary")
	check(not _flow.execute(MatchCommand.pause(1)), "a second pause does nothing")
	check(_flow.execute(MatchCommand.resume(1)), "the player resumes")
	check_eq(_flow.state, GameFlow.State.PLAYING, "playing again")
	await _driver.key(KEY_ESCAPE)
	check_eq(_flow.state, GameFlow.State.PAUSED, "Esc still pauses (it goes through the same command)")
	return true
