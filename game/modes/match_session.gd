class_name MatchSession
extends Node
## One match, from the armies on the field to the result (docs/TECH.md 5.14). It is the "match layer": it builds the map and
## the soldiers from a `MatchSetup`, gives the human his soldier, his camera, his HUD and the tactical view, hands him
## another soldier when his falls (GDD 3), and tells when the match is over. It does not change `Unit` nor the combat
## resolver: it only uses their public interface (the spawner, `set_controller`, the signals).
##
## Order of a match: `build` (async: map, soldiers made a few per frame while the loading screen shows the bar; the soldiers do not
## tick yet) -> `start_play` (the global tick restarts from zero, the soldiers wake up, the mouse is captured) -> `match_ended`.
## Everything the soldiers draw at random comes from the seed of the setup (`MatchPlan`), so the same setup plays the same.

signal progress_changed(fraction: float, text: String)
signal built
## `build` is over (it succeeded, failed or was aborted): the session may be freed.
signal build_finished
signal player_unit_changed(unit: Unit)
## The match is over and its end delay has passed: show the result.
signal match_ended(result: MatchResult)
## The player asked for the pause menu (Esc or the Menu button of the gamepad) while playing.
signal pause_requested

enum State { NEW, BUILDING, READY, PLAYING, ENDED }

var state: State = State.NEW
var setup: MatchSetup
var catalog: MatchCatalog
var mode: ModeData
var map_data: MapData
var settings: MenuSettings
var map_root: Node3D
var terrain: Terrain3D
var units_root: Node3D
var soldiers: Array[Unit] = []
var plan: Array[PlannedSoldier] = []
var rules: MatchRules
## The soldier the human plays now (null when nobody plays).
var local_unit: Unit
var player_controller: PlayerController
var rig: UnitCameraRig
var tactical: TacticalView
var hud: MatchHud
var ranged_hud: RangedHud
var spectator: Camera3D
## Why a match could not be started (`build` stopped).
var error: String = ""

var _result: MatchResult
var _end_wait: int = -1
var _takeover_wait: int = -1
var _spectator_angle: float = 0.0
var _wrote_time_scale: bool = false
var _aborted: bool = false


## Makes the match from `map_scene` (already loaded: the loading screen did it in the background). Awaits frames; emits
## `progress_changed` as it goes and `built` at the end. A setup that does not validate stops here with `error`.
func build(match_setup: MatchSetup, match_catalog: MatchCatalog, map_scene: PackedScene, menu_settings: MenuSettings = null) -> bool:
	var ok: bool = await _build(match_setup, match_catalog, map_scene, menu_settings)
	build_finished.emit()
	return ok


## Stops a `build` under way at its next frame (the player gave up loading). The session is then freed by its owner once
## `build_finished` is emitted.
func abort() -> void:
	_aborted = true


func _build(match_setup: MatchSetup, match_catalog: MatchCatalog, map_scene: PackedScene, menu_settings: MenuSettings) -> bool:
	setup = match_setup
	catalog = match_catalog
	settings = menu_settings if menu_settings != null else MenuSettings.current()
	var problems := setup.validate(catalog)
	if not problems.is_empty():
		error = "; ".join(problems)
		return false
	mode = catalog.mode(setup.mode_id)
	map_data = catalog.map(setup.map_id)
	state = State.BUILDING
	CombatResolver.new_game() # a match is a new game: the global tick starts from zero again
	progress_changed.emit(0.0, "Mise en place du terrain")
	map_root = map_scene.instantiate() as Node3D
	add_child(map_root)
	for found: Node in map_root.find_children("*", "Terrain3D", true, false):
		terrain = found as Terrain3D
		break
	units_root = Node3D.new()
	units_root.name = "Units"
	# Nobody ticks while the armies are still being made: the first tick comes with start_play, for every soldier at once.
	units_root.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(units_root)
	rules = MatchRules.new()
	rules.name = "Rules"
	add_child(rules)
	rules.set_physics_process(false)
	plan = MatchPlan.build(setup, catalog)
	var difficulty := catalog.difficulty(setup.difficulty_id)
	player_controller = PlayerController.new()
	player_controller.name = "PlayerController"
	player_controller.capture_mouse = false # no mouse capture until the match starts: the loading screen is a menu
	var batch: int = maxi(settings.spawn_batch, 1)
	for i: int in plan.size():
		_spawn(plan[i], difficulty)
		if (i + 1) % batch == 0 or i == plan.size() - 1:
			progress_changed.emit(0.1 + 0.8 * float(i + 1) / float(plan.size()), "Les armées prennent position")
			await get_tree().process_frame
			if _aborted:
				return false
	rules.begin(setup, mode, soldiers)
	rules.match_ended.connect(_on_rules_ended)
	rules.soldier_died.connect(_on_soldier_died)
	_make_view()
	# The terrain needs a few physics frames to have its collision under the first soldiers.
	progress_changed.emit(0.92, "Dernières vérifications")
	for i: int in settings.map_settle_frames:
		await get_tree().physics_frame
		if _aborted:
			return false
	progress_changed.emit(1.0, "Prêt")
	state = State.READY
	built.emit()
	return true


## The first tick: the soldiers wake up, the global tick restarts, the mouse goes to the game when a human plays.
func start_play() -> void:
	if state != State.READY:
		return
	CombatResolver.new_game()
	units_root.process_mode = Node.PROCESS_MODE_INHERIT
	rules.set_physics_process(true)
	state = State.PLAYING
	if local_unit != null:
		player_controller.capture_mouse = true
		GameMouse.capture()


## The match, stopped (the pause menu): a held button must not carry over, and the mouse is free.
func set_paused(paused: bool) -> void:
	if player_controller != null:
		player_controller.menu_open = paused
	if paused:
		GameMouse.show_cursor()
	elif state == State.PLAYING:
		_take_mouse_back()


## The mouse as the match wants it: captured for the soldier, confined while the tactical view is up.
func _take_mouse_back() -> void:
	if local_unit == null:
		return
	if tactical != null and tactical.state != TacticalView.State.OFF:
		GameMouse.confine(tactical.device == InputDeviceService.Device.GAMEPAD)
	else:
		GameMouse.capture()


func _unhandled_input(event: InputEvent) -> void:
	if state == State.PLAYING and event.is_action_pressed(&"pause_menu") and not event.is_echo():
		pause_requested.emit()
		get_viewport().set_input_as_handled()


func _physics_process(_delta: float) -> void:
	if state == State.PLAYING and _takeover_wait > 0:
		_takeover_wait -= 1
		if _takeover_wait == 0:
			_take_over()
	if state == State.PLAYING and _end_wait > 0:
		_end_wait -= 1
		if _end_wait == 0:
			_publish_result()


func _process(delta: float) -> void:
	if spectator != null and map_data != null:
		_spectator_angle += delta * 0.08
		var centre := Vector3(map_data.field_centre.x, _ground_y(map_data.field_centre) + 2.0, map_data.field_centre.y)
		var radius: float = maxf(map_data.start_distance * 1.6, 40.0)
		spectator.look_at_from_position(centre + Vector3(sin(_spectator_angle) * radius, radius * 0.45, cos(_spectator_angle) * radius), centre)


func _exit_tree() -> void:
	if _wrote_time_scale or Engine.time_scale != 1.0:
		Engine.time_scale = 1.0
	if state == State.PLAYING or state == State.ENDED:
		GameMouse.show_cursor()


## True while a soldier is played by the human.
func has_player() -> bool:
	return local_unit != null and is_instance_valid(local_unit)


## Every soldier of an army (living or dead).
func army_units(army_id: int) -> Array[Unit]:
	var found: Array[Unit] = []
	for unit: Unit in soldiers:
		if is_instance_valid(unit) and unit.army_id == army_id:
			found.append(unit)
	return found


## The height of the ground under (x, z): the terrain's, or the flat floor of the map.
func _ground_y(at: Vector2) -> float:
	if terrain != null and terrain.data != null:
		var height: float = terrain.data.get_height(Vector3(at.x, 0.0, at.y))
		if not is_nan(height):
			return height
	return 0.0 if is_nan(map_data.flat_ground_y) else map_data.flat_ground_y


func _spawn(planned: PlannedSoldier, difficulty: DifficultyData) -> void:
	var at := Vector3(planned.position.x, _ground_y(planned.position) + 0.05, planned.position.y)
	var role := planned.role
	var controller: UnitController = player_controller if planned.is_player else _make_controller(planned, difficulty)
	var unit := UnitSpawner.spawn(units_root, at, planned.yaw, planned.unit_id, planned.army_id, controller, planned.player_id, true, role.stats)
	unit.equipment.armor = role.armor
	if role.weapon_slot != Unit.WeaponSlot.SWORD:
		unit.equipment.slot = role.weapon_slot
		unit.ranged.reset()
		unit.ranged.set_nocked(true) # the first arrow is already on the string
		unit.solid.reset()
	soldiers.append(unit)
	if planned.is_player:
		local_unit = unit


func _make_controller(planned: PlannedSoldier, difficulty: DifficultyData) -> UnitController:
	var role := planned.role
	if role.controller_kind == "dummy":
		return DummyController.new()
	if role.weapon_slot == Unit.WeaponSlot.SWORD:
		var duel := DuelAIController.new()
		duel.difficulty = difficulty.duel_ai
		duel.rng_seed = planned.ai_seed
		return duel
	var shooter := RangedAIController.new()
	shooter.difficulty = difficulty.ranged_ai
	shooter.rng_seed = planned.ai_seed
	shooter.ranged_slot = role.weapon_slot
	return shooter


## The camera, the HUD and the tactical view of the human; a slow orbiting camera when only the AI plays.
func _make_view() -> void:
	if not has_player():
		spectator = Camera3D.new()
		spectator.name = "SpectatorCamera"
		spectator.far = 3000.0
		add_child(spectator)
		spectator.current = true
		return
	rig = UnitCameraRig.new()
	rig.name = "CameraRig"
	rig.target = local_unit
	add_child(rig)
	rig.camera.current = true
	hud = MatchHud.new()
	hud.name = "Hud"
	add_child(hud)
	hud.setup(setup, catalog, rules)
	hud.bind(local_unit)
	ranged_hud = RangedHud.new()
	ranged_hud.name = "RangedHud"
	add_child(ranged_hud)
	ranged_hud.bind(local_unit)
	tactical = TacticalView.new()
	tactical.name = "TacticalView"
	tactical.rig = rig
	tactical.player_unit = local_unit
	tactical.terrain = terrain
	tactical.player_id = setup.local_player_id
	tactical.solo = _human_count() == 1
	tactical.flat_ground_y = map_data.flat_ground_y
	tactical.hidden_layers = [hud]
	tactical.log_commands = false
	add_child(tactical)
	rig.camera.make_current()


func _human_count() -> int:
	var humans: int = 0
	for entry: ArmySetup in setup.armies:
		if entry.is_human():
			humans += 1
	return humans


func _on_soldier_died(unit: Unit, _killer_army_id: int) -> void:
	if unit == local_unit and mode.takeover_on_death and state == State.PLAYING:
		_takeover_wait = maxi(ceili(settings.takeover_delay_seconds * Unit.TICK_RATE), 1)


## GDD 3: the player takes the nearest living soldier of his army. None left: the rules end the match.
func _take_over() -> void:
	if not has_player() or rules.ended:
		return
	var local := setup.local_army()
	if local == null:
		return
	var best: Unit = null
	var best_distance: float = INF
	for unit: Unit in soldiers:
		if not is_instance_valid(unit) or unit.is_dead or unit.army_id != local.army_id or unit == local_unit:
			continue
		var distance := unit.global_position.distance_squared_to(local_unit.global_position)
		if distance < best_distance or (is_equal_approx(distance, best_distance) and best != null and unit.unit_id < best.unit_id):
			best = unit
			best_distance = distance
	if best == null:
		return
	assign_player(best)
	rules.note_takeover()
	if hud != null:
		hud.show_message("Votre soldat est tombé : vous reprenez un autre de votre armée.", settings.message_seconds)


## The human plays `unit` from now on: its controller, camera, HUD and tactical view follow.
func assign_player(unit: Unit) -> void:
	var previous := unit.set_controller(player_controller)
	if previous != null:
		previous.queue_free() # the AI that played this soldier
	unit.player_id = setup.local_player_id
	local_unit = unit
	if rig != null:
		rig.set_target(unit)
	if hud != null:
		hud.bind(unit)
	if ranged_hud != null:
		ranged_hud.bind(unit)
	if tactical != null:
		tactical.player_unit = unit
	player_unit_changed.emit(unit)


func _on_rules_ended(result: MatchResult) -> void:
	_result = result
	_takeover_wait = -1
	var ticks: int = ceili(settings.end_delay_seconds * Unit.TICK_RATE)
	if ticks <= 0:
		_publish_result()
	else:
		_end_wait = ticks # the soldiers go on until the end screen: the last blow is seen to its end


func _publish_result() -> void:
	_end_wait = -1
	state = State.ENDED
	match_ended.emit(_result)


## The result of the match once it is over (null before).
func result() -> MatchResult:
	return _result
