extends SceneTree
## Micro-bench of the combat sounds with 150 units (not a blocking test).
##   godot --headless --path . --script res://tests/bench/audio_bench.gd -- mannequin
## For walking and fighting, 150 mannequins (the argument names the kind, and only `mannequin` has sound; the output repeats it) run twice: with their UnitAudio and without. The
## difference of Unit.simulate_tick is the cost of all the sound handlers and hub requests, per
## 60 Hz tick. Headless, Dummy audio driver: nothing is audible, and the mixing thread is not
## measured (it runs on the audio thread, and the voice caps bound it: see CombatAudio).

const UNIT_COUNT: int = 150
const WARMUP_TICKS: int = 60
const MEASURED_TICKS: int = 300

var _root: Node3D
var _scene: PackedScene


func _initialize() -> void:
	await process_frame
	_scene = BenchUnitKind.scene_from_args(OS.get_cmdline_user_args())
	if _scene == null:
		quit(2)
		return
	if _scene != UnitSpawner.UNIT_SCENE:
		# The greybox unit has no UnitAudio node: the "with sound" run would measure nothing.
		push_error("The audio bench needs `mannequin`: the greybox unit has no UnitAudio node")
		quit(2)
		return
	var hub := CombatAudio.of(self)
	await process_frame
	# MIN_VOICE_AGE=0 shows what the pool did before the protection of young voices (default: the budget's).
	if OS.get_environment("MIN_VOICE_AGE") != "":
		hub.budget.min_voice_age = float(OS.get_environment("MIN_VOICE_AGE"))
	print("Audio bench: %d %s units, %d measured ticks per run, audio driver %s" % [UNIT_COUNT, BenchUnitKind.name_of(_scene), MEASURED_TICKS, AudioServer.get_driver_name() if AudioServer.has_method("get_driver_name") else "?"])
	for scenario: String in ["walking", "fighting"]:
		var without: Dictionary = await _run(scenario, false, hub)
		var with: Dictionary = await _run(scenario, true, hub)
		var overhead: float = with["tick_ms"] - without["tick_ms"]
		print("  %-9s simulate_tick %.3f ms without sound, %.3f ms with (+%.3f ms per tick) | handlers alone %.3f ms (%d calls/tick), hub.request %.3f ms (%.1f requests/tick) | %d sounds played, %d dropped, %d stolen, %d players | footsteps: %d started, %d stolen, %d dropped" % [
			scenario, without["tick_ms"], with["tick_ms"], overhead, with["handler_ms"], with["calls"], with["request_ms"], with["requests"],
			with["played"], with["dropped"], with["stolen"], hub.total_players(), with["steps_played"], with["steps_stolen"], with["steps_dropped"]])
	# Free the hub (and its players, which hold the streams and playbacks) before quitting, else the
	# engine reports them as leaked objects at exit.
	hub.stop_all()
	hub.queue_free()
	await process_frame
	# The audio server drops the playbacks of freed players at its next mix: give it a few.
	await create_timer(0.5).timeout
	quit()


func _run(scenario: String, with_audio: bool, hub: CombatAudio) -> Dictionary:
	_root = Node3D.new()
	root.add_child(_root)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1000.0, 1.0, 1000.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	_root.add_child(floor_body)
	var tough := UnitStats.new()
	tough.max_health = 1.0e9
	tough.max_stamina = 1.0e9
	var units: Array[Unit] = []
	if scenario == "fighting":
		for i: int in UNIT_COUNT / 2:
			var origin := Vector3(float(i % 10) * 6.0 - 30.0, 0.0, float(i / 10) * 8.0)
			var script := ScriptedController.new()
			for swing: int in 12:
				script.attack(10 + swing * 40)
			units.append(UnitSpawner.spawn(_root, origin, 0.0, 1000 + i * 2, 0, script, 0, true, tough, _scene))
			units.append(UnitSpawner.spawn(_root, origin + Vector3(0.0, 0.0, -1.4), PI, 1001 + i * 2, 1, ScriptedController.new().block(0, true), 0, true, tough, _scene))
	else:
		for i: int in UNIT_COUNT:
			var origin := Vector3(float(i % 15) * 3.0 - 21.0, 0.0, float(i / 15) * 3.0)
			var script := ScriptedController.new()
			script.move(0, Vector2(0.0, 1.0))
			units.append(UnitSpawner.spawn(_root, origin, 0.0, 1000 + i, i % 2, script, 0, true, tough, _scene))
	if not with_audio:
		for unit: Unit in units:
			var audio := unit.get_node("Audio")
			unit.remove_child(audio)
			audio.free()
	hub.listener_override = Vector3(0.0, 1.7, 10.0)
	for i: int in WARMUP_TICKS:
		await physics_frame
	for counters: Dictionary in hub.stats:
		for key: String in counters:
			counters[key] = 0
	hub.request_usec = 0
	hub.request_count = 0
	Unit.profiling = true
	Unit.profile_usec = 0
	Unit.profile_ticks = 0
	UnitAudio.profiling = true
	UnitAudio.profile_usec = 0
	UnitAudio.profile_calls = 0
	for i: int in MEASURED_TICKS:
		await physics_frame
	Unit.profiling = false
	UnitAudio.profiling = false
	var result := {
		"tick_ms": float(Unit.profile_usec) / 1000.0 / float(MEASURED_TICKS),
		"handler_ms": float(UnitAudio.profile_usec) / 1000.0 / float(MEASURED_TICKS),
		"calls": UnitAudio.profile_calls / MEASURED_TICKS,
		"request_ms": float(hub.request_usec) / 1000.0 / float(MEASURED_TICKS),
		"requests": float(hub.request_count) / float(MEASURED_TICKS),
		"played": 0, "dropped": 0, "stolen": 0,
		"steps_played": hub.stats[SoundRole.Category.FOOTSTEP]["played"],
		"steps_stolen": hub.stats[SoundRole.Category.FOOTSTEP]["stolen"],
		"steps_dropped": hub.stats[SoundRole.Category.FOOTSTEP]["dropped"],
	}
	for counters: Dictionary in hub.stats:
		result["played"] += counters["played"]
		result["dropped"] += counters["dropped"]
		result["stolen"] += counters["stolen"]
	_root.queue_free()
	hub.stop_all()
	await process_frame
	return result
