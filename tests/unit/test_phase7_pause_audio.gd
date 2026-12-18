extends TestSuite
## The sound of a match stops with the match (docs/TECH.md 5.13 and 5.12): on the pause menu and on the end screen every player of the map (the
## ambience of battle_01, the sounds of the fight) is held, and goes on from where it was when the match is taken up again.

var _flow: GameFlow


func after_all() -> void:
	if _flow != null and is_instance_valid(_flow):
		tree.paused = false
		tree.root.remove_child(_flow)
		_flow.free()
		await tree.process_frame
	_flow = null


## Every audio player under `node`, 2D, 3D and plain.
func _players(node: Node, out: Array[Node] = []) -> Array[Node]:
	if node is AudioStreamPlayer or node is AudioStreamPlayer3D or node is AudioStreamPlayer2D:
		out.append(node)
	for child: Node in node.get_children():
		_players(child, out)
	return out


func _held(players: Array[Node]) -> int:
	var count: int = 0
	for player: Node in players:
		if bool(player.get("stream_paused")):
			count += 1
	return count


## Four long sounds of the fight, played by the hub of the root (the hub is not a child of the match) beside the soldier the player plays.
func _fight_sounds() -> int:
	var role := SoundRole.new()
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	var data := PackedByteArray()
	data.resize(22050 * 2 * 20) # 20 s of silence: long enough to still be sounding when the test looks
	wav.data = data
	role.stream = wav
	role.max_distance = 500.0
	var hub := CombatAudio.of(tree)
	var at := _flow.session.local_unit.global_position
	var started: int = 0
	for i: int in 4:
		if hub.request(role, at + Vector3(float(i), 0.0, 0.0)) != null:
			started += 1
	return started


func _hub_playing() -> int:
	var count: int = 0
	for player: Node in _players(CombatAudio.of(tree)):
		if bool(player.get("playing")):
			count += 1
	return count


func _hub_running() -> int:
	var count: int = 0
	for player: Node in _players(CombatAudio.of(tree)):
		if bool(player.get("playing")) and not bool(player.get("stream_paused")):
			count += 1
	return count


func _start(rng_seed: int) -> bool:
	if _flow == null or not is_instance_valid(_flow):
		_flow = GameFlow.new()
		_flow.real_exit = false
		_flow.loading_min_override = 0.0
		tree.root.add_child(_flow)
		await tree.process_frame
	var setup := MatchCatalog.current().default_setup(&"battle", rng_seed)
	setup.map_id = &"training_ground"
	setup.local_player_id = 1
	setup.armies[0].player_id = 1
	for entry: ArmySetup in setup.armies:
		entry.size = 4
	_flow.execute(MatchCommand.start(1, setup))
	return await wait_until(func() -> bool: return _flow.state == GameFlow.State.PLAYING, 60.0)


## Whatever way the match is left (give up to the menu, Recommencer, the rematch, the main menu of the end screen), the fight is silent afterwards.
func test_no_sound_of_the_fight_goes_on_after_a_match_is_left() -> bool:
	check(await _start(21), "a match starts")
	for way: String in ["abandon", "restart", "rematch", "end then menu"]:
		check_eq(_fight_sounds(), 4, "%s: four sounds of the fight are playing" % way)
		check(_hub_playing() >= 4, "%s: the hub holds them playing" % way)
		match way:
			"abandon":
				check(_flow.execute(MatchCommand.abandon(1)), "the player gives up to the menu")
			"restart":
				check(_flow.execute(MatchCommand.restart(1)), "Recommencer")
			"rematch":
				check(_flow.execute(MatchCommand.restart(1, 7)), "the rematch")
			_:
				_flow.session.rules.force_end(0)
				check(await wait_until(func() -> bool: return _flow.state == GameFlow.State.ENDED, 10.0), "the match ends")
				check(_flow.execute(MatchCommand.abandon(1)), "Menu principal")
		for i: int in 4:
			await tree.process_frame
		check_eq(_hub_playing(), 0, "%s: nothing of the fight is sounding in the menu or the loading screen" % way)
		if way == "abandon" or way == "end then menu":
			check_eq(_flow.state, GameFlow.State.TITLE, "%s: back to the title" % way)
			if way != "end then menu":
				check(await _start(22), "%s: a match starts again" % way)
		else:
			check(await wait_until(func() -> bool: return _flow.state == GameFlow.State.PLAYING, 60.0), "%s: the new match starts" % way)
	return true


func test_the_sound_is_held_by_the_pause_and_by_the_end() -> bool:
	_flow = GameFlow.new()
	_flow.real_exit = false
	_flow.loading_min_override = 0.0
	tree.root.add_child(_flow)
	await tree.process_frame
	var setup := MatchCatalog.current().default_setup(&"battle", 5)
	setup.map_id = &"battle_01"
	setup.local_player_id = 1
	setup.armies[0].player_id = 1
	for entry: ArmySetup in setup.armies:
		entry.size = 6
	_flow.execute(MatchCommand.start(1, setup))
	check(await wait_until(func() -> bool: return _flow.state == GameFlow.State.PLAYING, 60.0), "the match on battle_01 starts")
	for i: int in 90:
		await tree.physics_frame
	check_eq(_fight_sounds(), 4, "four sounds of the fight are playing too")
	for i: int in 6:
		await tree.process_frame # the audio server takes them up
	var players := _players(_flow.world)
	players.append_array(_players(CombatAudio.of(tree)))
	var sounding: Array[Node] = []
	for player: Node in players:
		if bool(player.get("playing")):
			sounding.append(player)
	check(sounding.size() >= 2, "the ambience is sounding (%d players)" % sounding.size())
	check_eq(_held(players), 0, "nothing is held while the match is played")
	var bus_before := AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Master"))
	check(_flow.execute(MatchCommand.pause(1)), "the pause menu opens")
	await tree.process_frame
	await tree.process_frame
	check_eq(_flow.state, GameFlow.State.PAUSED, "the match is paused")
	players = _players(_flow.world)
	players.append_array(_players(CombatAudio.of(tree)))
	var still_running: int = 0
	for player: Node in players:
		if bool(player.get("playing")) and not bool(player.get("stream_paused")):
			still_running += 1
	check_eq(still_running, 0, "no player goes on sounding under the pause menu")
	check(_held(players) >= sounding.size(), "every one that sounded is held, not cut (%d held)" % _held(players))
	check_eq(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Master")), bus_before, "the mix itself is untouched")
	check(_flow.execute(MatchCommand.resume(1)), "the match is taken up again")
	await tree.process_frame
	await tree.process_frame
	check_eq(_held(_players(_flow.world)), 0, "and the sound goes on")
	check_eq(_held(_players(CombatAudio.of(tree))), 0, "the sounds of the fight too")
	_flow.session.rules.force_end(0)
	check(await wait_until(func() -> bool: return _flow.state == GameFlow.State.ENDED, 10.0), "the match ends")
	await tree.process_frame
	await tree.process_frame
	players = _players(_flow.world)
	players.append_array(_players(CombatAudio.of(tree)))
	still_running = 0
	for player: Node in players:
		if bool(player.get("playing")) and not bool(player.get("stream_paused")):
			still_running += 1
	check_eq(still_running, 0, "no player goes on sounding behind the end screen")
	return true
