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
	var players := _players(_flow.world)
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
	_flow.session.rules.force_end(0)
	check(await wait_until(func() -> bool: return _flow.state == GameFlow.State.ENDED, 10.0), "the match ends")
	await tree.process_frame
	await tree.process_frame
	players = _players(_flow.world)
	still_running = 0
	for player: Node in players:
		if bool(player.get("playing")) and not bool(player.get("stream_paused")):
			still_running += 1
	check_eq(still_running, 0, "no player goes on sounding behind the end screen")
	return true
