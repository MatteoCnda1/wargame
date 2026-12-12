extends TestSuite
## Phase 2: provisional combat sounds. Every signal of a unit starts the right category of sound
## with the right choice rule, the voice budget holds with 150 units, and every sound resource loads.
## Nothing is audible: the tests run headless on the Dummy audio driver.

const SET_PATH := "res://game/data/audio/infantry_sounds.tres"
const AUDIO_DIR := "res://assets/audio"
const ORIGIN := Vector3(2400.0, 0.0, 0.0)

var fx: Phase2Fixture
var hub: CombatAudio
var sounds: UnitSoundSet
var plays: Array[Dictionary] = []
var _lane: int = 0
var _spawned: Array[Unit] = []


class LocalController extends UnitController:
	func is_local_player() -> bool:
		return true


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	hub = CombatAudio.of(tree)
	await tree.process_frame
	hub.played.connect(_on_played)
	sounds = load(SET_PATH) as UnitSoundSet


func after_all() -> void:
	hub.stop_all()
	await fx.teardown()


func _on_played(role: SoundRole, position: Vector3, volume_db: float, pitch: float, local: bool) -> void:
	plays.append({"role": role, "position": position, "volume_db": volume_db, "pitch": pitch, "local": local})


## Frees the units of the previous test (a breathing unit would keep making sounds).
func _reset() -> void:
	for unit: Unit in _spawned:
		if is_instance_valid(unit):
			unit.queue_free()
	_spawned.clear()
	hub.stop_all()
	hub.listener_override = ORIGIN
	plays.clear()


## A unit near the listener, with its own tweakable copy of the sound set.
func _unit(controller: UnitController = null, offset: Vector3 = Vector3.ZERO) -> Unit:
	_lane += 1
	hub.stop_all()
	hub.listener_override = ORIGIN
	plays.clear()
	var unit := fx.spawn(ORIGIN + Vector3(float(_lane % 10) * 0.8, 0.0, float(_lane / 10) * 0.8) + offset, 0.0, 4000 + _lane, controller)
	var audio := unit.get_node("Audio") as UnitAudio
	audio.sound_set = sounds.duplicate() as UnitSoundSet
	_spawned.append(unit)
	return unit


func _sound_set(unit: Unit) -> UnitSoundSet:
	return (unit.get_node("Audio") as UnitAudio).sound_set


func _roles() -> Array[SoundRole]:
	var out: Array[SoundRole] = []
	for play: Dictionary in plays:
		out.append(play["role"])
	return out


func _hit(unit: Unit, zone: int, damage_type: int, attack_kind: int = Unit.AttackKind.LIGHT, blocked: bool = false, lethal: bool = false) -> HitInfo:
	var info := HitInfo.new()
	info.target = unit
	info.zone = zone
	info.damage_type = damage_type
	info.damage = 10.0
	info.point = unit.global_position + Vector3(0.0, 1.2, 0.0)
	info.attack_kind = attack_kind
	info.blocked = blocked
	info.lethal = lethal
	return info


func _wear(unit: Unit, armor_name: String) -> void:
	if armor_name == "":
		unit.equipment.armor = null
		return
	unit.equipment.armor = load("res://game/data/combat/%s.tres" % armor_name) as ArmorData


# --- Resources ---------------------------------------------------------------------------------

func test_bus_layout_has_the_planned_buses() -> bool:
	for bus: StringName in [&"Master", &"SFX", &"Voice", &"Ambient", &"Music", &"UI"]:
		check(AudioServer.get_bus_index(bus) >= 0, "bus %s exists" % bus)
	for bus: StringName in [&"SFX", &"Voice", &"Ambient", &"Music", &"UI"]:
		check_eq(AudioServer.get_bus_send(AudioServer.get_bus_index(bus)), &"Master", "%s is sent to Master" % bus)
	for bus: StringName in [&"Ambient", &"Music"]:
		var index := AudioServer.get_bus_index(bus)
		check(AudioServer.get_bus_effect_count(index) > 0 and AudioServer.get_bus_effect(index, 0) is AudioEffectAmplify, "%s carries the duck effect" % bus)
	check(AudioServer.get_bus_effect(0, 0) is AudioEffectLimiter, "Master limits the sum of the battlefield")
	return true


func _all_roles(set: UnitSoundSet) -> Array[SoundRole]:
	var out: Array[SoundRole] = []
	for property: Dictionary in set.get_property_list():
		var value: Variant = set.get(property["name"])
		if value is SoundRole:
			out.append(value)
		elif value is Array:
			for item: Variant in value:
				if item is SoundRole:
					out.append(item)
	return out


func test_every_sound_of_the_set_loads() -> bool:
	var roles := _all_roles(sounds)
	check(roles.size() >= 36, "the set has its roles (got %d)" % roles.size())
	var used: Dictionary = {}
	for role: SoundRole in roles:
		var randomizer := role.stream as AudioStreamRandomizer
		check(randomizer != null, "role stream is a randomizer")
		if randomizer == null:
			continue
		check(randomizer.streams_count > 0, "randomizer has variants")
		check(randomizer.random_pitch > 1.0, "pitch varies")
		check(role.max_distance > 0.0, "role has a range")
		for i: int in randomizer.streams_count:
			var stream := randomizer.get_stream(i)
			check(stream != null and stream.get_length() > 0.05, "variant %d loads and is not empty" % i)
			if stream != null:
				used[stream.resource_path] = true
	# Every wav of assets/audio is used by the set (nothing orphaned, nothing missing).
	var on_disk := _wav_files(AUDIO_DIR)
	check(on_disk.size() > 100, "assets/audio has the sounds (got %d)" % on_disk.size())
	for path: String in on_disk:
		check(used.has(path), "%s is used by the sound set" % path)
	for path: String in used:
		check(on_disk.has(path), "%s exists" % path)
	return true


func _wav_files(dir: String) -> Array[String]:
	var out: Array[String] = []
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".wav"):
			out.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		out.append_array(_wav_files(dir.path_join(sub)))
	return out


func test_armor_and_shield_classes_come_from_the_data() -> bool:
	var set := sounds
	check_eq(set.armor_material(null), UnitSoundSet.Covering.FLESH, "no armor = flesh")
	check_eq(set.armor_material(load("res://game/data/combat/gambeson.tres")), UnitSoundSet.Covering.CLOTH, "gambeson")
	check_eq(set.armor_material(load("res://game/data/combat/mail.tres")), UnitSoundSet.Covering.MAIL, "mail")
	check_eq(set.armor_material(load("res://game/data/combat/plate_full.tres")), UnitSoundSet.Covering.PLATE, "full plate")
	# An armor unknown to the table is classified by its slash resistance.
	var custom := ArmorData.new()
	custom.resist_slash = PackedFloat32Array([0.5, 0.5, 0.5, 0.5])
	check_eq(set.armor_material(custom), UnitSoundSet.Covering.MAIL, "unlisted armor falls back on its resistance")
	check_eq(set.hit_material(load("res://game/data/combat/mail.tres"), Unit.Zone.HEAD), UnitSoundSet.Covering.PLATE, "a helmet rings like plate")
	check_eq(set.hit_material(load("res://game/data/combat/mail.tres"), Unit.Zone.TORSO), UnitSoundSet.Covering.MAIL, "mail torso")
	check_eq(set.hit_material(load("res://game/data/combat/gambeson.tres"), Unit.Zone.HEAD), UnitSoundSet.Covering.CLOTH, "no helmet on cloth")
	check(set.block_role(load("res://game/data/combat/round_shield.tres")) == set.block_wood, "round shield is wood")
	var metal_set := set.duplicate() as UnitSoundSet
	metal_set.shield_materials = {"res://game/data/combat/round_shield.tres": UnitSoundSet.ShieldMaterial.METAL}
	check(metal_set.block_role(load("res://game/data/combat/round_shield.tres")) == metal_set.block_metal, "a metal shield clashes")
	return true


# --- Signals -> sounds -----------------------------------------------------------------------------

func test_footstep_plays_a_step_on_the_surface_under_the_feet() -> bool:
	_reset()
	var unit := _unit()
	var set := _sound_set(unit)
	unit.footstep.emit(0)
	check_eq(plays.size(), 1, "one step, no rustle without armor")
	check(plays[0]["role"] == set.step_grass, "default surface")
	check_eq(hub.stats[SoundRole.Category.FOOTSTEP]["played"] > 0, true, "counted as a footstep")
	set.default_surface = UnitSoundSet.Surface.STONE
	plays.clear()
	unit.footstep.emit(1)
	check(plays[0]["role"] == set.step_stone, "stone surface")
	# A floor collider tagged with a `surface` meta wins over the default.
	var floor_body := fx.root.get_child(0) as StaticBody3D
	floor_body.set_meta(&"surface", UnitSoundSet.Surface.EARTH)
	fx.step([unit], 3)
	plays.clear()
	unit.footstep.emit(0)
	check(plays[0]["role"] == set.step_earth, "surface meta of the floor")
	floor_body.remove_meta(&"surface")
	return true


func test_armored_units_rustle_every_other_step() -> bool:
	_reset()
	var unit := _unit()
	_wear(unit, "mail")
	var set := _sound_set(unit)
	for i: int in 4:
		unit.footstep.emit(i % 2)
	var rustles := 0
	for role: SoundRole in _roles():
		if role == set.rustle_mail:
			rustles += 1
	check_eq(rustles, 2, "mail rustles on every second step")
	check_eq(_roles().size(), 6, "4 steps + 2 rustles")
	return true


func test_crouching_and_sprinting_change_the_level_of_steps() -> bool:
	_reset()
	var unit := _unit()
	unit.footstep.emit(0)
	var walking: float = plays[0]["volume_db"]
	plays.clear()
	unit.locomotion.is_sprinting = true
	unit.footstep.emit(1)
	var sprinting: float = plays[0]["volume_db"]
	unit.locomotion.is_sprinting = false
	plays.clear()
	unit.locomotion.is_crouching = true
	unit.footstep.emit(0)
	var crouching: float = plays[0]["volume_db"]
	unit.locomotion.is_crouching = false
	check(sprinting > walking, "a sprint is louder")
	check(crouching < walking, "crouching is quieter")
	return true


func test_hit_choice_follows_armor_damage_type_and_zone() -> bool:
	_reset()
	var set := sounds
	var armors := {"": UnitSoundSet.Covering.FLESH, "gambeson": UnitSoundSet.Covering.CLOTH, "mail": UnitSoundSet.Covering.MAIL, "plate_full": UnitSoundSet.Covering.PLATE}
	for armor_name: String in armors:
		for damage_type: int in 3:
			var unit := _unit()
			if armor_name != "":
				_wear(unit, armor_name)
			unit.hit_received.emit(_hit(unit, Unit.Zone.TORSO, damage_type))
			var impact := _roles().filter(func(r: SoundRole) -> bool: return r.category == SoundRole.Category.IMPACT)
			check_eq(impact.size(), 1, "one impact for %s / type %d" % [armor_name, damage_type])
			check(impact[0] == _sound_set(unit).impact_role(armors[armor_name], damage_type), "%s torso hit by type %d picks the %s pool" % [armor_name, damage_type, armors[armor_name]])
	# Different armors really are different sounds.
	check(set.impact_role(UnitSoundSet.Covering.FLESH, 0) != set.impact_role(UnitSoundSet.Covering.MAIL, 0), "flesh and mail differ")
	check(set.impact_role(UnitSoundSet.Covering.MAIL, 0) != set.impact_role(UnitSoundSet.Covering.MAIL, 1), "slash and blunt differ")
	# Zone: head rings like plate under mail, and the level and pitch follow the zone.
	var mail_unit := _unit()
	_wear(mail_unit, "mail")
	mail_unit.hit_received.emit(_hit(mail_unit, Unit.Zone.HEAD, 0))
	var head_play: Dictionary = plays[0]
	check(head_play["role"] == _sound_set(mail_unit).impact_role(UnitSoundSet.Covering.PLATE, 0), "helmet under mail")
	plays.clear()
	mail_unit.hit_received.emit(_hit(mail_unit, Unit.Zone.LEGS, 0))
	check(plays[0]["role"] == _sound_set(mail_unit).impact_role(UnitSoundSet.Covering.MAIL, 0), "mail legs")
	check(plays[0]["volume_db"] < head_play["volume_db"], "legs are quieter than the head")
	check(plays[0]["pitch"] < head_play["pitch"], "legs are lower than the head")
	plays.clear()
	mail_unit.hit_received.emit(_hit(mail_unit, Unit.Zone.TORSO, 0, Unit.AttackKind.HEAVY))
	var heavy: Dictionary = plays[0]
	plays.clear()
	mail_unit.hit_received.emit(_hit(mail_unit, Unit.Zone.TORSO, 0, Unit.AttackKind.LIGHT))
	check(heavy["volume_db"] > plays[0]["volume_db"] and heavy["pitch"] < plays[0]["pitch"], "a heavy blow is louder and deeper")
	return true


func test_hit_received_makes_the_victim_cry_out_with_a_cooldown() -> bool:
	_reset()
	var unit := _unit()
	unit.hit_received.emit(_hit(unit, Unit.Zone.TORSO, 0))
	var voices := _roles().filter(func(r: SoundRole) -> bool: return r.category == SoundRole.Category.VOICE)
	check_eq(voices.size(), 1, "one pain cry")
	check(voices[0] == _sound_set(unit).pain, "it is the pain role")
	plays.clear()
	unit.hit_received.emit(_hit(unit, Unit.Zone.TORSO, 0))
	check_eq(_roles().filter(func(r: SoundRole) -> bool: return r.category == SoundRole.Category.VOICE).size(), 0, "no second cry inside the cooldown")
	unit.sim_tick += _sound_set(unit).pain_min_ticks
	plays.clear()
	unit.hit_received.emit(_hit(unit, Unit.Zone.TORSO, 0))
	check_eq(_roles().filter(func(r: SoundRole) -> bool: return r.category == SoundRole.Category.VOICE).size(), 1, "cries again after the cooldown")
	return true


func test_blocked_hit_plays_the_shield_once() -> bool:
	_reset()
	var unit := _unit()
	var set := _sound_set(unit)
	var info := _hit(unit, Unit.Zone.TORSO, 0, Unit.AttackKind.LIGHT, true)
	# Order of the simulation: blocked, then hit_received.
	unit.blocked.emit(info)
	unit.hit_received.emit(info)
	check_eq(plays.size(), 1, "one sound for one blocked hit (no impact, no cry)")
	check(plays[0]["role"] == set.block_wood, "wooden shield")
	set.shield_materials = {"res://game/data/combat/round_shield.tres": UnitSoundSet.ShieldMaterial.METAL}
	plays.clear()
	unit.blocked.emit(info)
	check(plays[0]["role"] == set.block_metal, "metal on metal when the shield is metal")
	var broken := _hit(unit, Unit.Zone.TORSO, 0, Unit.AttackKind.HEAVY, true)
	broken.block_broken = true
	plays.clear()
	unit.blocked.emit(broken)
	check_eq(plays.size(), 2, "a broken guard adds the breaking sound")
	check(plays[1]["role"] == set.block_break, "block_break")
	return true


func test_lethal_hit_adds_the_kill_thud_and_the_death_cry() -> bool:
	_reset()
	var unit := _unit()
	_wear(unit, "gambeson")
	var set := _sound_set(unit)
	var info := _hit(unit, Unit.Zone.TORSO, 0, Unit.AttackKind.HEAVY, false, true)
	unit.hit_received.emit(info)
	var roles := _roles()
	check(roles.has(set.impact_role(UnitSoundSet.Covering.CLOTH, 0)), "the impact on cloth")
	check(roles.has(set.kill), "plus the kill thud")
	check(not roles.has(set.pain), "no pain cry on a lethal hit")
	plays.clear()
	unit.died.emit(info)
	check(roles.size() > 0 and _roles().has(set.death), "died plays the death cry")
	# A lethal hit that was blocked is played once, by hit_received.
	var parried := _unit()
	var parried_info := _hit(parried, Unit.Zone.TORSO, 0, Unit.AttackKind.LIGHT, true, true)
	parried.blocked.emit(parried_info)
	parried.hit_received.emit(parried_info)
	var impacts := _roles().filter(func(r: SoundRole) -> bool: return r.category == SoundRole.Category.IMPACT)
	check_eq(impacts.size(), 2, "impact + kill thud, no shield sound on top")
	return true


func test_body_falls_after_the_death_cry() -> bool:
	_reset()
	var unit := _unit()
	_wear(unit, "plate_full")
	var set := _sound_set(unit)
	set.body_fall_delay = 0.05
	unit.combat.kill()
	check(_roles().has(set.death), "the death cry starts at once")
	check(not _roles().has(set.fall_role(UnitSoundSet.Covering.PLATE)), "the body has not hit the ground yet")
	await tree.create_timer(0.2).timeout
	check(_roles().has(set.fall_role(UnitSoundSet.Covering.PLATE)), "then the plate body falls")
	return true


func test_the_blade_leaving_plays_the_swing_and_the_effort() -> bool:
	_reset()
	var unit := _unit()
	var set := _sound_set(unit)
	set.effort_light_chance = 0.0
	unit.attack_started.emit(Unit.AttackKind.LIGHT, 0)
	check(not _roles().has(set.swing_light), "the press does not swing yet")
	unit.combat_state_changed.emit(Unit.CombatState.WINDUP)
	check(not _roles().has(set.swing_light), "neither does the wind-up")
	unit.combat_state_changed.emit(Unit.CombatState.ACTIVE)
	check(_roles().has(set.swing_light), "ACTIVE swings a light blade")
	check(not _roles().has(set.effort_heavy), "no heavy grunt on a light attack")
	plays.clear()
	unit.combat.attack_kind = Unit.AttackKind.HEAVY
	unit.combat_state_changed.emit(Unit.CombatState.ACTIVE)
	check(_roles().has(set.swing_heavy), "ACTIVE swings a heavy blade")
	check(_roles().has(set.effort_heavy), "with the heavy effort grunt")
	return true


func test_jump_and_landing() -> bool:
	_reset()
	var unit := _unit()
	var set := _sound_set(unit)
	set.jump_voice_chance = 1.0
	unit.jumped.emit()
	check(_roles().has(set.jump_voice), "jump grunt")
	plays.clear()
	unit.landed.emit(1.0)
	check_eq(plays.size(), 0, "a tiny hop makes no landing sound")
	unit.landed.emit(4.0)
	check(_roles().has(set.land), "a normal landing")
	var soft: float = plays[0]["volume_db"]
	plays.clear()
	unit.landed.emit(9.0)
	check(_roles().has(set.land_hard), "a hard landing")
	check(plays[0]["volume_db"] > soft, "a harder fall is louder")
	return true


func test_breath_follows_the_stamina() -> bool:
	_reset()
	var unit := _unit()
	var audio := unit.get_node("Audio") as UnitAudio
	var set := _sound_set(unit)
	unit.stamina_changed.emit(60.0, 100.0)
	check(not audio.is_breathing(), "no breath with plenty of stamina")
	unit.exhausted.emit()
	check(audio.is_breathing(), "exhausted starts the breathing")
	check(_roles().has(set.breath), "and a first breath at once")
	unit.stamina_changed.emit(30.0, 100.0)
	check(audio.is_breathing(), "it goes on while the stamina is still low")
	unit.stamina_changed.emit(55.0, 100.0)
	check(not audio.is_breathing(), "it stops once the stamina recovered")
	unit.stamina_changed.emit(10.0, 100.0)
	check(audio.is_breathing(), "almost empty stamina also pants")
	unit.combat.kill()
	check(not audio.is_breathing(), "a dead unit does not breathe")
	return true


func test_breath_repeats_while_exhausted() -> bool:
	_reset()
	var unit := _unit()
	var set := _sound_set(unit)
	set.breath_interval = 0.1
	unit.exhausted.emit()
	await tree.create_timer(0.45).timeout
	var breaths := _roles().filter(func(r: SoundRole) -> bool: return r == set.breath).size()
	check(breaths >= 3, "the breath repeats at its interval (got %d)" % breaths)
	unit.stamina_changed.emit(90.0, 100.0)
	return true


func test_a_dead_unit_makes_no_steps() -> bool:
	_reset()
	var unit := _unit()
	unit.combat.kill()
	plays.clear()
	unit.footstep.emit(0)
	unit.jumped.emit()
	unit.landed.emit(8.0)
	check_eq(plays.size(), 0, "no step, jump or landing after death")
	# Respawned, it walks again.
	unit.respawn(unit.global_transform)
	unit.footstep.emit(1)
	check_eq(plays.size(), 1, "a respawned unit steps again")
	return true


# --- Distance, local player, listener ------------------------------------------------------------------

func test_far_sounds_are_not_played() -> bool:
	_reset()
	var unit := _unit()
	hub.listener_override = ORIGIN + Vector3(500.0, 0.0, 0.0)
	var before: int = hub.stats[SoundRole.Category.FOOTSTEP]["too_far"]
	var pool_before := hub.pool_size(SoundRole.Category.FOOTSTEP)
	unit.footstep.emit(0)
	check_eq(plays.size(), 0, "a step 500 m away is cut")
	check_eq(hub.stats[SoundRole.Category.FOOTSTEP]["too_far"] - before, 0, "the unit checks the range itself before asking")
	check_eq(hub.pool_size(SoundRole.Category.FOOTSTEP), pool_before, "no player was allocated for it")
	var role := _sound_set(unit).step_grass
	check(hub.request(role, unit.global_position) == null, "the hub also refuses it")
	check_eq(hub.stats[SoundRole.Category.FOOTSTEP]["too_far"] - before, 1, "and counts it")
	hub.listener_override = ORIGIN
	return true


func test_the_local_player_hears_their_own_steps_and_breath_louder() -> bool:
	_reset()
	var other := _unit()
	other.footstep.emit(0)
	var base_step: float = plays[0]["volume_db"]
	plays.clear()
	other.exhausted.emit()
	var base_breath: float = plays[0]["volume_db"]
	var local_unit := _unit(LocalController.new())
	local_unit.footstep.emit(0)
	check(plays[0]["local"], "flagged local")
	check(plays[0]["volume_db"] > base_step + 1.0, "own steps are louder")
	plays.clear()
	local_unit.exhausted.emit()
	check(plays[0]["volume_db"] > base_breath + 1.0, "own breath is louder")
	return true


func test_the_listener_follows_the_camera_in_both_views() -> bool:
	_reset()
	var unit := _unit(LocalController.new())
	hub.listener_override = null
	var rig := UnitCameraRig.new()
	fx.root.add_child(rig)
	rig.set_target(unit)
	for mode: int in [UnitCameraRig.Mode.THIRD_PERSON, UnitCameraRig.Mode.FIRST_PERSON]:
		rig.set_mode(mode as UnitCameraRig.Mode)
		await tree.process_frame
		await tree.process_frame
		hub.refresh_listener()
		var camera_pos := rig.camera.global_position
		check(fx.root.get_viewport().get_camera_3d() == rig.camera, "the rig's camera is the current one")
		check(hub.listener_position().is_equal_approx(camera_pos), "the listener is at the camera (mode %d)" % mode)
		if mode == UnitCameraRig.Mode.THIRD_PERSON:
			check(camera_pos.distance_to(unit.global_position) > 1.5, "third person: the camera is behind the unit")
	# The unit's own steps are still heard from 3 m: they are within every range.
	plays.clear()
	unit.footstep.emit(0)
	check_eq(plays.size(), 1, "own step is heard in third person")
	rig.queue_free()
	await tree.process_frame
	hub.listener_override = ORIGIN
	return true


# --- Budget ----------------------------------------------------------------------------------------------

func test_a_full_pool_steals_the_least_important_sound() -> bool:
	hub.stop_all()
	hub.listener_override = ORIGIN
	var set := sounds
	var cap := hub.cap(SoundRole.Category.FOOTSTEP)
	for i: int in cap:
		check(hub.request(set.step_grass, ORIGIN + Vector3(float(i), 0.0, 0.0)) != null, "fills the pool %d" % i)
	check_eq(hub.pool_size(SoundRole.Category.FOOTSTEP), cap, "the pool is at its cap")
	var farthest := ORIGIN + Vector3(25.0, 0.0, 0.0)
	var dropped_before: int = hub.stats[SoundRole.Category.FOOTSTEP]["dropped"]
	check(hub.request(set.step_grass, farthest) == null, "a farther step than all the playing ones is dropped")
	check_eq(hub.stats[SoundRole.Category.FOOTSTEP]["dropped"] - dropped_before, 1, "counted as dropped")
	var stolen_before: int = hub.stats[SoundRole.Category.FOOTSTEP]["stolen"]
	check(hub.request(set.step_grass, ORIGIN) != null, "a closer step steals the farthest one")
	check_eq(hub.stats[SoundRole.Category.FOOTSTEP]["stolen"] - stolen_before, 1, "counted as stolen")
	check(hub.request(set.step_grass, farthest, 0.0, 1.0, true) != null, "a local-player step beats everything")
	check_eq(hub.pool_size(SoundRole.Category.FOOTSTEP), cap, "the pool never grows past its cap")
	check_eq(hub.active_count(SoundRole.Category.FOOTSTEP), cap, "and plays exactly `cap` sounds")
	return true


func test_a_strong_hit_ducks_the_ambience_and_releases() -> bool:
	_reset()
	var attacker := _unit()
	var target := _unit()
	var ambient := AudioServer.get_bus_index(&"Ambient")
	var amplify := AudioServer.get_bus_effect(ambient, 0) as AudioEffectAmplify
	var info := _hit(target, Unit.Zone.TORSO, 0, Unit.AttackKind.HEAVY)
	attacker.hit_landed.emit(info)
	await tree.process_frame
	await tree.process_frame
	check(hub.duck_level_db() < -1.0 and amplify.volume_db < -1.0, "the ambience is ducked")
	check(hub.duck_level_db() >= hub.budget.duck_db_heavy - 0.01, "not deeper than the budget allows")
	await tree.create_timer(1.6).timeout
	check_eq(amplify.volume_db, 0.0, "released afterwards")
	# A hit far from the listener does not duck.
	hub.listener_override = ORIGIN + Vector3(300.0, 0.0, 0.0)
	attacker.hit_landed.emit(info)
	await tree.process_frame
	check_eq(hub.duck_level_db(), 0.0, "a far hit leaves the ambience alone")
	hub.listener_override = ORIGIN
	return true


func test_150_units_stay_inside_the_voice_budget() -> bool:
	hub.stop_all()
	hub.listener_override = ORIGIN
	plays.clear()
	var units: Array[Unit] = []
	for i: int in 150:
		var unit := fx.spawn(ORIGIN + Vector3(float(i % 15) * 2.0, 0.0, float(i / 15) * 2.0), 0.0, 6000 + i, null, i % 2)
		(unit.get_node("Audio") as UnitAudio).sound_set = sounds
		_wear(unit, ["", "gambeson", "mail", "plate_full"][i % 4])
		units.append(unit)
	var peak := {SoundRole.Category.IMPACT: 0, SoundRole.Category.VOICE: 0, SoundRole.Category.FOOTSTEP: 0, SoundRole.Category.FOLEY: 0}
	for round_index: int in 20:
		for i: int in units.size():
			var unit := units[i]
			unit.footstep.emit(round_index % 2)
			if i % 2 == 0:
				unit.combat_state_changed.emit(Unit.CombatState.ACTIVE)
				unit.hit_received.emit(_hit(unit, i % 4, i % 3, (Unit.AttackKind.HEAVY if i % 5 == 0 else Unit.AttackKind.LIGHT)))
			if i % 7 == 0:
				unit.exhausted.emit()
		for category: int in peak:
			peak[category] = maxi(peak[category], hub.active_count(category))
			check(hub.active_count(category) <= hub.cap(category), "category %d stays under its cap (%d)" % [category, hub.active_count(category)])
			check(hub.pool_size(category) <= hub.cap(category), "category %d pool is bounded" % category)
	check(plays.size() > 150, "lots of sounds were played (%d)" % plays.size())
	var total_cap := 0
	for category: int in SoundRole.Category.size():
		total_cap += hub.cap(category)
	check(hub.total_players() <= total_cap, "never more than %d players in the whole scene (got %d)" % [total_cap, hub.total_players()])
	check(peak[SoundRole.Category.IMPACT] == hub.cap(SoundRole.Category.IMPACT), "the impact pool really was saturated")
	var dropped := 0
	for counters: Dictionary in hub.stats:
		dropped += counters["dropped"] + counters["stolen"]
	check(dropped > 0, "and the budget had to refuse or steal sounds")
	for unit: Unit in units:
		unit.queue_free()
	hub.stop_all()
	await tree.process_frame
	return true
