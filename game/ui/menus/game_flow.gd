class_name GameFlow
extends Node
## The flow of the game, from the title screen to the end screen and back (docs/TECH.md 5.12), and the scene the game starts with
## (game/ui/menus/main.tscn). It owns the menu screens, the pause and end overlays, and the match session, and it is the only
## place that starts or stops a match: every start goes through a `MatchCommand`.
##
##   title -> mode -> settings -> loading -> match (pause menu on Esc / Menu) -> end screen -> rematch | settings | title
##
## The mouse is free in every screen and captured only while a soldier is played (`GameMouse`). The window gets the
## interface's scaling (`UiScaling`) when the flow starts and gives it back when it ends, so that the test scenes opened from
## the debug menu draw as they always did.

signal state_changed(state: State)
signal match_started(session: MatchSession)
signal match_finished(result: MatchResult)
## A command was refused: why (for the developer; the screens only launch what they validated).
signal command_rejected(reason: String)
signal quit_requested

enum State { TITLE, MODE, SETUP, DEBUG, LOADING, PLAYING, PAUSED, ENDED }

## Tests: the flow does not quit the program nor change scene.
var real_exit: bool = true
## The id of the human of this machine.
var local_player_id: int = 1
## Tests: replaces `MenuSettings.loading_min_seconds` (negative = use the settings).
var loading_min_override: float = -1.0

var state: State = State.TITLE
var catalog: MatchCatalog
var settings: MenuSettings
var session: MatchSession
## The setup of the match that was started last: what a rematch and "Recommencer" play again.
var last_setup: MatchSetup

var title_screen: TitleScreen
var mode_screen: ModeScreen
var setup_screen: SetupScreen
var debug_screen: DebugScreen
var loading_screen: LoadingScreen
var pause_screen: PauseScreen
var end_screen: EndScreen
var menu_layer: CanvasLayer
var overlay_layer: CanvasLayer
var world: Node

var _stack: Array[MenuScreen] = []
var _backdrop: Control
var _footer: Label
var _load_path: String = ""
var _load_started_msec: int = 0
var _loading_phase: int = 0 # 0 not loading, 1 reading the map, 2 building the session
## Maps whose reading was given up while it ran: they are collected when they arrive, or the loader keeps them.
var _draining: Array[String] = []
var _token: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # the flow outlives the pause it causes
	catalog = MatchCatalog.current()
	settings = MenuSettings.current()
	UiInput.ensure()
	UiScaling.apply(get_window(), settings)
	tree_exiting.connect(_on_tree_exiting)
	world = Node.new()
	world.name = "World"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE # the match stops when the tree is paused, the menus do not
	add_child(world)
	menu_layer = CanvasLayer.new()
	menu_layer.name = "Menus"
	menu_layer.layer = 10
	add_child(menu_layer)
	_backdrop = _make_backdrop()
	menu_layer.add_child(_backdrop)
	title_screen = _add_screen(TitleScreen.new(), menu_layer) as TitleScreen
	mode_screen = _add_screen(ModeScreen.new(), menu_layer) as ModeScreen
	setup_screen = _add_screen(SetupScreen.new(), menu_layer) as SetupScreen
	debug_screen = _add_screen(DebugScreen.new(), menu_layer) as DebugScreen
	loading_screen = _add_screen(LoadingScreen.new(), menu_layer) as LoadingScreen
	_footer = _make_footer()
	menu_layer.add_child(_footer)
	overlay_layer = CanvasLayer.new()
	overlay_layer.name = "Overlays"
	overlay_layer.layer = 20
	overlay_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(overlay_layer)
	pause_screen = _add_screen(PauseScreen.new(), overlay_layer) as PauseScreen
	end_screen = _add_screen(EndScreen.new(), overlay_layer) as EndScreen
	_connect_screens()
	GameMouse.show_cursor()
	_stack = [title_screen]
	title_screen.open()
	_set_state(State.TITLE)


## The children have already left the tree here (they exit before their parent's signal), and some of them listen to the
## window's size: the scale goes back to plain pixels once they are gone, on the next idle step.
func _on_tree_exiting() -> void:
	var tree := get_tree()
	if tree != null and tree.paused:
		tree.paused = false
	var window := get_window()
	if tree != null and window != null:
		tree.process_frame.connect(UiScaling.reset.bind(window), CONNECT_ONE_SHOT)


func _add_screen(screen: MenuScreen, layer: CanvasLayer) -> MenuScreen:
	screen.visible = false
	layer.add_child(screen)
	return screen


func _connect_screens() -> void:
	title_screen.play_pressed.connect(func() -> void: _push(mode_screen))
	title_screen.debug_pressed.connect(func() -> void: _push(debug_screen))
	title_screen.quit_pressed.connect(quit_game)
	mode_screen.mode_chosen.connect(_on_mode_chosen)
	setup_screen.launch_requested.connect(func(chosen: MatchSetup) -> void: execute(MatchCommand.start(local_player_id, chosen)))
	debug_screen.scene_chosen.connect(_open_debug_scene)
	for screen: MenuScreen in [mode_screen, setup_screen, debug_screen]:
		screen.back_requested.connect(back)
	loading_screen.cancel_requested.connect(_on_cancel_loading)
	pause_screen.resume_requested.connect(func() -> void: execute(MatchCommand.resume(local_player_id)))
	pause_screen.restart_requested.connect(func() -> void: execute(MatchCommand.restart(local_player_id)))
	pause_screen.menu_requested.connect(func() -> void: execute(MatchCommand.abandon(local_player_id)))
	pause_screen.quit_requested.connect(quit_game)
	# The rematch is another game: its seed is drawn here, by the player's side, and travels in the command. « Recommencer » of
	# the pause menu replays the same one (the same seed gives the same match).
	end_screen.rematch_requested.connect(func() -> void: execute(MatchCommand.restart(local_player_id, fresh_seed())))
	end_screen.settings_requested.connect(_on_settings_from_end)
	end_screen.menu_requested.connect(func() -> void: execute(MatchCommand.abandon(local_player_id)))
	var devices := get_tree().root.get_node_or_null("InputDevices") as InputDeviceService
	_set_footer(devices.last_device if devices != null else InputDeviceService.Device.KEYBOARD_MOUSE)
	if devices != null:
		devices.device_changed.connect(func(device: int) -> void: _set_footer(device))


# --- Commands ------------------------------------------------------------------------------------------------

## Applies a command of a player (docs/TECH.md 2.7): the only way a match starts, restarts, pauses or stops. Returns false (and
## says why in `command_rejected`) when the command cannot be applied. The command is stamped with the tick of the match
## it reached (when it carries none), and refused when its author is not a player of the match: a START needs a player id, the others
## come from a human of the match being played (or, with none played, from the local player).
func execute(command: MatchCommand) -> bool:
	if command.tick <= 0 and session != null and session.rules != null:
		command.tick = session.rules.elapsed_ticks
	if command.player_id <= 0:
		return _reject("command %d without a player" % command.kind)
	if command.kind != MatchCommand.Kind.START and not _is_player_of_the_match(command.player_id):
		return _reject("player %d takes no part in the match" % command.player_id)
	match command.kind:
		MatchCommand.Kind.START:
			if command.setup == null:
				return _reject("START without a setup")
			var problems := command.setup.validate(catalog)
			if not problems.is_empty():
				return _reject("; ".join(problems))
			_begin_match(command.setup.copy())
			return true
		MatchCommand.Kind.RESTART:
			if last_setup == null:
				return _reject("RESTART with no match played")
			var again := last_setup.copy()
			if command.new_seed >= 0:
				if command.new_seed > MatchSetup.MAX_SEED:
					return _reject("seed %d outside 0..%d" % [command.new_seed, MatchSetup.MAX_SEED])
				again.rng_seed = command.new_seed
			_begin_match(again)
			return true
		MatchCommand.Kind.ABANDON:
			_to_title()
			return true
		MatchCommand.Kind.PAUSE:
			if state != State.PLAYING:
				return false # a late Esc (the match just ended, a screen is up): nothing to pause
			_pause()
			return true
		MatchCommand.Kind.RESUME:
			if state != State.PAUSED:
				return false
			_resume()
			return true
	return _reject("unknown command")


## A seed for a new game, from the clock: it is drawn when the command is made and never replayed, only the command's copy counts.
func fresh_seed() -> int:
	var generator := RandomNumberGenerator.new()
	generator.randomize()
	return generator.randi_range(0, MatchSetup.MAX_SEED)


func _is_player_of_the_match(player_id: int) -> bool:
	if last_setup == null:
		return player_id == local_player_id
	for entry: ArmySetup in last_setup.armies:
		if entry.is_human() and entry.player_id == player_id:
			return true
	return player_id == last_setup.local_player_id


func _reject(reason: String) -> bool:
	push_warning("match command refused: %s" % reason)
	command_rejected.emit(reason)
	return false


# --- Screens -------------------------------------------------------------------------------------------------

func current_screen() -> MenuScreen:
	return _stack.back() if not _stack.is_empty() else null


func _push(screen: MenuScreen) -> void:
	_hide_menu_screens()
	_stack.append(screen)
	screen.open()
	_set_state(_state_of(screen))


## One screen back (B, Esc): never past the title screen.
func back() -> void:
	if state not in [State.MODE, State.SETUP, State.DEBUG] or _stack.size() < 2:
		return
	_hide_menu_screens()
	_stack.pop_back()
	current_screen().open()
	_set_state(_state_of(current_screen()))


func _state_of(screen: MenuScreen) -> State:
	if screen == title_screen:
		return State.TITLE
	if screen == mode_screen:
		return State.MODE
	if screen == setup_screen:
		return State.SETUP
	if screen == debug_screen:
		return State.DEBUG
	return State.LOADING


func _hide_menu_screens() -> void:
	for screen: MenuScreen in [title_screen, mode_screen, setup_screen, debug_screen, loading_screen]:
		screen.close()


func _on_mode_chosen(mode_id: StringName) -> void:
	setup_screen.show_mode(mode_id, last_setup)
	_push(setup_screen)


func _open_debug_scene(path: String) -> void:
	if not real_exit:
		return
	UiScaling.reset(get_window())
	GameMouse.show_cursor()
	get_tree().change_scene_to_file(path)


func quit_game() -> void:
	quit_requested.emit()
	if real_exit:
		get_tree().quit()


func _set_state(new_state: State) -> void:
	state = new_state
	state_changed.emit(new_state)


# --- Loading and starting a match ---------------------------------------------------------------------------------

## Reads the map in the background, then builds the match; the loading screen shows both.
func _begin_match(setup: MatchSetup) -> void:
	await _dispose_session()
	last_setup = setup.copy()
	var map := catalog.map(setup.map_id)
	_token += 1
	pause_screen.close()
	end_screen.close()
	overlay_layer.visible = false
	menu_layer.visible = true
	_backdrop.visible = true
	_hide_menu_screens()
	loading_screen.open()
	loading_screen.begin(map.display_name, setup.rng_seed)
	GameMouse.show_cursor()
	_set_state(State.LOADING)
	_load_path = map.scene_path
	_load_started_msec = Time.get_ticks_msec()
	var error: Error = OK
	if _draining.has(_load_path):
		_draining.erase(_load_path) # its reading is still under way: take it over, one request and one collection
	else:
		error = ResourceLoader.load_threaded_request(_load_path, "PackedScene", true)
	if error != OK:
		_fail("la carte %s ne se charge pas (erreur %d)" % [_load_path, error])
		return
	_loading_phase = 1
	set_process(true)


func _process(_delta: float) -> void:
	_collect_abandoned_maps()
	if _loading_phase != 1:
		_update_processing()
		return
	var progress: Array = []
	var status := ResourceLoader.load_threaded_get_status(_load_path, progress)
	match status:
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			loading_screen.show_progress(0.5 * float(progress[0]) if not progress.is_empty() else 0.0, "Lecture de la carte")
		ResourceLoader.THREAD_LOAD_LOADED:
			_loading_phase = 2
			_make_session(ResourceLoader.load_threaded_get(_load_path) as PackedScene)
		_:
			_fail("la carte %s ne se charge pas" % _load_path)


## A reading the player gave up stays with the loader until someone asks for its result: collect it (and drop it) once it is in.
func _collect_abandoned_maps() -> void:
	for path: String in _draining.duplicate():
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			ResourceLoader.load_threaded_get(path)
		_draining.erase(path)


func _abandon_reading() -> void:
	if _loading_phase == 1 and not _draining.has(_load_path):
		_draining.append(_load_path)
	_loading_phase = 0
	_update_processing()


func _update_processing() -> void:
	set_process(_loading_phase == 1 or not _draining.is_empty())


func _make_session(scene: PackedScene) -> void:
	var token := _token
	var made := MatchSession.new()
	made.name = "Match"
	session = made
	world.add_child(made)
	made.progress_changed.connect(func(fraction: float, text: String) -> void: loading_screen.show_progress(0.5 + 0.5 * fraction, text))
	var ok: bool = await made.build(last_setup, catalog, scene, settings)
	if token != _token or session != made:
		return # given up meanwhile: whoever cancelled frees the session
	if not ok:
		_fail(made.error)
		return
	var minimum: float = loading_min_override if loading_min_override >= 0.0 else settings.loading_min_seconds
	while float(Time.get_ticks_msec() - _load_started_msec) / 1000.0 < minimum:
		await get_tree().process_frame
		if token != _token:
			return
	_enter_play()


func _enter_play() -> void:
	_loading_phase = 0
	_update_processing()
	_hide_menu_screens()
	menu_layer.visible = false
	overlay_layer.visible = false
	get_tree().paused = false
	session.match_ended.connect(_on_match_ended)
	session.pause_requested.connect(func() -> void: execute(MatchCommand.pause(local_player_id)))
	_set_state(State.PLAYING)
	session.start_play()
	match_started.emit(session)


func _fail(reason: String) -> void:
	push_warning("match not started: %s" % reason)
	command_rejected.emit(reason)
	_abandon_reading()
	_token += 1
	if session != null:
		var broken := session
		session = null
		await _release(broken)
	_return_to_settings()
	setup_screen.show_notice("La partie n'a pas pu démarrer : %s." % reason)


func _on_cancel_loading() -> void:
	if state != State.LOADING:
		return
	_token += 1
	_abandon_reading()
	if session != null:
		var cancelled := session
		session = null
		await _release(cancelled)
	_return_to_settings()


## Back to the settings screen (or to the title when the stack is gone), with what was chosen.
func _return_to_settings() -> void:
	_hide_menu_screens()
	menu_layer.visible = true
	_backdrop.visible = true
	overlay_layer.visible = false
	if _stack.size() < 2:
		_stack = [title_screen]
	current_screen().open()
	_set_state(_state_of(current_screen()))


## Frees the running match, whatever stage it is at: nothing of it stays in the tree, the mouse is free, time runs at its own speed.
func _dispose_session() -> void:
	_abandon_reading()
	_token += 1
	get_tree().paused = false
	Engine.time_scale = 1.0
	if session == null:
		return
	var old := session
	session = null
	await _release(old)
	GameMouse.show_cursor()


## Stops a session and frees it. A session that is still building is woken up by its own `build_finished`: it cannot be
## freed from that very emission (Godot locks an object that is emitting), so the free waits one frame. The soldiers'
## ids are free again when this returns, before a new match makes its own.
func _release(old: MatchSession) -> void:
	if old.state == MatchSession.State.BUILDING:
		old.abort()
		await old.build_finished
		await get_tree().process_frame
	if old.get_parent() != null:
		old.get_parent().remove_child(old)
	old.free()


# --- Pause and end ---------------------------------------------------------------------------------------------

func _pause() -> void:
	if state != State.PLAYING or session == null:
		return
	get_tree().paused = true
	session.set_paused(true)
	var mode := catalog.mode(last_setup.mode_id)
	var map := catalog.map(last_setup.map_id)
	pause_screen.describe("%s  ·  %s  ·  graine %d" % [mode.display_name, map.display_name, last_setup.rng_seed])
	overlay_layer.visible = true
	pause_screen.open()
	_set_state(State.PAUSED)


func _resume() -> void:
	if state != State.PAUSED:
		return
	pause_screen.close()
	overlay_layer.visible = false
	get_tree().paused = false
	if session != null:
		session.set_paused(false)
	_set_state(State.PLAYING)


func _on_match_ended(result: MatchResult) -> void:
	if state != State.PLAYING:
		return
	get_tree().paused = true
	session.set_paused(true)
	GameMouse.show_cursor()
	end_screen.show_result(result)
	overlay_layer.visible = true
	end_screen.open()
	_set_state(State.ENDED)
	match_finished.emit(result)


func _on_settings_from_end() -> void:
	await _dispose_session()
	end_screen.close()
	overlay_layer.visible = false
	setup_screen.show_mode(last_setup.mode_id, last_setup)
	_stack = [title_screen, mode_screen, setup_screen]
	_return_to_settings()


func _to_title() -> void:
	await _dispose_session()
	pause_screen.close()
	end_screen.close()
	overlay_layer.visible = false
	_stack = [title_screen]
	_return_to_settings()


# --- Dressing ---------------------------------------------------------------------------------------------------

func _make_backdrop() -> Control:
	var root := Control.new()
	root.name = "Backdrop"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var base := ColorRect.new()
	base.color = Color("0d0b08")
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(base)
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0.20, 0.155, 0.095, 1.0))
	gradient.set_color(1, Color(0.045, 0.036, 0.026, 1.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.3, 0.45)
	texture.fill_to = Vector2(1.1, 1.0)
	texture.width = 512
	texture.height = 288
	var glow := TextureRect.new()
	glow.texture = texture
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(glow)
	return root


func _make_footer() -> Label:
	var label := Label.new()
	label.theme = GameTheme.current()
	label.theme_type_variation = GameTheme.DIM_LABEL
	label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	label.offset_top = -64
	label.offset_bottom = -20
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _set_footer(device: int) -> void:
	if device == InputDeviceService.Device.GAMEPAD:
		_footer.text = "Croix ou stick : choisir   ·   A : valider   ·   B : retour"
	else:
		_footer.text = "Flèches ou souris : choisir   ·   Entrée ou clic : valider   ·   Échap : retour"
