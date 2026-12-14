extends TestSuite
## Phase 2b: the provisional sounds of the bow and the crossbow: the draw, the shot, the whistle, the crossbow's windlass,
## the arrow in the ground, in a body, in a shield. Nothing is audible (Dummy audio driver).

const ORIGIN := Vector3(2200.0, 0.0, 0.0)
const SET_PATH := "res://game/data/audio/ranged_sounds.tres"

var fx: Phase2Fixture
var hub: CombatAudio
var sounds: RangedSoundSet
var plays: Array[SoundRole] = []
var _lane: int = 0
var _spawned: Array[Unit] = []


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	hub = CombatAudio.of(tree)
	await tree.process_frame
	hub.played.connect(_on_played)
	sounds = load(SET_PATH) as RangedSoundSet


func after_all() -> void:
	hub = CombatAudio.of(tree)
	hub.stop_all()
	if hub.played.is_connected(_on_played):
		hub.played.disconnect(_on_played)
	await fx.teardown()
	ProjectileSystem.reset()


func _on_played(role: SoundRole, _position: Vector3, _volume_db: float, _pitch: float, _local: bool) -> void:
	plays.append(role)


func _reset() -> void:
	for unit: Unit in _spawned:
		if is_instance_valid(unit):
			unit.free()
	_spawned.clear()
	ProjectileSystem.reset()
	hub.stop_all()
	hub.listener_override = ORIGIN
	hub.refresh_listener()
	plays.clear()


func _unit(controller: UnitController, slot: int, offset: Vector3 = Vector3.ZERO, army: int = 0) -> Unit:
	_lane += 1
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	var unit := fx.spawn(ORIGIN + offset + Vector3(0.0, 0.0, float(_lane % 5)), 0.0, 5000 + _lane, controller, army, stats)
	unit.equipment.slot = slot
	unit.ranged.reset()
	unit.ranged.set_nocked(true)
	unit.solid.reset()
	_spawned.append(unit)
	return unit


func test_every_role_of_the_set_is_filled_and_loads() -> bool:
	var count := 0
	for property: Dictionary in sounds.get_property_list():
		var value: Variant = sounds.get(property["name"])
		if value is SoundRole:
			count += 1
			var randomizer := (value as SoundRole).stream as AudioStreamRandomizer
			check(randomizer != null and randomizer.streams_count >= 2, "%s has several variants" % property["name"])
			for i: int in randomizer.streams_count:
				var stream := randomizer.get_stream(i)
				check(stream != null and stream.get_length() > 0.1, "%s variant %d is not empty" % [property["name"], i])
	check_eq(count, 10, "ten roles")
	check(sounds.crossbow_reload.stream.get_stream(0).get_length() > 3.5, "the windlass lasts about the reload (4 s)")
	check(sounds.draw_creak.stream.get_stream(0).get_length() > 1.4, "the creak lasts about the draw (1.6 s)")
	return true


func test_a_bow_draw_creaks_then_the_string_snaps_then_the_arrow_whistles() -> bool:
	_reset()
	var shooter := _unit(ScriptedController.new().look(0, 0.0, -0.12).attack(2, 110), Unit.WeaponSlot.BOW)
	var units: Array[Unit] = [shooter]
	fx.step(units, 10)
	check(plays.has(sounds.draw_creak), "drawing creaks")
	check(not plays.has(sounds.loose_snap), "nothing snaps yet")
	fx.step(units, 150)
	check(plays.has(sounds.loose_snap), "the string snaps")
	check(await wait_until(func() -> bool: return plays.has(sounds.whistle), 2.0), "and the arrow whistles a few ticks later")
	fx.step(units, 200)
	check(plays.has(sounds.hit_ground), "it lands in the ground with its own sound")
	return true


func test_a_draw_let_down_silences_the_creak() -> bool:
	_reset()
	var shooter := _unit(ScriptedController.new().attack(2, 8), Unit.WeaponSlot.BOW)
	var units: Array[Unit] = [shooter]
	fx.step(units, 4)
	check(plays.has(sounds.draw_creak), "creaks")
	fx.step(units, 30)
	var creaking := false
	for player: AudioStreamPlayer3D in hub._pools[SoundRole.Category.FOLEY]:
		if player.playing and player.stream == sounds.draw_creak.stream:
			creaking = true
	check(not creaking, "the creak is cut when the draw is let down")
	check(not plays.has(sounds.loose_snap), "and nothing was shot")
	return true


func test_the_crossbow_shoots_and_winds() -> bool:
	_reset()
	var shooter := _unit(ScriptedController.new().attack(2).attack(3), Unit.WeaponSlot.CROSSBOW)
	var units: Array[Unit] = [shooter]
	fx.step(units, 30)
	check(plays.has(sounds.crossbow_shot), "the shot")
	check(plays.has(sounds.crossbow_reload), "the windlass starts")
	check(not plays.has(sounds.loose_snap), "not a bowstring")
	plays.clear()
	fx.step(units, 260)
	check(plays.has(sounds.crossbow_ready), "a click when the bolt is home")
	return true


func test_an_arrow_in_a_shield_knocks_and_in_a_body_thuds() -> bool:
	_reset()
	var shooter := _unit(ScriptedController.new().look(0, 0.0, -0.0136).attack(2, 112), Unit.WeaponSlot.BOW)
	var guard := _unit(ScriptedController.new().look(0, PI).block(0, true), Unit.WeaponSlot.SWORD, Vector3.ZERO, 1)
	guard.global_position = shooter.global_position + Vector3(0.0, 0.0, -28.0)
	guard.rotation.y = PI
	var units: Array[Unit] = [shooter, guard]
	fx.step(units, 280)
	check(plays.has(sounds.hit_wood), "the shield knocks like wood")
	_reset()
	var shooter2 := _unit(ScriptedController.new().look(0, 0.0, -0.015).attack(2, 112), Unit.WeaponSlot.BOW)
	var target := _unit(DummyController.new(), Unit.WeaponSlot.SWORD, Vector3.ZERO, 1)
	target.global_position = shooter2.global_position + Vector3(0.0, 0.0, -28.0)
	target.rotation.y = PI
	var units2: Array[Unit] = [shooter2, target]
	fx.step(units2, 280)
	check(plays.has(sounds.hit_body), "the shaft thuds in a body")
	_reset()
	return true
