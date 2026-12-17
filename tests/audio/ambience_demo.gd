extends Node3D
## Demo of the ambience (docs/TECH.md 5.12) on battle_01: walk around and listen, or film a scripted tour.
##
## Modes (the `mode` export of the scene, or `-- --mode tour|fight|free` after the scene on the command line; `--clip <name>`
## plays one short shot of the tour, for an audio recording):
##  - free:  you walk (WASD, mouse, shift to run, space to fly up, ctrl to fly down, F1 help). The keys 1 to 7 take you to the
##           plain, the ridge, the ford, the river bank, the forest edge, the forest and the cave. B makes a loud noise at 30 m
##           (birds take off and fall silent), K starts a melee of six duels 30 m ahead, L stops it, O turns the occlusion
##           of the sounds on and off, W / S cycle the wind from calm to storm. A line of text shows what the ambience hears.
##  - tour:  a scripted walk over the field, the ridge, the river and into the forest, with captions. For the video.
##  - fight: the edge of the forest, the birds sing, a melee starts 30 m away and the birds take off, then the melee
##           ends and they come back. For the video. The silence and the return are shortened for the film (see FILM_*).
##
## Film, off screen, nothing played (see tools/render_video.sh):
##   tools/render_video.sh res://tests/audio/ambience_tour.tscn 1680 <dir> ambience_tour 24   (70 s)
##   tools/render_video.sh res://tests/audio/ambience_fight.tscn 1440 <dir> ambience_fight 24 (60 s)
## Audio only, headless on the Dummy audio driver, in real time (an AudioEffectRecord on the Master bus writes the final
## mix: nothing plays on the speakers). The clip is one shot of the tour (plain_calm, plain_wind, ridge_wind, river_walk,
## river_ford, forest_still, forest_walk) or the melee behind the ridge (shadow_on, shadow_off); the fight film is recorded
## whole (60 s) with `-- --mode fight` and no clip:
##   AMBIENCE_RECORD=/path/out.wav godot --headless --audio-driver Dummy --path . res://tests/audio/ambience_tour.tscn -- --clip river_ford

@export var map_scene: PackedScene
@export_enum("free", "tour", "fight", "shadow", "event") var mode: String = "free"
## One shot of the event clips (EVENTS), for the films (the audio clips take it from `-- --clip` instead).
@export var event_clip: String = ""
@export var eye: float = 1.7
@export var walk_speed: float = 4.0
@export var run_speed: float = 14.0

## The calm, the usual wind of the map and a storm: strength and gust strength.
const WIND_CALM := Vector2(0.08, 0.2)
const WIND_MAP := Vector2(0.28, 0.6)
const WIND_STORM := Vector2(0.7, 0.85)
## Film-only: the birds come back 6 + 14 s after the fight (the game: 35 + 110 s), and sing more often.
const FILM_NOISE_HOLD: float = 6.0
const FILM_NOISE_RETURN: float = 14.0
const FILM_BIRD_RATE: float = 34.0

## Places for the keys 1 to 7: [name, x, z, yaw in degrees (0 = looking north, -z)].
const PLACES := [
	["plain", 0.0, 80.0, -90.0],
	["ridge", -120.0, -300.0, 180.0],
	["ford", 270.0, 44.0, -90.0],
	["river bank", 262.0, -120.0, -90.0],
	["forest edge", -255.0, -40.0, 90.0],
	["forest", -380.0, -40.0, 90.0],
	["cave", -110.0, -285.0, 0.0],
]

## The tour: [from x, from z, to x, to z, seconds, caption, wind strength, wind gust]. Looks where it walks (or east when still).
const TOUR := {
	"plain_calm": [0.0, 80.0, 0.0, 80.0, 8.0, "Open field, calm air: a faint wind, no river, no leaves", 0.08, 0.2, 0.0],
	"plain_map": [0.0, 80.0, 0.0, 80.0, 12.0, "Open field, the wind of the map", 0.28, 0.6, 0.0],
	"river_bank": [262.0, -120.0, 262.0, -120.0, 12.0, "On the river bank, 10 m from the water", 0.28, 0.6, -90.0],
	"plain_wind": [0.0, 80.0, 0.0, 80.0, 8.0, "Same place, the wind rises: the body of the wind and the gusts follow it", 0.7, 0.85, 0.0],
	"ridge_wind": [-110.0, -330.0, -120.0, -300.0, 8.0, "On the ridge: the same wind is much stronger on an exposed height", 0.7, 0.85, 180.0],
	"river_walk": [190.0, 52.0, 262.0, 46.0, 14.0, "Walking to the river: it grows with the distance, the ford (white water) comes in", 0.28, 0.6, -90.0],
	"river_ford": [262.0, 46.0, 272.0, 40.0, 8.0, "At the ford: shallow white water, louder and brighter than the deep reach", 0.28, 0.6, -90.0],
	"forest_still": [-340.0, -40.0, -340.0, -40.0, 14.0, "In the forest, standing still: leaves, a little wind, birds", 0.28, 0.6, 90.0],
	"forest_walk": [-205.0, -40.0, -330.0, -40.0, 24.0, "Into the forest: leaves rustle with the trees and the wind, the wind itself drops, birds sing", 0.28, 0.6, 90.0],
}
## Event clips (17/12/2026 review): [listener x, z, yaw in degrees, seconds, wind strength, wind gust, first caption].
## birds_field / birds_forest: the European species alone; ridge_windward / ridge_lee: the same wind on the two faces of a
## ridge; troops: a column marches past the edge of the forest; crows: a fight, then the crows come to the dead (film
## timing: the game waits 75 s); horses_far / horses_near: the line of the first army, calm, then a single duel 194 m away (a little uneasy) or a melee of six duels 60 m away (frightened).
const EVENTS := {
	"birds_field": [0.0, 80.0, 0.0, 30.0, 0.28, 0.6, "Open field: the birds of the fields (lark, yellowhammer, partridge) and of the hedges"],
	"birds_forest": [-255.0, -40.0, 90.0, 30.0, 0.28, 0.6, "Edge of the forest: tits, finch, robin, wren, blackbird, woodpecker, cuckoo, crows"],
	"ridge_windward": [-152.0, -296.0, 110.0, 10.0, 0.7, 0.85, "On the ridge, the face the wind hits (same height as the other side): loud"],
	"ridge_lee": [-112.0, -304.0, 110.0, 10.0, 0.7, 0.85, "40 m further, the sheltered slope of the same ridge (same height, same wind): quieter"],
	"troops": [-255.0, -40.0, 90.0, 50.0, 0.28, 0.6, "Edge of the forest: the birds sing"],
	"crows": [-255.0, -40.0, 90.0, 70.0, 0.28, 0.6, "Edge of the forest, quiet"],
	"horses_far": [-232.0, 95.0, 270.0, 60.0, 0.28, 0.6, "Behind the first army: the line of horses, calm"],
	"horses_near": [-232.0, 95.0, 270.0, 60.0, 0.28, 0.6, "Behind the first army: the line of horses, calm"],
}
## Film timing of the crows (the game: 75 s, one more every 22 s, a call every 5 to 18 s).
const FILM_CARRION_DELAY: float = 8.0
const FILM_CARRION_INTERVAL: float = 5.0
const FILM_CARRION_CALL: Vector2 = Vector2(2.0, 6.0)
const TOUR_ORDER := ["plain_calm", "plain_wind", "ridge_wind", "river_walk", "river_ford", "forest_walk"]
## The same fight seen from the shadow of a relief, and in the clear: [listener x, z, fight x, z].
const SHADOW_PAIR := [-5.15, -329.35, -25.1, -364.64]

var _terrain: Terrain3D
var _director: AmbienceDirector
var _hub: CombatAudio
var _camera := Camera3D.new()
var _label := Label.new()
var _caption := Label.new()
var _pos := Vector3.ZERO
var _yaw: float = 0.0
var _pitch: float = 0.0
var _time: float = 0.0
var _flying: bool = false
var _fight_units: Array[Unit] = []
var _fight_pairs: Array[Dictionary] = []
var _fight_active: bool = false
var _wind_step: int = 1
var _help_shown: bool = true
var _clip: String = ""
var _fight_started_at: float = -1.0
var _fight_ended_at: float = -1.0
var _occlusion_service: SoundOcclusion
var _ready_done: bool = false
var _record: AudioEffectRecord
var _warmed_up: bool = false
var _record_path: String = ""
var _record_seconds: float = 0.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var mode_index := args.find("--mode")
	if mode_index >= 0 and mode_index + 1 < args.size():
		mode = args[mode_index + 1]
	var clip_index := args.find("--clip")
	if clip_index >= 0 and clip_index + 1 < args.size():
		_clip = args[clip_index + 1]
		mode = "shadow" if _clip.begins_with("shadow") else ("event" if EVENTS.has(_clip) else "tour")
	if _clip == "" and event_clip != "":
		_clip = event_clip
		mode = "event"
	CombatResolver.new_game()
	var map := map_scene.instantiate()
	add_child(map)
	_terrain = map.find_children("*", "Terrain3D", true, false).front() as Terrain3D
	_director = map.get_node("Ambience") as AmbienceDirector
	_hub = CombatAudio.of(get_tree())
	_camera.far = 3000.0
	_camera.fov = 72.0
	add_child(_camera)
	_camera.make_current()
	_build_hud()
	if mode != "free":
		# Film timing and fuller choir; the settings of the map file are not touched.
		_director.settings = _director.settings.duplicate() as AmbienceSettings
	if mode == "fight":
		_director.settings.noise_hold = FILM_NOISE_HOLD
		_director.settings.noise_return = FILM_NOISE_RETURN
		_director.settings.bird_calls_per_minute = FILM_BIRD_RATE
	elif mode == "tour" or (mode == "event" and _clip.begins_with("birds")):
		_director.settings.bird_calls_per_minute = FILM_BIRD_RATE
	elif mode == "event" and _clip == "crows":
		_director.settings.carrion_delay = FILM_CARRION_DELAY
		_director.settings.carrion_arrival_interval = FILM_CARRION_INTERVAL
		_director.settings.carrion_call_interval = FILM_CARRION_CALL
		_director.settings.noise_hold = FILM_NOISE_HOLD
		_director.settings.noise_return = FILM_NOISE_RETURN
	elif mode == "event" and _clip.begins_with("horses"):
		# The clip has no army on the field before the fight: the lines sound anyway.
		_director.settings.horse_need_army = false
	elif mode == "event" and _clip == "troops":
		_director.settings.bird_calls_per_minute = FILM_BIRD_RATE
	# The director reads its settings in _ready (already run): rebuild what depends on them.
	_director.noise.settings = _director.settings
	_director.chorus.settings = _director.settings
	_director.places.settings = _director.settings
	_director.occlusion.settings = _director.settings.occlusion
	_director.troops.settings = _director.settings
	_director.troop_memory.settings = _director.settings
	_director.carrion.settings = _director.settings
	if _director.horses != null:
		_director.horses.settings = _director.settings
	_director.field.settings = _director.settings
	_occlusion_service = _director.occlusion
	for i in 4:
		await get_tree().physics_frame
	match mode:
		"free":
			_teleport(0)
		"fight":
			_place(-255.0, -40.0, 90.0)
			_apply_wind(WIND_MAP)
		"shadow":
			_apply_wind(WIND_CALM)
			_hub.occlusion = null if _clip == "shadow_off" else _occlusion_service
		"event":
			var event: Array = EVENTS[_clip]
			_apply_wind(Vector2(float(event[4]), float(event[5])))
			_place(float(event[0]), float(event[1]), float(event[2]))
			_caption.text = String(event[6])
		_:
			pass
	_director.birds_flushed.connect(func(at: Vector3, count: int) -> void: _flushes.append([_time, count, at]))
	_ready_done = true
	_record_path = OS.get_environment("AMBIENCE_RECORD")
	if _record_path != "" and (_clip != "" or mode == "fight"):
		_record = AudioEffectRecord.new()
		AudioServer.add_bus_effect(0, _record)
		_record.set_recording_active(true)
		if mode == "event":
			_record_seconds = float((EVENTS[_clip] as Array)[3])
		else:
			_record_seconds = 60.0 if mode == "fight" else (16.0 if _clip.begins_with("shadow") else float((TOUR[_clip] as Array)[4]))


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_caption.position = Vector2(24.0, 18.0)
	_caption.add_theme_font_size_override("font_size", 26)
	_caption.add_theme_color_override("font_color", Color(1, 1, 1))
	_caption.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_caption.add_theme_constant_override("outline_size", 8)
	layer.add_child(_caption)
	_label.position = Vector2(24.0, get_viewport().get_visible_rect().size.y - 150.0)
	_label.add_theme_font_size_override("font_size", 19)
	_label.add_theme_color_override("font_color", Color(1, 1, 0.85))
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_label.add_theme_constant_override("outline_size", 6)
	layer.add_child(_label)


func _apply_wind(strength_gust: Vector2) -> void:
	var settings := (load("res://game/data/environment/wind_temperate.tres") as WindSettings).duplicate() as WindSettings
	settings.strength = strength_gust.x
	settings.gust_strength = strength_gust.y
	var wind := get_node_or_null("/root/Wind")
	if wind != null:
		wind.call(&"apply", settings)


func _ground(x: float, z: float) -> float:
	var h: float = _terrain.data.get_height(Vector3(x, 0.0, z))
	return 0.0 if is_nan(h) else h


func _place(x: float, z: float, yaw_degrees: float) -> void:
	_pos = Vector3(x, _ground(x, z) + eye, z)
	_yaw = deg_to_rad(yaw_degrees)
	_pitch = -0.05
	_apply_camera()


func _teleport(index: int) -> void:
	var place: Array = PLACES[index]
	_place(float(place[1]), float(place[2]), float(place[3]))
	# The cave is under the hill: the listener goes down into the tunnel.
	if place[0] == "cave":
		_pos.y = _ground(_pos.x, _pos.z) - 2.5
	_flying = false
	_caption.text = "[%d] %s" % [index + 1, place[0]]
	for key: StringName in _director._positions:
		_director._positions[key] = Vector3.ZERO


func _apply_camera() -> void:
	_camera.global_position = _pos
	_camera.rotation = Vector3(_pitch, _yaw, 0.0)


func _process(delta: float) -> void:
	if not _ready_done:
		return
	_time += delta
	if _record != null and _time >= _record_seconds:
		_record.set_recording_active(false)
		var wav := _record.get_recording()
		if wav != null:
			wav.save_to_wav(_record_path)
			print("recorded %s (%.1f s)" % [_record_path, wav.get_length() if wav.has_method("get_length") else _record_seconds])
		_record = null
		var played := 0
		for counters: Dictionary in _hub.stats:
			played += int(counters["played"])
		print("combat sounds played %d, dulled by the relief %d, noises %d, occlusion measures %d (%d combat), bird calls %d" % [
			played, _hub.occluded_count, _director.noise.events.size(), _occlusion_service.measures, _occlusion_service.combat_measures, _director.chorus.calls.size()])
		var times := PackedStringArray()
		for call in _director.chorus.calls:
			times.append("%.0f" % (float(call["time"]) - _director.clock + _time))
		if mode == "event":
			var kinds := {}
			for entry in _director.carrion.log:
				kinds[entry["kind"]] = int(kinds.get(entry["kind"], 0)) + 1
			var horse_kinds := {}
			if _director.horses != null:
				for entry in _director.horses.events:
					horse_kinds[entry["kind"]] = int(horse_kinds.get(entry["kind"], 0)) + 1
			for entry in _director.carrion.log:
				print("  carrion: ", entry)
			print("take-offs [time s, birds, place]: ", _flushes)
			print("carrion log %s | horse events %s | bodies %d, crows now %d" % [kinds, horse_kinds, _director.carrion.body_count(), _director.carrion.bird_count()])
		print("bird calls at (s): ", ", ".join(times), " | fight %.0f s .. %.0f s" % [_fight_started_at, _fight_ended_at])
		_stop_fight()
		_director.chorus.stop_all()
		_hub.stop_all()
		get_tree().quit()
		return
	match mode:
		"free":
			_walk(delta)
		"tour":
			_tour()
		"fight":
			_fight()
		"shadow":
			_shadow()
		"event":
			_event()
	if mode != "free" and not _warmed_up:
		_warmed_up = true
		# The layers of the film are already at their level at the first frame (they would take a few seconds to rise).
		_hub.listener_override = _camera.global_position
		_hub.refresh_listener()
		for i in 80:
			_director.advance(0.1)
		_hub.listener_override = null
		_director.chorus.stop_all()
		_director.chorus.calls.clear()
	_update_fight()
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if mode != "free":
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= (event as InputEventMouseMotion).relative.x * 0.0022
		_pitch = clampf(_pitch - (event as InputEventMouseMotion).relative.y * 0.0022, -1.4, 1.4)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var key := (event as InputEventKey).keycode
		if key >= KEY_1 and key <= KEY_7:
			_teleport(key - KEY_1)
		elif key == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif key == KEY_B:
			_director.make_noise(_pos + _forward() * 30.0, 1.4)
		elif key == KEY_K:
			_start_fight(_pos + _forward_flat() * 30.0)
		elif key == KEY_L:
			_stop_fight()
		elif key == KEY_O:
			_hub.occlusion = null if _hub.occlusion != null else _occlusion_service
		elif key == KEY_F1:
			_help_shown = not _help_shown
		elif key == KEY_V:
			_wind_step = (_wind_step + 1) % 3
			_apply_wind([WIND_CALM, WIND_MAP, WIND_STORM][_wind_step])


func _forward() -> Vector3:
	return Vector3(-sin(_yaw) * cos(_pitch), sin(_pitch), -cos(_yaw) * cos(_pitch))


func _forward_flat() -> Vector3:
	return Vector3(-sin(_yaw), 0.0, -cos(_yaw))


func _walk(delta: float) -> void:
	var move := Vector3.ZERO
	var ahead := _forward_flat()
	var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move += ahead
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move -= ahead
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move += right
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move -= right
	var speed := run_speed if Input.is_key_pressed(KEY_SHIFT) else walk_speed
	_pos += move.normalized() * speed * delta
	if Input.is_key_pressed(KEY_SPACE):
		_flying = true
		_pos.y += speed * delta
	elif Input.is_key_pressed(KEY_CTRL):
		_flying = true
		_pos.y -= speed * delta
	if not _flying:
		var floor_y := _ground(_pos.x, _pos.z) + eye
		# Under a hill (the cave) the listener keeps his depth below the surface.
		_pos.y = lerpf(_pos.y, floor_y, 0.25) if _pos.y > _ground(_pos.x, _pos.z) - 1.0 else _pos.y
	_apply_camera()


# --- The tour --------------------------------------------------------------------------------------------

func _tour_names() -> Array:
	return [_clip] if _clip != "" else TOUR_ORDER


func _tour() -> void:
	var t := _time
	for name: String in _tour_names():
		var shot: Array = TOUR[name]
		var duration := float(shot[4])
		if t > duration:
			t -= duration
			continue
		var along := t / duration
		var from := Vector2(float(shot[0]), float(shot[1]))
		var to := Vector2(float(shot[2]), float(shot[3]))
		var here := from.lerp(to, along)
		var yaw := float(shot[8])
		if from.distance_to(to) > 1.0:
			var heading := (to - from).normalized()
			yaw = rad_to_deg(atan2(-heading.x, -heading.y))
		if _shot_name != name:
			_shot_name = name
			_apply_wind(Vector2(float(shot[6]), float(shot[7])))
			_caption.text = String(shot[5])
			for key: StringName in _director._positions:
				_director._positions[key] = Vector3.ZERO
		_place(here.x, here.y, yaw)
		return
	_caption.text = ""
	_place(_pos.x, _pos.z, rad_to_deg(_yaw))


var _shot_name: String = ""


## A melee 70 m away behind a shoulder of the ridge, heard from the shadow (occlusion on) or as if in the clear (off).
func _shadow() -> void:
	var dx: float = SHADOW_PAIR[2] - SHADOW_PAIR[0]
	var dz: float = SHADOW_PAIR[3] - SHADOW_PAIR[1]
	_place(SHADOW_PAIR[0], SHADOW_PAIR[1], rad_to_deg(atan2(-dx, -dz)))
	_caption.text = "A melee behind the ridge, %s" % ("sound hidden by the relief (occlusion on)" if _clip == "shadow_on" else "occlusion OFF (as before)")
	if _time >= 1.0 and not _fight_active and _fight_started_at < 0.0:
		var at := Vector3(SHADOW_PAIR[2], _ground(SHADOW_PAIR[2], SHADOW_PAIR[3]), SHADOW_PAIR[3])
		_start_fight(at)


# --- The event clips ------------------------------------------------------------------------------------------

var _flushes: Array = []
var _event_step_carry: float = 0.0
var _event_bodies: bool = false


func _event() -> void:
	var event: Array = EVENTS[_clip]
	var t := _time
	match _clip:
		"troops":
			if t < 15.0:
				_caption.text = "Edge of the forest: the birds sing"
			elif t < 36.0:
				_caption.text = "A column of 60 men marches past, 15 m away: the birds near it fall silent and take off"
				# The march: 60 men over a 12 m front, 1.8 steps a second each, from the north to the south at 4 m/s.
				var centre := Vector3(-240.0, 0.0, -90.0 + (t - 15.0) * 4.0)
				_event_step_carry += 60.0 * 1.8 * get_process_delta_time()
				while _event_step_carry >= 1.0:
					_event_step_carry -= 1.0
					var k := randi() % 60
					var at := centre + Vector3(sin(float(k) * 2.4) * 6.0, 0.0, cos(float(k) * 1.7) * 6.0)
					at.y = _ground(at.x, at.z)
					_hub.report_step(at, false, false)
			else:
				_caption.text = "The column has gone: the birds come back (a short memory: 6 s then 45 s)"
		"crows":
			if t < 3.0:
				_caption.text = "Edge of the forest, quiet"
			elif t < 13.0:
				_caption.text = "A melee 27 m away: the birds fall silent"
				if t >= 3.0 and not _fight_active and _fight_started_at < 0.0:
					_start_fight(Vector3(-228.0, 0.0, -40.0))
			else:
				if _fight_active:
					_stop_fight()
				if not _event_bodies:
					_event_bodies = true
					# The dead stay where they fell (the demo's duellists are freed with the fight).
					for i in 12:
						var at := Vector3(-228.0 + float(i % 4) * 2.0, 0.0, -44.0 + float(i / 4) * 2.0)
						at.y = _ground(at.x, at.z)
						_hub.report_body(9000 + i, at, true)
				_caption.text = "The fight is over, 12 dead on the ground: crows arrive one by one and call (film timing: the game waits 75 s)"
		"horses_far":
			if t < 10.0:
				_caption.text = "Behind the first army, 18 m from the line of 14 horses: calm (breath, a hoof, a harness)"
			elif t < 45.0:
				_caption.text = "One duel 194 m away: the line is only a little uneasy"
				if not _fight_active and _fight_started_at < 0.0:
					_start_fight(Vector3(-38.0, 0.0, 95.0), 1)
			else:
				if _fight_active:
					_stop_fight()
				_caption.text = "The duel is over: the horses settle (70 s in the game)"
		"horses_near":
			if t < 10.0:
				_caption.text = "Behind the first army, 18 m from the line of 14 horses: calm (breath, a hoof, a harness)"
			elif t < 45.0:
				_caption.text = "A melee of six duels 60 m away: the line is frightened (neighs, stamping, much more often)"
				if not _fight_active and _fight_started_at < 0.0:
					_start_fight(Vector3(-172.0, 0.0, 95.0), 6)
			else:
				if _fight_active:
					_stop_fight()
				_caption.text = "The fight is over: the horses calm down again (70 s in the game)"
		"ridge_windward", "ridge_lee":
			_caption.text = String(event[6])
		_:
			pass


# --- The melee -------------------------------------------------------------------------------------------

## The fight film: the birds sing, then a melee starts 30 m ahead and later ends.
func _fight() -> void:
	_place(-255.0, -40.0, 90.0 + 25.0 * sin(_time * 0.05))
	var t := _time
	if t < 14.0:
		_caption.text = "Forest edge: the birds sing"
	elif t < 24.0:
		_caption.text = "A melee starts 30 m away: the birds take off and fall silent"
	elif t < 31.0:
		_caption.text = "The fight is over: silence"
	else:
		_caption.text = "A long calm (shortened for the film): the birds come back"
	if t >= 14.0 and not _fight_active and _fight_started_at < 0.0:
		_start_fight(Vector3(-228.0, 0.0, -40.0))
	if t >= 24.0 and _fight_active:
		_stop_fight()


func _start_fight(centre: Vector3, duels: int = 6) -> void:
	_stop_fight()
	_fight_active = true
	_fight_started_at = _time
	for i in duels:
		var offset := Vector3(float(i % 3) * 5.0 - 5.0, 0.0, float(i / 3) * 6.0 - 3.0)
		var pair := {"units": [], "controllers": [], "at": [], "dead": 0}
		for side in 2:
			var controller := DuelAIController.new()
			controller.difficulty = load("res://game/data/ai/duel_ai_%s.tres" % ["hard", "normal"][(side + i) % 2]) as DuelAIDifficulty
			controller.rng_seed = 777 + i * 2 + side
			var at := centre + offset + Vector3(0.0, 0.0, 1.7 if side == 0 else -1.7)
			at.y = _ground(at.x, at.z) + 0.05
			var stats := UnitStats.new()
			stats.max_health = 100.0
			var unit := UnitSpawner.spawn(self, at, 0.0 if side == 0 else PI, 500 + i * 2 + side, side, controller, 0, true, stats)
			pair["units"].append(unit)
			pair["controllers"].append(controller)
			pair["at"].append(at)
			_fight_units.append(unit)
		for side in 2:
			(pair["controllers"][side] as DuelAIController).set_target(pair["units"][1 - side])
		_fight_pairs.append(pair)


func _stop_fight() -> void:
	if not _fight_active:
		return
	_fight_active = false
	_fight_ended_at = _time
	for unit in _fight_units:
		if is_instance_valid(unit):
			unit.queue_free()
	_fight_units.clear()
	_fight_pairs.clear()


func _update_fight() -> void:
	for pair in _fight_pairs:
		var units: Array = pair["units"]
		if (units[0] as Unit).is_dead or (units[1] as Unit).is_dead:
			pair["dead"] += 1
			if int(pair["dead"]) >= 90:
				pair["dead"] = 0
				for side in 2:
					(units[side] as Unit).respawn(Transform3D(Basis(Vector3.UP, 0.0 if side == 0 else PI), pair["at"][side]))
				for side in 2:
					(pair["controllers"][side] as DuelAIController).reseed(int(_time * 100.0) + side)


func _update_hud() -> void:
	if _director == null or _director.state.is_empty():
		return
	var s := _director.state
	var lines: Array[String] = []
	lines.append("wind force %.2f (at the ear %.2f)  gust %.2f  exposure %+.2f | forest %.2f  canopy %.2f | river %s | fight %.2f | occlusion %s" % [
		s["force"], s["wind_ear"], s["gust"], s["exposure"], s["forest"], s["canopy"],
		"%.0f m" % s["river_distance"] if is_finite(s["river_distance"]) else "-", s["battle"], "on" if _hub.occlusion != null else "OFF"])
	var weights := _director.places.weights
	lines.append("place: open %.2f forest %.2f river %.2f cave %.2f | birds singing %d (calls %d) | disturbance here %.2f" % [
		weights[&"open"], weights[&"forest"], weights[&"river"], weights[&"cave"], _director.chorus.playing_count(), _director.chorus.calls.size(),
		_director.noise.disturbance(_pos, _director.clock)])
	var layers := ""
	for name in _director.layer_names():
		var l := _director.layer(name)
		if l.current_db > AmbienceLayer.SILENT_DB:
			layers += "%s %.0f dB  " % [name, l.current_db]
	lines.append("layers: " + (layers if layers != "" else "(silent)"))
	if mode == "event":
		var horses := ""
		if _director.horses != null:
			for line in _director.horses.lines:
				horses += "army %d %.2f  " % [line.data.army_id, line.agitation]
		lines.append("horses agitation (0 calm .. 1): %s| crows on the dead: %d (%d bodies) | troop clusters: %d | wind from the ridge face: %+.2f" % [
			horses if horses != "" else "-", _director.carrion.bird_count(), _director.carrion.body_count(), _director.troops.clusters(_director.clock).size(), s["windward"]])
	if mode == "free" and _help_shown:
		lines.append("WASD walk, shift run, space/ctrl fly, mouse look (click), 1-7 places, B noise, K melee, L stop, O occlusion, V wind, F1 this text")
	_label.text = "\n".join(lines)
