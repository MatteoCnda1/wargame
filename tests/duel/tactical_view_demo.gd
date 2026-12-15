extends Node3D
## Demo of the tactical view (docs/TECH.md 5.8) on battle_01: a melee of AI duels, the player's soldier next to it with the unit
## camera, and the view one key away.
## Playable (a window of your own, never on the shared screen):
##   godot --path . res://tests/duel/tactical_view_demo.tscn
##   Tab (Back on a gamepad): up and down. In the view: WASD / left stick pan, mouse edge or right stick cursor, wheel or triggers
##   zoom, Q / E or RB + right stick turn, Home / End tilt, left click or A designates a point or a unit.
## Films (scripted pilot, a fixed clock, no device):
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/tactical_view_demo_film.tscn <dir> 510 30
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/tactical_view_demo_graze.tscn <dir> 300 30
## The film scenes set `pilot` ("film" or "graze"): a timeline gives the view the input a player would, frame by frame.

@export var map_scene: PackedScene
## Centre of the melee on the map's plane (x, z).
@export var field_centre := Vector2(-20.0, 80.0)
@export var duel_columns: int = 6
@export var duel_rows: int = 2
@export var duel_spacing := Vector2(5.2, 6.4)
@export var duel_gap: float = 1.7
## "" = playable, "film" = the view goes up, moves, designates and comes down, "graze" = a low view over the relief.
@export var pilot: String = ""
@export var rng_seed: int = 31

var view: TacticalView
var rig: UnitCameraRig
var player: Unit
var _terrain: Terrain3D
var _centre := Vector3.ZERO
var _duels: Array[Dictionary] = []
var _clock: float = 0.0
var _ticks: int = 0
var _target: Unit
var _pilot_events: Dictionary = {}
var _caption: Label


func _ready() -> void:
	CombatResolver.new_game()
	var map := map_scene.instantiate()
	add_child(map)
	_terrain = map.find_children("*", "Terrain3D", true, false).front() as Terrain3D
	_centre = _ground(Vector3(field_centre.x, 0.0, field_centre.y))
	_spawn_duels()
	_spawn_player()
	var layer := CanvasLayer.new()
	layer.layer = 3
	add_child(layer)
	_caption = Label.new()
	_caption.position = Vector2(24.0, 18.0)
	_caption.add_theme_font_size_override("font_size", 28)
	_caption.add_theme_color_override("font_outline_color", Color.BLACK)
	_caption.add_theme_constant_override("outline_size", 8)
	_caption.text = "Tab : vue tactique   (Select/Back sur manette)" if pilot.is_empty() else ""
	layer.add_child(_caption)
	view = TacticalView.new()
	view.name = "TacticalView"
	view.rig = rig
	view.player_unit = player
	view.terrain = _terrain
	view.solo = true # one human player: the slow motion preference applies
	view.hidden_layers = [layer]
	if not pilot.is_empty():
		view.live_input = false
		view.log_commands = true
	add_child(view)
	if not pilot.is_empty():
		view.set_process(false)
		view.device = InputDeviceService.Device.GAMEPAD # the film shows the cursor of the gamepad, drawn by the view
	rig.camera.make_current()


func _physics_process(_delta: float) -> void:
	_ticks += 1
	for i: int in _duels.size():
		var duel: Dictionary = _duels[i]
		var units: Array = duel["units"]
		if not ((units[0] as Unit).is_dead or (units[1] as Unit).is_dead):
			continue
		duel["dead_ticks"] += 1
		if duel["dead_ticks"] < 150:
			continue
		duel["dead_ticks"] = 0
		duel["round"] += 1
		for side: int in 2:
			(units[side] as Unit).respawn(Transform3D(Basis(Vector3.UP, 0.0 if side == 0 else PI), duel["at"][side]))
			(duel["controllers"][side] as DuelAIController).reseed(rng_seed * 1000 + i * 2 + side + int(duel["round"]) * 100003)


func _process(delta: float) -> void:
	if pilot.is_empty():
		return
	_clock += delta
	var input := TacticalViewInput.new()
	match pilot:
		"film":
			_film(input, delta)
		"graze":
			_graze(input, delta)
	if view.state != TacticalView.State.OFF:
		view.advance(delta, input)


func _once(key: String, condition: bool) -> bool:
	if condition and not _pilot_events.has(key):
		_pilot_events[key] = true
		return true
	return false


## The player's whole trip, as a timeline of seconds.
func _film(input: TacticalViewInput, _delta: float) -> void:
	var t := _clock
	if _once("enter", t >= 1.5):
		view.enter()
	if _once("caption1", t >= 2.5):
		_caption.text = ""
	if view.state != TacticalView.State.ACTIVE:
		return
	if t >= 3.0 and t < 4.5:
		input.pan = Vector2(0.0, 0.22) # toward the melee, gently (the pan speed follows the height)
		input.rotate = 0.3
	elif t >= 4.5 and t < 6.5:
		input.zoom_axis = 0.4 if t < 5.7 else 0.0
		input.tilt = -0.35
	elif t >= 6.5 and t < 11.0:
		# The cursor goes to a soldier of the enemy army, then clicks on him.
		if _target == null or _target.is_dead:
			_target = _nearest_enemy()
		if _target != null:
			var aim := _pixel(_target.global_position + Vector3(0.0, 0.9, 0.0))
			var share := clampf((t - 6.5) / 3.0, 0.0, 1.0)
			view.cursor.place(view.cursor.position.lerp(aim, 0.1 + 0.85 * share * share))
		if _once("click_unit", t >= 10.0):
			input.click = true
	elif t >= 11.0 and t < 14.0:
		var ground := view.camera_rig.focus + view.camera_rig.right() * 5.0 - view.camera_rig.forward() * 3.0
		var aim := _pixel(ground)
		var share := clampf((t - 11.0) / 1.5, 0.0, 1.0)
		view.cursor.place(view.cursor.position.lerp(aim, 0.1 + 0.8 * share))
		if _once("click_point", t >= 12.8):
			input.click = true
	elif t >= 14.0 and t < 15.5:
		input.zoom_axis = -0.6
		input.rotate = -0.3
	if _once("leave", t >= 16.0):
		view.leave()


## A low, grazing view over the relief: the camera turns round the melee at the smallest angle the view allows.
func _graze(input: TacticalViewInput, _delta: float) -> void:
	var t := _clock
	if _once("enter", t >= 0.5):
		view.enter()
	if view.state != TacticalView.State.ACTIVE:
		return
	if _once("low", t >= 1.6):
		view.camera_rig.place(_centre + Vector3(0.0, 0.0, 10.0), 0.9, deg_to_rad(view.settings.pitch_min_degrees), 26.0)
	if t >= 1.6:
		input.rotate = 0.22
		input.pan = Vector2(0.25, 0.0)
	if t >= 5.0:
		input.zoom_axis = -0.35
		input.tilt = -0.12


func _pixel(world: Vector3) -> Vector2:
	var p := TacticalProjection.project(view.camera_rig.pose(), view.settings.fov, view.cursor.viewport_size, world)
	return Vector2(p.x, p.y) if not is_nan(p.x) else view.cursor.viewport_size * 0.5


## The living foe nearest to where the view looks.
func _nearest_enemy() -> Unit:
	var best: Unit
	var best_d := INF
	for duel: Dictionary in _duels:
		for unit: Unit in duel["units"]:
			if unit.army_id != player.army_id and not unit.is_dead:
				var d := unit.global_position.distance_squared_to(view.camera_rig.focus)
				if d < best_d:
					best = unit
					best_d = d
	return best


func _spawn_player() -> void:
	var controller := PlayerController.new()
	controller.capture_mouse = pilot.is_empty()
	var at := _ground(_centre + Vector3(-9.0, 0.0, 13.0))
	var stats := UnitStats.new()
	stats.max_health = 100.0
	player = UnitSpawner.spawn(self, at, 0.0, 1, 0, controller, 1, true, stats)
	rig = UnitCameraRig.new()
	rig.target = player
	add_child(rig)


func _spawn_duels() -> void:
	var count := duel_columns * duel_rows
	for i: int in count:
		var column := i % duel_columns
		var row := i / duel_columns
		var offset := Vector3((float(column) - float(duel_columns - 1) * 0.5) * duel_spacing.x, 0.0, (float(row) - float(duel_rows - 1) * 0.5) * duel_spacing.y)
		var duel := {"units": [], "controllers": [], "at": [], "dead_ticks": 0, "round": 0}
		for side: int in 2:
			var controller := DuelAIController.new()
			controller.difficulty = load("res://game/data/ai/duel_ai_%s.tres" % ["hard", "normal"][(side + i) % 2]) as DuelAIDifficulty
			controller.rng_seed = rng_seed * 1000 + i * 2 + side
			var at := _ground(_centre + offset + Vector3(0.0, 0.0, duel_gap if side == 0 else -duel_gap))
			var stats := UnitStats.new()
			stats.max_health = 100.0
			var unit := UnitSpawner.spawn(self, at, 0.0 if side == 0 else PI, 10 + i * 2 + side, side, controller, 0, true, stats)
			duel["units"].append(unit)
			duel["controllers"].append(controller)
			duel["at"].append(at)
		for side: int in 2:
			(duel["controllers"][side] as DuelAIController).set_target(duel["units"][1 - side])
		_duels.append(duel)


func _ground(at: Vector3) -> Vector3:
	var height := TerrainSurface.height_at(_terrain, at.x, at.z) if _terrain != null else 0.0
	return Vector3(at.x, (0.0 if is_nan(height) else height) + 0.05, at.z)
