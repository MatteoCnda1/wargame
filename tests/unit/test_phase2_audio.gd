extends TestSuite
## Phase 2: provisional combat sounds. Every signal of a unit starts the right category of sound
## with the right choice rule, the voice budget holds with 150 units, every sound resource loads,
## and the prepared files themselves are checked (tight cuts, clean breaths, strikes on time).
## Nothing is audible: the tests run headless on the Dummy audio driver.

const SET_PATH := "res://game/data/audio/infantry_sounds.tres"
const AUDIO_DIR := "res://assets/audio"
const ORIGIN := Vector3(2400.0, 0.0, 0.0)
const BREATH_FILES: Array[String] = ["breath_01", "breath_02", "breath_03"]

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
	hub = CombatAudio.of(tree)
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
	check(AudioServer.get_bus_effect(0, 0) is AudioEffectHardLimiter, "Master limits the sum of the battlefield (AudioEffectLimiter is deprecated)")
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
	# The sounds of the bow and the crossbow are in a set of their own (test_phase2b_ranged_audio).
	var ranged_set := load("res://game/data/audio/ranged_sounds.tres") as RangedSoundSet
	for property: Dictionary in ranged_set.get_property_list():
		var value: Variant = ranged_set.get(property["name"])
		if value is SoundRole and (value as SoundRole).stream is AudioStreamRandomizer:
			var ranged_randomizer := (value as SoundRole).stream as AudioStreamRandomizer
			for i: int in ranged_randomizer.streams_count:
				used[ranged_randomizer.get_stream(i).resource_path] = true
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
	# The material is a field of the armor data, set in each .tres.
	for entry: Array in [["gambeson", ArmorData.ArmorMaterial.CLOTH, UnitSoundSet.Covering.CLOTH], ["mail", ArmorData.ArmorMaterial.MAIL, UnitSoundSet.Covering.MAIL],
			["plate_partial", ArmorData.ArmorMaterial.PLATE, UnitSoundSet.Covering.PLATE], ["plate_full", ArmorData.ArmorMaterial.PLATE, UnitSoundSet.Covering.PLATE]]:
		var armor := load("res://game/data/combat/%s.tres" % entry[0]) as ArmorData
		check_eq(armor.material, entry[1], "%s declares its material" % entry[0])
		check_eq(set.armor_material(armor), entry[2], "%s covering" % entry[0])
	# An armor that declares nothing (AUTO) is classified by its torso slash resistance.
	var custom := ArmorData.new()
	custom.resist_slash = PackedFloat32Array([0.5, 0.5, 0.5, 0.5])
	check_eq(custom.material, ArmorData.ArmorMaterial.AUTO, "a new armor declares nothing")
	check_eq(set.armor_material(custom), UnitSoundSet.Covering.MAIL, "unlisted armor falls back on its resistance")
	# The declared material wins over the numbers.
	custom.material = ArmorData.ArmorMaterial.CLOTH
	check_eq(set.armor_material(custom), UnitSoundSet.Covering.CLOTH, "a declared material is not reclassified")
	check_eq(set.hit_material(custom, Unit.Zone.TORSO), UnitSoundSet.Covering.CLOTH, "and a hit never rings above what the armor is made of")
	check_eq(set.hit_material(load("res://game/data/combat/mail.tres"), Unit.Zone.HEAD), UnitSoundSet.Covering.PLATE, "a helmet rings like plate")
	check_eq(set.hit_material(load("res://game/data/combat/mail.tres"), Unit.Zone.TORSO), UnitSoundSet.Covering.MAIL, "mail torso")
	check_eq(set.hit_material(load("res://game/data/combat/gambeson.tres"), Unit.Zone.HEAD), UnitSoundSet.Covering.CLOTH, "no helmet on cloth")
	var round_shield := load("res://game/data/combat/round_shield.tres") as ShieldData
	check_eq(round_shield.material, ShieldData.ShieldMaterial.WOOD, "the round shield declares wood")
	check(set.block_role(round_shield) == set.block_wood, "round shield is wood")
	check(set.block_role(null) == set.block_wood, "no shield: wood")
	var metal_shield := round_shield.duplicate() as ShieldData
	metal_shield.material = ShieldData.ShieldMaterial.METAL
	check(set.block_role(metal_shield) == set.block_metal, "a metal shield clashes")
	return true


func test_the_struck_zone_decides_the_hit_material() -> bool:
	var set := sounds
	var partial := load("res://game/data/combat/plate_partial.tres") as ArmorData
	# Partial plate: plate on the head and torso, only mail-like protection on the arms and legs.
	check_eq(set.hit_material(partial, Unit.Zone.HEAD), UnitSoundSet.Covering.PLATE, "partial plate, head")
	check_eq(set.hit_material(partial, Unit.Zone.TORSO), UnitSoundSet.Covering.PLATE, "partial plate, torso")
	check_eq(set.hit_material(partial, Unit.Zone.ARMS), UnitSoundSet.Covering.MAIL, "partial plate, arms (0.55 slash resistance)")
	check_eq(set.hit_material(partial, Unit.Zone.LEGS), UnitSoundSet.Covering.MAIL, "partial plate, legs (0.35)")
	check_eq(set.armor_material(partial), UnitSoundSet.Covering.PLATE, "the outfit as a whole is still plate (its rustle)")
	var mail := load("res://game/data/combat/mail.tres") as ArmorData
	check_eq(set.hit_material(mail, Unit.Zone.LEGS), UnitSoundSet.Covering.MAIL, "mail, legs")
	# A zone the armor does not protect at all sounds like flesh.
	var vest := ArmorData.new()
	vest.material = ArmorData.ArmorMaterial.MAIL
	vest.resist_slash = PackedFloat32Array([0.0, 0.55, 0.0, 0.0])
	check_eq(set.hit_material(vest, Unit.Zone.TORSO), UnitSoundSet.Covering.MAIL, "vest torso")
	check_eq(set.hit_material(vest, Unit.Zone.HEAD), UnitSoundSet.Covering.FLESH, "an unprotected head is hit like flesh (no helmet)")
	check_eq(set.hit_material(vest, Unit.Zone.LEGS), UnitSoundSet.Covering.FLESH, "unprotected legs")
	# And the unit really plays the sound of the zone it was struck in.
	_reset()
	var unit := _unit()
	unit.equipment.armor = partial
	unit.hit_received.emit(_hit(unit, Unit.Zone.LEGS, 0))
	var role: SoundRole = _roles().filter(func(r: SoundRole) -> bool: return r.category == SoundRole.Category.IMPACT)[0]
	check(role == _sound_set(unit).impact_role(UnitSoundSet.Covering.MAIL, 0), "a blow on the legs of partial plate rings like mail")
	plays.clear()
	unit.hit_received.emit(_hit(unit, Unit.Zone.TORSO, 0))
	role = _roles().filter(func(r: SoundRole) -> bool: return r.category == SoundRole.Category.IMPACT)[0]
	check(role == _sound_set(unit).impact_role(UnitSoundSet.Covering.PLATE, 0), "and on its torso like plate")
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


func test_a_shield_clash_makes_one_sound_whoever_hears_it() -> bool:
	_reset()
	var low := _unit()
	var high := _unit()
	var set := _sound_set(low)
	# The signal is told to both units of the clash; one sound is played, by the unit with the lower id.
	low.shield_clashed.emit(high, ORIGIN, 1.0)
	high.shield_clashed.emit(low, ORIGIN, 1.0)
	check_eq(plays.size(), 1, "one sound for one clash (two units told)")
	check(plays[0]["role"] == set.block_wood, "wood on wood")
	check(plays[0]["pitch"] < 1.0, "lower and duller than a parry (%.2f)" % plays[0]["pitch"])
	var strong_db: float = plays[0]["volume_db"]
	plays.clear()
	low.shield_clashed.emit(high, ORIGIN, 0.3)
	check(plays[0]["volume_db"] < strong_db - 1.0, "a weak clash is quieter (%.1f dB against %.1f dB)" % [plays[0]["volume_db"], strong_db])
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
	var metal_shield := unit.equipment.shield.duplicate() as ShieldData
	metal_shield.material = ShieldData.ShieldMaterial.METAL
	unit.equipment.shield = metal_shield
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
	var fall_role := set.fall_role(UnitSoundSet.Covering.PLATE)
	await wait_until(func() -> bool: return _roles().has(fall_role))
	check(_roles().has(fall_role), "then the plate body falls")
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
	var count_breaths := func() -> int: return _roles().filter(func(r: SoundRole) -> bool: return r == set.breath).size()
	await wait_until(func() -> bool: return count_breaths.call() >= 3)
	var breaths: int = count_breaths.call()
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
	# Nothing is stolen before it was heard: wait out the minimum age of a voice.
	hub.clock_offset_msec += int(hub.budget.min_voice_age * 1000.0) + 20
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


## Runs the hub's `_process` by hand with a fixed step, `seconds` of game time in all, and returns the deepest
## duck level seen. The engine's own frames would use their real delta (a millisecond on a fast headless run,
## a fraction of a second on a loaded machine): the duck follows time, so a test that waits for frames does
## not measure the same thing twice. Called with no `await` in between, nothing else moves the hub meanwhile.
func _run_duck(seconds: float) -> float:
	var deepest: float = 0.0
	var step: float = 1.0 / 60.0
	hub.set_process(false)
	for i: int in int(ceil(seconds / step)):
		hub._process(step)
		deepest = minf(deepest, hub.duck_level_db())
	return deepest


func test_a_strong_hit_ducks_the_ambience_and_releases() -> bool:
	_reset()
	var attacker := _unit()
	var target := _unit()
	var ambient := AudioServer.get_bus_index(&"Ambient")
	var amplify := AudioServer.get_bus_effect(ambient, 0) as AudioEffectAmplify
	var info := _hit(target, Unit.Zone.TORSO, 0, Unit.AttackKind.HEAVY)
	hub.set_process(false)
	attacker.hit_landed.emit(info)
	var deepest := _run_duck(0.2) # the attack takes (6 dB / 80 dB/s) 75 ms, the hold lasts 250 ms
	check(deepest < -1.0 and amplify.volume_db < -1.0, "the ambience is ducked (%.2f dB)" % deepest)
	check(deepest >= hub.budget.duck_db_heavy - 0.01, "not deeper than the budget allows")
	_run_duck(hub.budget.duck_hold + hub.budget.duck_release + 0.5)
	check_eq(amplify.volume_db, 0.0, "released afterwards")
	check_eq(hub.duck_level_db(), 0.0, "(the hub is back at rest)")
	# A hit far from the listener does not duck.
	hub.listener_override = ORIGIN + Vector3(300.0, 0.0, 0.0)
	attacker.hit_landed.emit(info)
	check_eq(_run_duck(0.5), 0.0, "a far hit leaves the ambience alone")
	check_eq(amplify.volume_db, 0.0, "and so does the bus")
	# The same hit near the listener ducks (so the check above could fail).
	hub.listener_override = ORIGIN
	attacker.hit_landed.emit(info)
	check(_run_duck(0.2) < -1.0, "the same hit, close, does duck")
	_run_duck(hub.budget.duck_hold + hub.budget.duck_release + 0.5)
	hub.listener_override = ORIGIN
	return true


func test_a_voice_too_young_is_not_stolen() -> bool:
	hub.stop_all()
	hub.listener_override = ORIGIN
	var set := sounds
	var cap := hub.cap(SoundRole.Category.FOOTSTEP)
	for i: int in cap:
		hub.request(set.step_grass, ORIGIN + Vector3(float(i) + 5.0, 0.0, 0.0))
	var protected_before: int = hub.stats[SoundRole.Category.FOOTSTEP]["protected"]
	check(hub.request(set.step_grass, ORIGIN) == null, "a much closer step cannot cut a sound that has just started")
	check_eq(hub.stats[SoundRole.Category.FOOTSTEP]["protected"] - protected_before, 1, "and the refusal is counted as protected")
	hub.clock_offset_msec += int(hub.budget.min_voice_age * 1000.0) + 20
	check(hub.request(set.step_grass, ORIGIN) != null, "once the sounds are old enough it steals")
	hub.stop_all()
	return true


func test_a_voice_is_silenced_only_by_its_owner() -> bool:
	hub.stop_all()
	hub.listener_override = ORIGIN
	var set := sounds
	var a := Node.new()
	var b := Node.new()
	var cap := hub.cap(SoundRole.Category.VOICE)
	check(hub.request(set.breath, ORIGIN, 0.0, 1.0, false, 0.0, a) != null, "a breathes")
	for i: int in cap - 1:
		hub.request(set.death, ORIGIN + Vector3(float(i), 0.0, 0.0), 0.0, 1.0, false, 0.0, b)
	check_eq(hub.active_count(SoundRole.Category.VOICE), cap, "the voice pool is full")
	hub.clock_offset_msec += int(hub.budget.min_voice_age * 1000.0) + 20
	check(hub.request(set.death, ORIGIN, 0.0, 1.0, false, 0.0, b) != null, "b's cry steals a's breath")
	hub.stop_owned(a, SoundRole.Category.VOICE)
	check_eq(hub.active_count(SoundRole.Category.VOICE), cap, "a owns nothing any more: nothing of b is cut")
	hub.stop_owned(b, SoundRole.Category.VOICE)
	check_eq(hub.active_count(SoundRole.Category.VOICE), 0, "b's sounds stop with b")
	a.free()
	b.free()
	return true


func test_a_dying_unit_cuts_its_breath_and_its_cry() -> bool:
	_reset()
	var unit := _unit()
	var set := _sound_set(unit)
	unit.hit_received.emit(_hit(unit, Unit.Zone.TORSO, 0))
	unit.exhausted.emit()
	check_eq(hub.active_count(SoundRole.Category.VOICE), 2, "a pain cry and a breath are playing")
	plays.clear()
	unit.combat.kill()
	check_eq(hub.active_count(SoundRole.Category.VOICE), 1, "when it dies only the death cry is left")
	check(_roles().has(set.death), "which is the death cry")
	check(not _roles().has(set.breath), "no breath after death")
	return true


func test_the_hub_is_found_again_after_it_was_freed() -> bool:
	_reset()
	var unit := _unit()
	var audio := unit.get_node("Audio") as UnitAudio
	var old := hub
	check(audio.hub == old, "the unit knows the hub")
	old.queue_free()
	check(CombatAudio.of(tree) != old, "a hub queued for deletion is not handed out any more")
	check(audio.hub != old, "and the unit resolves the new one on demand")
	hub = CombatAudio.of(tree)
	await tree.process_frame
	await tree.process_frame
	check(not is_instance_valid(old), "the old hub is gone")
	check(is_instance_valid(hub) and hub.is_inside_tree(), "the new hub is in the tree")
	check(CombatAudio.of(tree) == hub, "everybody shares it")
	hub.played.connect(_on_played)
	hub.listener_override = ORIGIN
	plays.clear()
	unit.footstep.emit(0)
	check_eq(plays.size(), 1, "the unit plays through the new hub, no dead reference")
	check(audio.hub == hub, "it holds the new hub")
	return true


func test_a_scene_change_silences_the_battlefield() -> bool:
	hub.stop_all()
	hub.listener_override = ORIGIN
	check(hub.request(sounds.step_grass, ORIGIN) != null, "a sound plays")
	check(hub.active_count(SoundRole.Category.FOOTSTEP) > 0, "it is playing")
	var scene := PackedScene.new()
	var template := Node.new()
	scene.pack(template)
	template.free()
	tree.change_scene_to_packed(scene)
	await tree.process_frame
	await tree.process_frame
	check_eq(hub.active_count(SoundRole.Category.FOOTSTEP), 0, "the new scene does not inherit the sounds of the old one")
	if tree.current_scene != null:
		tree.current_scene.queue_free()
		tree.current_scene = null
	return true


# --- Local player, own actions, placement ---------------------------------------------------------------

func test_the_local_player_hears_their_own_voice_louder() -> bool:
	_reset()
	var set := sounds
	var levels: Array[Dictionary] = []
	for local: bool in [false, true]:
		var unit := _unit(LocalController.new() if local else null)
		var own := _sound_set(unit)
		own.jump_voice_chance = 1.0
		var level := {}
		unit.jumped.emit()
		level["jump"] = _level_of(own.jump_voice)
		plays.clear()
		unit.attack_started.emit(Unit.AttackKind.HEAVY, 0)
		unit.combat.attack_kind = Unit.AttackKind.HEAVY
		unit.combat_state_changed.emit(Unit.CombatState.ACTIVE)
		level["effort"] = _level_of(own.effort_heavy)
		plays.clear()
		unit.hit_received.emit(_hit(unit, Unit.Zone.TORSO, 0))
		level["pain"] = _level_of(own.pain)
		plays.clear()
		unit.combat.kill()
		level["death"] = _level_of(own.death)
		levels.append(level)
	for kind: String in ["jump", "effort", "pain", "death"]:
		check_eq(snappedf(float(levels[1][kind]) - float(levels[0][kind]), 0.001), set.local_voice_db, "the local %s voice is %.1f dB louder" % [kind, set.local_voice_db])
	return true


func _impacts() -> Array:
	return plays.filter(func(p: Dictionary) -> bool: return (p["role"] as SoundRole).category == SoundRole.Category.IMPACT)


func _level_of(role: SoundRole) -> float:
	for play: Dictionary in plays:
		if play["role"] == role:
			return play["volume_db"]
	check(false, "the role was played")
	return 0.0


func test_hits_given_or_taken_by_the_local_player_are_local_and_win_the_pool() -> bool:
	_reset()
	var local_unit := _unit(LocalController.new())
	var victim := _unit()
	var bystander := _unit()
	var other := _unit()
	# Given by the local player.
	var info := _hit(victim, Unit.Zone.TORSO, 0)
	info.attacker = local_unit
	victim.hit_received.emit(info)
	check(_impacts().size() > 0 and _impacts().all(func(p: Dictionary) -> bool: return p["local"]), "a hit given by the local player is local")
	plays.clear()
	victim.blocked.emit(info)
	check(_impacts().size() > 0 and _impacts().all(func(p: Dictionary) -> bool: return p["local"]), "a parry of the local player's blow is local")
	# Taken by the local player.
	plays.clear()
	local_unit.hit_received.emit(_hit(local_unit, Unit.Zone.TORSO, 0))
	check(_impacts().size() > 0 and _impacts().all(func(p: Dictionary) -> bool: return p["local"]), "a hit taken by the local player is local")
	# Neither.
	plays.clear()
	var between := _hit(bystander, Unit.Zone.TORSO, 0)
	between.attacker = other
	bystander.hit_received.emit(between)
	check(_impacts().size() > 0 and _impacts().all(func(p: Dictionary) -> bool: return not p["local"]), "a fight between two others is not local")
	# The flag carries the priority: with the impact pool full of killing blows, only the local hit gets in.
	hub.stop_all()
	var cap := hub.cap(SoundRole.Category.IMPACT)
	for i: int in cap:
		hub.request(sounds.kill, ORIGIN + Vector3(0.5 * float(i), 0.0, 0.0))
	hub.clock_offset_msec += int(hub.budget.min_voice_age * 1000.0) + 20
	var dropped_before: int = hub.stats[SoundRole.Category.IMPACT]["dropped"]
	plays.clear()
	bystander.hit_received.emit(between)
	check_eq(hub.stats[SoundRole.Category.IMPACT]["dropped"] - dropped_before, 1, "an ordinary hit is refused by a full pool of killing blows")
	plays.clear()
	victim.hit_received.emit(info)
	check(plays.size() > 0 and plays[0]["local"], "the local player's hit gets in (+%d priority)" % int(hub.budget.local_player_bonus))
	return true


func test_a_body_does_not_fall_after_the_unit_was_respawned() -> bool:
	_reset()
	var unit := _unit()
	_wear(unit, "plate_full")
	var set := _sound_set(unit)
	set.body_fall_delay = 0.1
	var fall := set.fall_role(UnitSoundSet.Covering.PLATE)
	unit.combat.kill()
	unit.respawn(unit.global_transform)
	await tree.create_timer(0.3).timeout
	check(not _roles().has(fall), "respawned before the body hit the ground: no fall")
	# Dies again right after: the fall belongs to the second death only.
	unit.combat.kill()
	unit.respawn(unit.global_transform)
	unit.combat.kill()
	await tree.create_timer(0.3).timeout
	check_eq(_roles().filter(func(r: SoundRole) -> bool: return r == fall).size(), 1, "one body, one fall")
	return true


func test_a_held_attack_that_becomes_heavy_shifts_the_gear() -> bool:
	_reset()
	var unit := _unit()
	_wear(unit, "mail")
	var audio := unit.get_node("Audio") as UnitAudio
	var set := _sound_set(unit)
	check_eq(unit.attack_upgraded.get_connections().filter(func(c: Dictionary) -> bool: return (c["callable"] as Callable).get_object() == audio).size(), 1, "the audio listens to attack_upgraded once")
	unit.attack_upgraded.emit(Unit.AttackKind.HEAVY)
	check_eq(plays.size(), 1, "one rustle, whatever the number of connections")
	check(plays[0]["role"] == set.rustle_mail, "mail rustles")
	check(absf(plays[0]["pitch"] - set.upgrade_rustle_pitch) < 0.001, "lower, for the heavy blow")
	plays.clear()
	_wear(unit, "")
	unit.attack_upgraded.emit(Unit.AttackKind.HEAVY)
	check_eq(plays.size(), 0, "no gear, no rustle")
	_wear(unit, "mail")
	unit.combat.kill()
	plays.clear()
	unit.attack_upgraded.emit(Unit.AttackKind.HEAVY)
	check_eq(plays.size(), 0, "a dead unit makes no sound")
	return true


func test_placement_and_levels_come_from_the_sound_set() -> bool:
	_reset()
	var unit := _unit()
	_wear(unit, "mail")
	var set := _sound_set(unit)
	set.head_height = 3.0
	set.chest_height = 2.0
	set.weapon_height = 2.5
	set.fallen_body_height = 0.7
	set.step_rustle_height = 1.5
	set.jump_voice_chance = 1.0
	set.effort_light_chance = 0.0
	var base := unit.global_position
	unit.jumped.emit()
	for play: Dictionary in plays:
		if play["role"] == set.jump_voice:
			check(is_equal_approx(play["position"].y - base.y, 3.0), "the voice comes from the head height of the set")
		elif play["role"] == set.rustle_mail:
			check(is_equal_approx(play["position"].y - base.y, 2.0), "the rustle from the chest height")
	plays.clear()
	unit.combat_state_changed.emit(Unit.CombatState.ACTIVE)
	check(is_equal_approx(plays[0]["position"].y - base.y, 2.5), "the swing from the weapon height")
	plays.clear()
	unit.combat_state_changed.emit(Unit.CombatState.DODGING)
	var dodge_rustle: float = _level_of(set.rustle_mail)
	plays.clear()
	unit.attack_started.emit(Unit.AttackKind.LIGHT, 0)
	var press_rustle: float = _level_of(set.rustle_mail)
	check_eq(snappedf(dodge_rustle - press_rustle, 0.001), set.dodge_rustle_db - set.attack_rustle_db, "dodge and attack-press rustle levels are the set's")
	plays.clear()
	unit.landed.emit(set.land_min_speed)
	check_eq(snappedf(_level_of(set.land) - set.land.volume_db, 0.001), set.land_soft_db, "the softest landing is land_soft_db under nominal")
	plays.clear()
	unit.footstep.emit(0)
	unit.footstep.emit(1)
	for play: Dictionary in plays:
		if play["role"] == set.rustle_mail:
			check(is_equal_approx(play["position"].y - base.y, 1.5), "the step rustle at its height")
	plays.clear()
	set.body_fall_delay = 0.05
	unit.combat.kill()
	var mail_fall := set.fall_role(UnitSoundSet.Covering.MAIL)
	check(await wait_until(func() -> bool: return _roles().has(mail_fall)), "the mail body falls")
	for play: Dictionary in plays:
		if play["role"] == mail_fall:
			check(is_equal_approx(play["position"].y - base.y, 0.7), "the fallen body at its height")
	return true


# --- The real simulation ------------------------------------------------------------------------------

## Two real units: the attacker swings once at tick 2, the opponent stands or blocks, with `health`.
## Returns what the sound system did, counted by role.
func _real_duel(health: float, blocks: bool) -> Dictionary:
	# The units of the previous duel must be gone (queue_free would leave their raised shields in the way).
	for unit: Unit in _spawned:
		if is_instance_valid(unit):
			unit.free()
	_spawned.clear()
	_reset()
	_lane += 1
	var origin := ORIGIN + Vector3(float(_lane % 10) * 0.8, 0.0, float(_lane / 10) * 0.8)
	var stats := UnitStats.new()
	stats.max_health = health
	var attacker := fx.spawn(origin, 0.0, 4500 + _lane * 2, ScriptedController.new().attack(2), 0)
	var script := ScriptedController.new().block(0, true) if blocks else ScriptedController.new()
	var opponent := fx.spawn(origin + Vector3(0.0, 0.0, -1.4), PI, 4501 + _lane * 2, script, 1, stats)
	_spawned.append(attacker)
	_spawned.append(opponent)
	for unit: Unit in [attacker, opponent]:
		(unit.get_node("Audio") as UnitAudio).sound_set = sounds
	var seen := {"hit_received": 0, "blocked": 0, "lethal": 0, "died": 0}
	opponent.hit_received.connect(func(info: HitInfo) -> void:
		seen["hit_received"] += 1
		seen["blocked"] += 1 if info.blocked else 0
		seen["lethal"] += 1 if info.lethal else 0)
	opponent.died.connect(func(_info: HitInfo) -> void: seen["died"] += 1)
	plays.clear()
	var units: Array[Unit] = [attacker, opponent]
	fx.step(units, 45)
	var counts := {"impact": 0, "pain": 0, "kill": 0, "death": 0, "block": 0, "seen": seen}
	for play: Dictionary in plays:
		var role: SoundRole = play["role"]
		counts["impact"] += 1 if role.category == SoundRole.Category.IMPACT else 0
		counts["pain"] += 1 if role == sounds.pain else 0
		counts["kill"] += 1 if role == sounds.kill else 0
		counts["death"] += 1 if role == sounds.death else 0
		counts["block"] += 1 if (role == sounds.block_wood or role == sounds.block_metal) else 0
	return counts


func test_a_duel_in_the_real_simulation_sounds_right_in_the_four_cases() -> bool:
	# 1. Hit, the victim survives: the impact and a pain cry.
	var hit := _real_duel(100.0, false)
	check_eq(hit["seen"]["hit_received"], 1, "case 1: the victim was hit once")
	check_eq(hit["seen"]["blocked"] + hit["seen"]["lethal"], 0, "case 1: not parried, not lethal")
	check_eq([hit["impact"], hit["block"], hit["kill"], hit["pain"], hit["death"]], [1, 0, 0, 1, 0], "case 1: one impact, one pain cry, nothing else")
	# 2. Parried: the shield sound alone.
	var parried := _real_duel(100.0, true)
	check_eq(parried["seen"]["hit_received"], 1, "case 2: the parried blow was reported once")
	check_eq(parried["seen"]["blocked"], 1, "case 2: it was blocked")
	check_eq([parried["impact"], parried["block"], parried["kill"], parried["pain"], parried["death"]], [1, 1, 0, 0, 0], "case 2: the shield sound only (no armor impact, no cry)")
	# 3. Lethal: impact + killing thud + death cry, no pain cry.
	var lethal := _real_duel(10.0, false)
	check_eq(lethal["seen"]["died"], 1, "case 3: the victim died")
	check_eq([lethal["impact"], lethal["block"], lethal["kill"], lethal["pain"], lethal["death"]], [2, 0, 1, 0, 1], "case 3: impact + kill thud, death cry, no pain")
	# 4. Parried but lethal: played once, by the armor impact and the kill thud, no shield sound.
	var parried_lethal := _real_duel(1.0, true)
	check_eq(parried_lethal["seen"]["blocked"], 1, "case 4: the blow was blocked")
	check_eq(parried_lethal["seen"]["died"], 1, "case 4: and still killed")
	check_eq([parried_lethal["impact"], parried_lethal["block"], parried_lethal["kill"], parried_lethal["pain"], parried_lethal["death"]], [2, 0, 1, 0, 1], "case 4: impact + kill thud, death cry, no shield sound, no pain")
	return true


# --- The prepared files -----------------------------------------------------------------------------------

## 16-bit mono PCM of a WAV file of the project, as floats, and its sample rate.
func _pcm(path: String) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(path)
	check(bytes.size() > 44, "%s is readable" % path)
	var rate := bytes.decode_u32(24)
	var at := 12
	var samples := PackedFloat32Array()
	while at + 8 <= bytes.size():
		var size := bytes.decode_u32(at + 4)
		if bytes.slice(at, at + 4).get_string_from_ascii() == "data":
			for i: int in size / 2:
				samples.append(float(bytes.decode_s16(at + 8 + i * 2)) / 32768.0)
			break
		at += 8 + size + (size & 1)
	return {"samples": samples, "rate": rate}


func _rms_db(samples: PackedFloat32Array, from: int, to: int) -> float:
	var sum := 0.0
	for i: int in range(from, mini(to, samples.size())):
		sum += samples[i] * samples[i]
	return 10.0 * log(sum / float(maxi(1, to - from)) + 1e-14) / log(10.0)


func _loudest_window_db(samples: PackedFloat32Array, window: int) -> float:
	var loudest := -200.0
	for from: int in range(0, maxi(1, samples.size() - window), maxi(1, window / 2)):
		loudest = maxf(loudest, _rms_db(samples, from, from + window))
	return loudest


func test_the_breaths_are_short_and_start_and_end_in_silence() -> bool:
	for name: String in BREATH_FILES:
		var pcm := _pcm("%s/voice/%s.wav" % [AUDIO_DIR, name])
		var samples: PackedFloat32Array = pcm["samples"]
		var rate: int = pcm["rate"]
		var peak_window := _loudest_window_db(samples, rate / 20)
		check(float(samples.size()) / float(rate) < 0.6, "%s is a tight cut, not a second of room tone (%.2f s)" % [name, float(samples.size()) / float(rate)])
		check(_rms_db(samples, 0, rate / 100) < peak_window - 30.0, "%s starts at least 30 dB under its breath" % name)
		check(_rms_db(samples, samples.size() - rate / 100, samples.size()) < peak_window - 30.0, "%s ends at least 30 dB under its breath" % name)
	return true


func test_the_metal_parries_strike_at_once() -> bool:
	for i: int in range(1, 5):
		var pcm := _pcm("%s/impact/block_metal_%02d.wav" % [AUDIO_DIR, i])
		var samples: PackedFloat32Array = pcm["samples"]
		var rate: int = pcm["rate"]
		var loudest := 0
		for n: int in samples.size():
			if absf(samples[n]) > absf(samples[loudest]):
				loudest = n
		check(float(loudest) / float(rate) < 0.04, "block_metal_%02d strikes within 40 ms of its start (got %d ms)" % [i, int(1000.0 * float(loudest) / float(rate))])
	return true


func test_the_earth_step_ends_with_a_fade_not_a_cut() -> bool:
	var pcm := _pcm("%s/step/earth_05.wav" % AUDIO_DIR)
	var samples: PackedFloat32Array = pcm["samples"]
	var rate: int = pcm["rate"]
	check(_rms_db(samples, samples.size() - rate / 100, samples.size()) < _loudest_window_db(samples, rate / 50) - 20.0, "the last 10 ms of earth_05 are 20 dB under its body")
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
		# A round is a twentieth of a second of battle: sounds get old enough to be stolen as time goes by.
		hub.clock_offset_msec += 50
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
