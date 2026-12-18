extends TestSuite
## The MPFB2 body of the soldiers (lot `mpfb2-body`): the body is there on every unit (player and bots), its height and its skin come from a
## seed (and only a seed), the three levels of detail have the triangles and the ranges they were built for, one material per part,
## single sided, the clothes take the colour of the army and the skin does not, the sockets stay at the scale of the weapons.

const PROFILE_PATH := "res://game/data/visual/soldier_body_profile.tres"
const REPORT_PATH := "res://assets/models/characters/mpfb/soldier_body_report.json"
## What the project asked for (GDD 14, the brief of the lot): the average height and its spread.
const AVERAGE_HEIGHT := 1.72
const SPREAD := 0.06
## A whole soldier, armour included, is 20 000 to 30 000 triangles at level 0 (the brief); the naked body with its clothes must leave room.
const LOD0_BUDGET := 14000

var fx: Phase2Fixture
var profile: SoldierBodyProfile
var _spot: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.grey_shield = true
	await fx.setup(tree)
	profile = load(PROFILE_PATH) as SoldierBodyProfile


func after_all() -> void:
	await fx.teardown()


func _unit(army_id: int = 0, unit_id: int = -1) -> Unit:
	_spot += 1
	return fx.spawn(Vector3(-1500.0 + float(_spot) * 6.0, 0.0, -900.0), 0.0, 5000 + _spot if unit_id < 0 else unit_id, null, army_id)


func _body(unit: Unit) -> SoldierBody:
	return (unit.visual as UnitVisual)._model as SoldierBody


func _triangles(mesh_instance: MeshInstance3D) -> int:
	var total: int = 0
	for surface: int in mesh_instance.mesh.get_surface_count():
		var arrays: Array = mesh_instance.mesh.surface_get_arrays(surface)
		total += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return total


func test_the_height_comes_from_the_seed_alone_and_stays_within_six_centimetres() -> bool:
	var sum: float = 0.0
	var sum_squares: float = 0.0
	var count: int = 4000
	var lowest: float = 9.0
	var highest: float = 0.0
	for id: int in count:
		var h: float = profile.height_for(id)
		check_eq(h, profile.height_for(id), "the same soldier is always the same height (%d)" % id)
		sum += h
		sum_squares += h * h
		lowest = minf(lowest, h)
		highest = maxf(highest, h)
	var mean: float = sum / float(count)
	var deviation: float = sqrt(sum_squares / float(count) - mean * mean)
	check(absf(mean - AVERAGE_HEIGHT) < 0.002, "the average soldier is 1.72 m (%.4f)" % mean)
	check(lowest >= AVERAGE_HEIGHT - SPREAD - 0.0001 and highest <= AVERAGE_HEIGHT + SPREAD + 0.0001, "never more than 6 cm from the average (%.3f to %.3f)" % [lowest, highest])
	check(lowest < AVERAGE_HEIGHT - 0.05 and highest > AVERAGE_HEIGHT + 0.05, "and the spread is used (%.3f to %.3f)" % [lowest, highest])
	var at_limit: int = 0
	for id: int in count:
		if absf(profile.height_for(id) - AVERAGE_HEIGHT) > SPREAD - 0.0005:
			at_limit += 1
	check(at_limit < count / 200, "nobody is piled up at the limit: the draws beyond it are drawn again, not cut (%d of %d within 0.5 mm of it)" % [at_limit, count])
	check(deviation > 0.025 and deviation < 0.035, "standard deviation about 3 cm (%.4f)" % deviation)
	var different: int = 0
	for id: int in 200:
		if not is_equal_approx(profile.height_for(id, 0), profile.height_for(id, 1)):
			different += 1
	check(different > 190, "another battle seed, another crowd (%d of 200 differ)" % different)
	return true


func test_the_skin_comes_from_the_seed_and_follows_the_weights() -> bool:
	var counts: Array[int] = []
	counts.resize(profile.skins.size())
	var draws: int = 12000
	for id: int in draws:
		var skin: int = profile.skin_for(id)
		if id < 200:
			check_eq(skin, profile.skin_for(id), "the same soldier has the same skin (%d)" % id)
		counts[skin] += 1
	var total_weight: float = 0.0
	for w: float in profile.skin_weights:
		total_weight += w
	check_eq(profile.skin_weights.size(), profile.skins.size(), "a weight for each skin")
	check(profile.skins.size() >= 10, "ten skins or more (%d)" % profile.skins.size())
	for i: int in profile.skins.size():
		var expected: float = float(draws) * profile.skin_weights[i] / total_weight
		check(absf(float(counts[i]) - expected) < 5.0 * sqrt(expected) + 1.0, "skin %d is drawn as often as its weight says (%d for %.0f)" % [i, counts[i], expected])
		check((profile.skins[i] as BaseMaterial3D).albedo_texture != null, "skin %d has its texture" % i)
	var independent: int = 0
	for id: int in 400:
		if (profile.height_for(id) > AVERAGE_HEIGHT) == (profile.skin_for(id) % 2 == 0):
			independent += 1
	check(independent > 140 and independent < 260, "the height and the skin are drawn apart (%d of 400 agree)" % independent)
	return true


func test_every_unit_has_the_mpfb_body_with_its_own_height_and_skin() -> bool:
	var seen_skins: Dictionary = {}
	var seen_heights: Dictionary = {}
	for k: int in 24:
		var unit: Unit = _unit(0, 7000 + k)
		var body: SoldierBody = _body(unit)
		check(body != null, "unit %d has a SoldierBody" % unit.unit_id)
		check_eq(body.skin_index, profile.skin_for(unit.unit_id), "the skin of unit %d" % unit.unit_id)
		check(is_equal_approx(body.height, profile.height_for(unit.unit_id)), "the height of unit %d" % unit.unit_id)
		check(is_equal_approx(body.scale.x, body.height / profile.base_height) and is_equal_approx(body.scale.y, body.scale.x) and is_equal_approx(body.scale.z, body.scale.x), "the model is scaled uniformly by its height")
		var skin: MeshInstance3D = body.mesh_of("Body", 0)
		check(skin.get_surface_override_material(0) == profile.skins[body.skin_index] or ProximityFade.original_of(skin.get_active_material(0)) == profile.skins[body.skin_index], "the skin of unit %d is on its body" % unit.unit_id)
		seen_skins[body.skin_index] = true
		seen_heights[snappedf(body.height, 0.01)] = true
		unit.free()
	check(seen_skins.size() >= 5, "a squad has several skins (%d)" % seen_skins.size())
	check(seen_heights.size() >= 5, "and several heights (%d)" % seen_heights.size())
	return true


func test_the_mesh_is_the_height_of_the_soldier_to_the_millimetre() -> bool:
	for id: int in [11, 12, 13, 14, 15, 16]:
		var unit: Unit = _unit(0, id)
		var body: SoldierBody = _body(unit)
		var skeleton: Skeleton3D = (unit.visual as UnitVisual).get_skeleton()
		var box: AABB = body.mesh_of("Body", 0).get_aabb()
		var head_top: float = box.position.y + box.size.y
		# The AABB of a skinned mesh in model space: the head of the T pose (arms along X) is the top, the soles are at 0.
		check(absf(head_top * body.scale.x - body.height) < 0.004, "unit %d: the head is at %.3f m, the soldier is %.3f m" % [id, head_top * body.scale.x, body.height])
		check(absf(box.position.y) < 0.004, "the soles are on the ground (%.4f)" % box.position.y)
		check(skeleton != null, "a skeleton")
		unit.free()
	return true


func test_the_levels_of_detail_are_there_light_and_in_range() -> bool:
	var unit: Unit = _unit()
	var body: SoldierBody = _body(unit)
	var report: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REPORT_PATH))
	var previous: Dictionary = {}
	for level: int in 3:
		var now: Dictionary = {}
		for part: String in ["Body", "Cloth"]:
			var mesh: MeshInstance3D = body.mesh_of(part, level)
			check(mesh != null, "%s level %d exists" % [part, level])
			now[part] = _triangles(mesh)
			check_eq(now[part], int(report["lods"]["%sLod%d" % [part, level]]["triangles"]), "%s level %d: the report of the build says the same triangles" % [part, level])
			check_eq(mesh.mesh.get_surface_count(), 1, "%s level %d: one material" % [part, level])
			if not previous.is_empty():
				check(now[part] < previous[part], "%s: level %d is lighter than level %d (%d < %d)" % [part, level, level - 1, now[part], previous[part]])
		previous = now
	var lod0: int = _triangles(body.mesh_of("Body", 0)) + _triangles(body.mesh_of("Cloth", 0)) + _triangles(body.mesh_of("Face", 0))
	check(lod0 <= LOD0_BUDGET, "level 0 of the naked soldier leaves room for the armour (%d <= %d triangles)" % [lod0, LOD0_BUDGET])
	check(_triangles(body.mesh_of("Body", 2)) + _triangles(body.mesh_of("Cloth", 2)) < 2500, "level 2 is under 2 500 triangles")
	check(body.mesh_of("Face", 2) == null and body.mesh_of("Face", 1) != null, "the face parts have two levels, the eyes alone at the second")
	check(_triangles(body.mesh_of("Face", 1)) <= 200, "level 1 of the face is the eyes")
	# The ranges: level n+1 begins where level n ends, with the same margin; the last one has no end.
	var first: float = profile.lod_distances[0]
	var second: float = profile.lod_distances[1]
	for part: String in ["Body", "Cloth"]:
		check_eq(body.mesh_of(part, 0).visibility_range_end, first, "%s 0 ends where %s 1 begins" % [part, part])
		check_eq(body.mesh_of(part, 1).visibility_range_begin, first, "%s 1 begins" % part)
		check_eq(body.mesh_of(part, 1).visibility_range_end, second, "%s 1 ends" % part)
		check_eq(body.mesh_of(part, 2).visibility_range_begin, second, "%s 2 begins" % part)
		check_eq(body.mesh_of(part, 2).visibility_range_end, 0.0, "%s 2 has no end" % part)
		check_eq(body.mesh_of(part, 1).visibility_range_begin_margin, profile.lod_margin, "%s 1 margin" % part)
	check_eq(body.mesh_of("Face", 1).visibility_range_end, second, "the eyes stop with level 1")
	check_eq(body.level_at(5.0), 0, "5 m: level 0")
	check_eq(body.level_at(20.0), 1, "20 m: level 1")
	check_eq(body.level_at(60.0), 2, "60 m: level 2")
	unit.free()
	return true


func test_three_materials_single_sided_and_the_face_parts_share_one_atlas() -> bool:
	var unit: Unit = _unit()
	var body: SoldierBody = _body(unit)
	var materials: Dictionary = {}
	for part: String in ["Body", "Cloth", "Face"]:
		var mesh: MeshInstance3D = body.mesh_of(part, 0)
		var material := ProximityFade.original_of(ArmyTint.original_of(mesh.get_active_material(0))) as BaseMaterial3D
		check(material != null, "%s has a standard material" % part)
		check_eq(material.cull_mode, BaseMaterial3D.CULL_BACK, "%s is single sided" % part)
		materials[material] = part
	check_eq(materials.size(), 3, "skin, clothes and face: three materials in all (not six double sided ones)")
	var face := ProximityFade.original_of(ArmyTint.original_of(body.mesh_of("Face", 0).get_active_material(0))) as BaseMaterial3D
	var atlas: Texture2D = face.albedo_texture
	check(atlas != null and atlas.get_width() == 2048 and atlas.get_height() == 1024, "one 2048 x 1024 atlas for the eyes, the brows, the lashes, the teeth and the tongue")
	check_eq(face.transparency, BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, "the lashes and the brows are cut out, not blended")
	check_eq(body.mesh_of("Face", 1).get_active_material(0) == body.mesh_of("Face", 0).get_active_material(0), true, "both levels of the face use the same material")
	var skin := ProximityFade.original_of(ArmyTint.original_of(body.mesh_of("Body", 0).get_active_material(0))) as BaseMaterial3D
	check(skin.albedo_texture.get_width() == 2048, "2048 skins")
	unit.free()
	return true


func _near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.01 and absf(a.g - b.g) < 0.01 and absf(a.b - b.b) < 0.01


func test_the_clothes_take_the_colour_of_the_army_and_the_skin_does_not() -> bool:
	var palette: ArmyPalette = load("res://game/data/visual/army_palette.tres") as ArmyPalette
	var linen: Color = (load("res://assets/models/characters/mpfb/cloth.tres") as BaseMaterial3D).albedo_color
	var blue: Unit = _unit(0, 8001)
	var red: Unit = _unit(1, 8001) # the same soldier in the other army: the same skin, another shirt
	for level: int in 3:
		var shirt_blue := _body(blue).mesh_of("Cloth", level).get_active_material(0) as BaseMaterial3D
		var shirt_red := _body(red).mesh_of("Cloth", level).get_active_material(0) as BaseMaterial3D
		check(_near(shirt_blue.albedo_color, linen.lerp(palette.color_for(0), palette.body_mix)), "level %d: the shirt of army 0 is the linen with a light dye of its colour" % level)
		check(_near(shirt_red.albedo_color, linen.lerp(palette.color_for(1), palette.body_mix)), "level %d: the shirt of army 1 is the linen with a light dye of its colour" % level)
	var skin_blue := ProximityFade.original_of(_body(blue).mesh_of("Body", 0).get_active_material(0)) as BaseMaterial3D
	var skin_red := ProximityFade.original_of(_body(red).mesh_of("Body", 0).get_active_material(0)) as BaseMaterial3D
	check(skin_blue == skin_red, "the skin is the same material in both armies (untinted)")
	check(skin_blue.albedo_color == Color.WHITE, "and its colour is the texture's own")
	var face := ProximityFade.original_of(_body(blue).mesh_of("Face", 0).get_active_material(0)) as BaseMaterial3D
	check(face.albedo_color == Color.WHITE, "the face is not tinted either")
	for unit: Unit in [blue, red]:
		unit.free()
	return true


func test_a_taller_soldier_holds_the_same_sword_at_the_same_scale() -> bool:
	var best: int = 100
	var worst: int = 100
	for id: int in range(100, 400):
		if profile.height_for(id) > profile.height_for(best):
			best = id
		if profile.height_for(id) < profile.height_for(worst):
			worst = id
	var tallest: Unit = _unit(0, best)
	var shortest: Unit = _unit(0, worst)
	check(profile.height_for(best) - profile.height_for(worst) > 0.09, "two very different soldiers (%.3f and %.3f)" % [profile.height_for(best), profile.height_for(worst)])
	for unit: Unit in [tallest, shortest]:
		unit.simulate_tick()
		var visual: UnitVisual = unit.visual as UnitVisual
		for socket_name: StringName in [&"weapon_r", &"shield_l", &"head"]:
			var scale: Vector3 = visual.get_socket(socket_name).global_transform.basis.get_scale()
			check(absf(scale.x - 1.0) < 0.0005 and absf(scale.y - 1.0) < 0.0005 and absf(scale.z - 1.0) < 0.0005, "unit %d: the socket %s is at the scale of 1 (%s)" % [unit.unit_id, socket_name, scale])
		var tip: Vector3 = visual.get_socket(&"weapon_tip").global_position
		var guard: Vector3 = visual.get_socket(&"weapon_guard").global_position
		check(absf(tip.distance_to(guard) - unit.equipment.weapon.blade_length) < 0.002, "unit %d: the blade is %.3f m long (%.3f)" % [unit.unit_id, unit.equipment.weapon.blade_length, tip.distance_to(guard)])
	# The eyes of the camera follow the height.
	var eyes_tall: float = (tallest.visual as UnitVisual).get_socket(&"head").global_position.y - tallest.global_position.y
	var eyes_short: float = (shortest.visual as UnitVisual).get_socket(&"head").global_position.y - shortest.global_position.y
	check(eyes_tall > eyes_short + 0.07, "the tall soldier sees from higher (%.3f and %.3f m)" % [eyes_tall, eyes_short])
	# 93.7 % of the height standing straight (the T pose); the ready stance of the idle clip lowers them by a few centimetres.
	check(eyes_tall / profile.height_for(best) > 0.87 and eyes_tall / profile.height_for(best) < 0.94, "the eyes are at about 90 %% of the height in the stance of the idle (%.4f)" % (eyes_tall / profile.height_for(best)))
	for unit: Unit in [tallest, shortest]:
		unit.free()
	return true


func test_the_height_changes_the_picture_only_not_the_simulation() -> bool:
	# The same short duel played with every soldier 1.66 m and then 1.78 m: the unit itself is never scaled, the model is, and the digest of what the simulation
	# does (positions, look, health, stamina, state of the two fighters, every tick) is the same.
	var digests: Array[String] = []
	var scales: Array[float] = []
	_spot += 1
	var origin := Vector3(-1500.0, 0.0, -1000.0 + float(_spot) * 8.0)
	for height: float in [1.66, 1.78]:
		var forced := ForcedHeightProfile.new()
		forced.base_height = profile.base_height
		forced.skins = profile.skins
		forced.skin_weights = profile.skin_weights
		forced.face_material = profile.face_material
		forced.cloth_material = profile.cloth_material
		forced.forced_height = height
		var attacker: Unit = fx.spawn(origin, 0.0, 6100, ScriptedController.new().attack(4, 1).attack(80, 45).attack(200, 1), 0)
		var victim: Unit = fx.spawn(origin + Vector3(0.0, 0.0, -1.2), PI, 6200, ScriptedController.new().look(0, PI).block(0, true), 1)
		for unit: Unit in [attacker, victim]:
			_body(unit).profile = forced
			(unit.visual as UnitVisual).bind_unit(unit) # a new soldier: the body takes its height and the zones keep the base one
		scales.append(_body(attacker).scale.x)
		check_eq(attacker.scale, Vector3.ONE, "the unit itself is never scaled (%.2f m)" % height)
		var digest := PackedStringArray()
		var states: Dictionary = {}
		for tick: int in 400:
			fx.step([attacker, victim] as Array[Unit], 1)
			for unit: Unit in [attacker, victim]:
				states[unit.combat.state] = true
				digest.append("%s|%s|%s|%s|%d,%d" % [var_to_str(unit.global_position), unit.look_yaw, unit.health.value, unit.stamina.value, unit.combat.state, unit.combat.state_ticks])
		check(states.size() >= 3, "the duel is a real one: the fighters go through %d combat states" % states.size())
		digests.append("\n".join(digest).sha256_text())
		attacker.free()
		victim.free()
	check(scales[1] > scales[0] * 1.06, "the two bodies have different sizes (%.3f and %.3f)" % [scales[0], scales[1]])
	check_eq(digests[0], digests[1], "the same duel plays the same at 1.66 m and at 1.78 m")
	return true


func test_the_arms_have_the_length_of_a_man_and_rest_in_a_t() -> bool:
	var unit: Unit = _unit(0, 21)
	var body: SoldierBody = _body(unit)
	var skeleton: Skeleton3D = (unit.visual as UnitVisual).get_skeleton()
	var rest := func(bone_name: String) -> Vector3: return skeleton.get_bone_global_rest(skeleton.find_bone(bone_name)).origin
	for side: String in ["Left", "Right"]:
		var shoulder: Vector3 = rest.call(side + "UpperArm")
		var elbow: Vector3 = rest.call(side + "LowerArm")
		var wrist: Vector3 = rest.call(side + "Hand")
		var upper: float = shoulder.distance_to(elbow)
		var forearm: float = elbow.distance_to(wrist)
		# 1.72 m: the upper arm is 0.28 to 0.32 m (0.32 in Winter's tables, 0.25 in the base mesh of MPFB), the forearm 0.24 to 0.27 m.
		check(upper > 0.27 and upper < 0.33, "%s upper arm %.3f m" % [side, upper])
		check(forearm > 0.24 and forearm < 0.275, "%s forearm %.3f m" % [side, forearm])
		# T pose: the arm is straight along X, level with the shoulder, as the humanoid profile of Godot rests.
		check(absf(elbow.y - shoulder.y) < 0.01 and absf(wrist.y - shoulder.y) < 0.01, "%s arm level in the T (%.3f %.3f %.3f)" % [side, shoulder.y, elbow.y, wrist.y])
		check(absf(elbow.z - shoulder.z) < 0.01 and absf(wrist.z - shoulder.z) < 0.01, "%s arm straight in the T" % side)
		# The hanging arm: the fingertips of a 1.72 m man are 0.38 H high, the elbow 0.63 H (anthropometric tables).
		var hanging_elbow: float = shoulder.y - upper
		var hanging_fingers: float = shoulder.y - upper - forearm - 0.19
		check(absf(hanging_elbow / body.profile.base_height - 0.63) < 0.02, "%s elbow at %.3f H when the arm hangs" % [side, hanging_elbow / body.profile.base_height])
		check(absf(hanging_fingers / body.profile.base_height - 0.38) < 0.025, "%s fingertips at %.3f H when the arm hangs" % [side, hanging_fingers / body.profile.base_height])
	unit.free()
	return true


func test_the_body_has_the_bones_of_the_humanoid_profile_and_the_clips_play_on_it() -> bool:
	var unit: Unit = _unit(0, 31)
	var visual: UnitVisual = unit.visual as UnitVisual
	var skeleton: Skeleton3D = visual.get_skeleton()
	var profile_bones := SkeletonProfileHumanoid.new()
	var missing: PackedStringArray = []
	for i: int in profile_bones.bone_size:
		if skeleton.find_bone(profile_bones.get_bone_name(i)) < 0:
			missing.append(profile_bones.get_bone_name(i))
	# The humanoid profile has the two eyes and the jaw; MPFB's game_engine rig has none of them.
	for name_: String in missing:
		check(name_ in ["LeftEye", "RightEye", "Jaw"], "the bone %s of the profile is missing" % name_)
	check_eq(skeleton.get_bone_count(), 53, "53 bones: the rig of MPFB")
	var library: AnimationLibrary = visual.get_node("AnimationPlayer").get_animation_library(&"")
	var lost: int = 0
	for clip_name: StringName in library.get_animation_list():
		var clip: Animation = library.get_animation(clip_name)
		for track: int in clip.get_track_count():
			var path: String = str(clip.track_get_path(track))
			# The finger-tip and toe "leaf" bones of the mannequin's rig have tracks; MPFB's rig has no such bones (they move nothing).
			if path.contains(":") and not path.contains("_leaf_") and skeleton.find_bone(path.get_slice(":", 1)) < 0:
				lost += 1
	check_eq(lost, 0, "every track of the animations finds its bone on the body")
	unit.free()
	return true
