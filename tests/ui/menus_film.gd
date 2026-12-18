extends Node
## Films the menus the way a player uses them, with the events of a gamepad (docs/TECH.md 5.14): title, modes, a mode that is
## not made, the settings, the loading of the real map, the match, the pause, the end screen and the way back. Stills are
## saved under `--stills <dir>`; the film itself is the Movie Maker's job (tools/render_video.sh). `--sizes` plays only the screens
## that have no match behind them (for the other window sizes).
##   MENUS_FILM_STILLS=<dir> RESOLUTION=1920x1080 tools/render_video.sh res://tests/ui/menus_film.tscn 2600 <out_dir> menus_manette 30
## (`MENUS_FILM_SIZES=1` is the `--sizes` switch for that script, which passes no argument to the scene.)
##   godot ... res://tests/ui/menus_film.tscn -- --stills <dir> [--sizes]

var _flow: GameFlow
var _driver: MenuDriver
var _stills_dir: String = ""
var _frames: int = 0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--stills")
	if at >= 0 and at + 1 < args.size():
		_stills_dir = args[at + 1]
	elif not OS.get_environment("MENUS_FILM_STILLS").is_empty():
		_stills_dir = OS.get_environment("MENUS_FILM_STILLS") # tools/render_video.sh passes no argument to the scene
	if not _stills_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(_stills_dir)
	_flow = GameFlow.new()
	_flow.real_exit = false
	add_child(_flow)
	_driver = MenuDriver.new(get_tree().root, get_tree())
	_play(args.has("--sizes") or OS.get_environment("MENUS_FILM_SIZES") == "1")


func _frames_of(count: int) -> void:
	for i: int in count:
		await get_tree().process_frame
		_frames += 1


func _still(still_name: String) -> void:
	await _frames_of(3)
	if _stills_dir.is_empty():
		return
	var image := get_viewport().get_texture().get_image()
	image.save_png("%s/%s.png" % [_stills_dir, still_name])


## A pad press with a pause after it so that a watcher sees what changed.
func _pad(button: int, hold: int = 12) -> void:
	await _driver.pad(button)
	await _frames_of(hold)


func _result(outcome: MatchResult.Outcome, reason: MatchResult.Reason) -> MatchResult:
	var result := MatchResult.new()
	result.outcome = outcome
	result.reason = reason
	result.winner_army_id = -1 if outcome == MatchResult.Outcome.DRAW else (0 if outcome == MatchResult.Outcome.VICTORY else 1)
	result.local_army_id = 0
	result.mode_id = &"battle"
	result.map_id = &"battle_01"
	result.rng_seed = 482913
	result.duration_ticks = 60 * 412
	if outcome == MatchResult.Outcome.DRAW:
		# Time is up with as many survivors on each side: the same figures for both armies.
		result.armies = [
			{"army_id": 0, "initial": 25, "survivors": 7, "deaths": 18, "kills": 18, "friendly_kills": 1, "best_tier": 2, "tier_events": 3},
			{"army_id": 1, "initial": 25, "survivors": 7, "deaths": 18, "kills": 18, "friendly_kills": 0, "best_tier": 2, "tier_events": 3},
		]
	else:
		result.armies = [
			{"army_id": 0, "initial": 25, "survivors": 9 if outcome == MatchResult.Outcome.VICTORY else 0, "deaths": 16 if outcome == MatchResult.Outcome.VICTORY else 25, "kills": 22, "friendly_kills": 1, "best_tier": 3, "tier_events": 5},
			{"army_id": 1, "initial": 25, "survivors": 0 if outcome == MatchResult.Outcome.VICTORY else 7, "deaths": 25 if outcome == MatchResult.Outcome.VICTORY else 18, "kills": 16, "friendly_kills": 0, "best_tier": 2, "tier_events": 3},
		]
	result.player = {"kills": 6, "soldiers_lost": 2, "takeovers": 2, "best_tier": 3, "favor_peak": 71.5}
	result.favor_tiers = [{"tick": 900, "unit_id": 1, "army_id": 0, "player_id": 1, "tier": 1, "value": 25.0}, {"tick": 5000, "unit_id": 1002, "army_id": 0, "player_id": 0, "tier": 2, "value": 50.0}]
	return result


func _play(sizes_only: bool) -> void:
	await _frames_of(30)
	await _still("01_title")
	await _frames_of(30)
	# Modes: down through the list to a mode that is not made, A on it, then back up.
	await _pad(MenuDriver.JOY_A, 30)
	await _still("02_modes")
	await _pad(MenuDriver.JOY_DOWN, 24)
	await _still("03_modes_training_duel")
	await _pad(MenuDriver.JOY_DOWN, 24)
	await _pad(MenuDriver.JOY_A, 30)
	await _still("04_modes_coming_soon")
	await _pad(MenuDriver.JOY_UP, 12)
	await _pad(MenuDriver.JOY_UP, 12)
	# The settings of the battle.
	await _pad(MenuDriver.JOY_A, 30)
	await _still("05_setup_battle")
	var setup_screen := _flow.setup_screen
	await _driver.walk_to(setup_screen.rows["size"] as Control, MenuDriver.JOY_UP, 12)
	await _frames_of(20)
	await _pad(MenuDriver.JOY_LEFT, 18)
	await _pad(MenuDriver.JOY_LEFT, 18)
	await _still("06_setup_size_changed")
	await _driver.walk_to(setup_screen.rows["map"] as Control, MenuDriver.JOY_UP, 12)
	await _pad(MenuDriver.JOY_RIGHT, 18)
	await _pad(MenuDriver.JOY_RIGHT, 18)
	await _still("07_setup_map_not_made")
	await _pad(MenuDriver.JOY_LEFT, 18)
	await _pad(MenuDriver.JOY_LEFT, 18)
	# What decides the match when time is up: the rule to come is greyed and the launch says why.
	await _driver.walk_to(setup_screen.rows["end_rule"] as Control, MenuDriver.JOY_DOWN, 12)
	await _pad(MenuDriver.JOY_RIGHT, 18)
	await _still("07b_setup_end_rule_to_come")
	await _pad(MenuDriver.JOY_LEFT, 18)
	# Back out to the end screens that need no match, for the sizes run.
	if sizes_only:
		await _driver.walk_to(setup_screen.launch_button, MenuDriver.JOY_DOWN, 12)
		_flow.pause_screen.open()
		_flow.overlay_layer.visible = true
		_flow.menu_layer.visible = false
		await _still("08_pause")
		_flow.pause_screen.close()
		_flow.end_screen.show_result(_result(MatchResult.Outcome.VICTORY, MatchResult.Reason.LAST_ARMY))
		_flow.end_screen.open()
		await _still("09_end_victory")
		_flow.end_screen.show_result(_result(MatchResult.Outcome.DEFEAT, MatchResult.Reason.PLAYER_ARMY_DEAD))
		_flow.end_screen.open()
		await _still("10_end_defeat")
		get_tree().quit()
		return
	# The battle on the real map, 12 soldiers an army.
	await _driver.walk_to(setup_screen.launch_button, MenuDriver.JOY_DOWN, 12)
	await _frames_of(15)
	await _still("08_setup_ready")
	await _pad(MenuDriver.JOY_A, 1)
	await _frames_of(6)
	await _still("09_loading_start")
	var guard: int = 0
	var halves: Array[String] = ["10b_loading_third", "10c_loading_most"] # stills taken when the bar is about a third, then two thirds full
	var thresholds: Array[float] = [0.3, 0.65]
	while _flow.state == GameFlow.State.LOADING and guard < 900:
		guard += 1
		await _frames_of(1)
		if guard == 25:
			await _still("10_loading")
		if not halves.is_empty() and _flow.loading_screen.bar.value >= thresholds[0] * _flow.loading_screen.bar.max_value:
			thresholds.pop_front()
			await _still(halves.pop_front())
	await _frames_of(60)
	await _still("11_match_start")
	await _frames_of(150)
	await _still("12_match")
	await _pad(MenuDriver.JOY_START, 24)
	await _still("13_pause")
	await _driver.walk_to(_flow.pause_screen.menu_button, MenuDriver.JOY_DOWN, 12)
	await _frames_of(20)
	await _still("14_pause_menu_item")
	await _driver.walk_to(_flow.pause_screen.resume_button, MenuDriver.JOY_UP, 12)
	await _pad(MenuDriver.JOY_B, 90)
	await _still("15_match_resumed")
	# The end.
	_flow.session.rules.force_end(0)
	await _frames_of(30)
	await _still("16_match_ending")
	var waited: int = 0
	while _flow.state != GameFlow.State.ENDED and waited < 300:
		waited += 1
		await _frames_of(1)
	await _frames_of(40)
	await _still("17_end_victory")
	_flow.end_screen.show_result(_result(MatchResult.Outcome.DEFEAT, MatchResult.Reason.PLAYER_ARMY_DEAD))
	_flow.end_screen.open()
	await _frames_of(30)
	await _still("18_end_defeat")
	_flow.end_screen.show_result(_result(MatchResult.Outcome.DRAW, MatchResult.Reason.TIME_UP))
	_flow.end_screen.open()
	await _frames_of(30)
	await _still("19_end_time_up")
	_flow.end_screen.show_result(_result(MatchResult.Outcome.VICTORY, MatchResult.Reason.LAST_ARMY))
	_flow.end_screen.open()
	await _driver.walk_to(_flow.end_screen.menu_button, MenuDriver.JOY_RIGHT, 12)
	await _frames_of(30)
	await _pad(MenuDriver.JOY_A, 60)
	await _still("20_back_to_title")
	if not _stills_dir.is_empty():
		var file := FileAccess.open("%s/frames.txt" % _stills_dir, FileAccess.WRITE)
		file.store_string(str(_frames))
	get_tree().quit()
