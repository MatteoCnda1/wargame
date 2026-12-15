extends TestSuite
## Phase 2b, weapons-in-hand (step 2): the modelled sword and shield on the mannequin, a rondache (round) or an ecu (pointed) at the choice of the
## data of the soldier. What is drawn is what the simulation hits: the shape of the solid follows the shield, the guard covers the head with both,
## the blade of the model is the blade that was baked.

const ROUND := "res://game/data/combat/round_shield.tres"
const HEATER := "res://game/data/combat/scutcheon_shield.tres"
const STATS_ROUND := "res://game/data/units/infantry_stats.tres"
const STATS_HEATER := "res://game/data/units/infantry_scutcheon_stats.tres"
const SWORD := "res://game/data/combat/arming_sword.tres"
const WEAPON_SCENE := "res://assets/models/weapons/%s/%s.tscn"

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = false
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()
	ProjectileSystem.reset()


func _origin() -> Vector3:
	_lane += 1
	ProjectileSystem.reset()
	return Vector3(-900.0 + 30.0 * float(_lane % 60), 0.0, 400.0)


func _stats(path: String) -> UnitStats:
	var stats := (load(path) as UnitStats).duplicate() as UnitStats
	stats.max_health = 1.0e9
	return stats


func _model(id: String) -> WeaponModel:
	return (load(WEAPON_SCENE % [id, id]) as PackedScene).instantiate() as WeaponModel


## The silhouette of a shield model seen from the front, from the convex hull of its collision shape: [x, y] in the frame of the face centre.
func _hull_points(id: String, shield: ShieldData) -> PackedVector2Array:
	var model := _model(id)
	var points := PackedVector2Array()
	for shape_node in model.collision_shapes():
		if shape_node.name != &"Shield":
			continue
		for point: Vector3 in (shape_node.shape as ConvexPolygonShape3D).points:
			points.append(Vector2(point.x - shield.face_in_model.x, point.y - shield.face_in_model.y))
	model.free()
	return Geometry2D.convex_hull(points)


func _area(polygon: PackedVector2Array) -> float:
	var sum := 0.0
	for i: int in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		sum += a.x * b.y - b.x * a.y
	return absf(sum) * 0.5


# --- Which shield: read from the data --------------------------------------------------------------------------------

func test_the_shield_of_a_soldier_is_read_from_its_data() -> bool:
	var round_data := load(ROUND) as ShieldData
	var heater_data := load(HEATER) as ShieldData
	check_eq(round_data.model_id, &"shield_round", "the rondache names its model")
	check_eq(heater_data.model_id, &"shield_heater", "the ecu names its model")
	check((load(STATS_ROUND) as UnitStats).shield == null, "the standard infantry leaves the choice to the Equipment of the scene (the rondache)")
	check_eq((load(STATS_HEATER) as UnitStats).shield, heater_data, "the infantry of the ecu names the ecu in its stats")
	for case: Array in [[STATS_ROUND, &"shield_round", true], [STATS_HEATER, &"shield_heater", false]]:
		var unit := fx.spawn(_origin(), 0.0, 4000 + _lane, null, 0, _stats(case[0]))
		var visual := unit.visual as UnitVisual
		check_eq(unit.equipment.shield.model_id, case[1], "%s: the unit carries %s" % [case[0], case[1]])
		check_eq(visual._shield_id, case[1], "%s: and shows it" % case[0])
		check_eq(visual._shield_model.weapon_id, case[1], "%s: the model on the arm is the one of the data" % case[0])
		check_eq(unit.solid.edges.is_empty(), case[2], "%s: the solid is %s" % [case[0], "an ellipse" if case[2] else "a polygon"])
		check_eq(visual._sword_id, &"arming_sword", "%s: the sword is the modelled one" % case[0])
		check(unit.setup_errors.is_empty(), "%s: no setup error (%s)" % [case[0], unit.setup_errors])
		unit.free()
	return true


# --- The shape of the solid ------------------------------------------------------------------------------------------

func test_the_outline_of_the_pointed_shield_is_convex_and_the_shape_of_the_model() -> bool:
	var heater := load(HEATER) as ShieldData
	var outline := heater.outline
	check(outline.size() >= 8, "the outline has %d points" % outline.size())
	# Counter-clockwise and convex: every turn is to the left.
	var convex := true
	for i: int in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var c := outline[(i + 2) % outline.size()]
		if (b - a).cross(c - b) < -0.000001:
			convex = false
	check(convex, "convex and counter-clockwise")
	var box := Rect2(outline[0], Vector2.ZERO)
	for point: Vector2 in outline:
		box = box.expand(point)
	check(absf(box.size.x - heater.width) < 0.001 and absf(box.size.y - heater.height) < 0.001, "its box is width x height (%.4f x %.4f)" % [box.size.x, box.size.y])
	check(absf(box.get_center().x) < 0.001 and absf(box.get_center().y) < 0.001, "centred on the face (%s)" % box.get_center())
	# The model: its mesh box is the box of the shield, and the hull of its collision is inside the outline, a little less large (the rim).
	var model := _model("shield_heater")
	var mesh_box := model.lod_aabb(0)
	check(absf(mesh_box.size.x - heater.width) < 0.002 and absf(mesh_box.size.y - heater.height) < 0.002, "the box of the mesh of the model is the shield (%s)" % mesh_box.size)
	check(absf((mesh_box.position.y + mesh_box.size.y * 0.5) - heater.face_in_model.y) < 0.002, "its face centre is the middle of the box of the mesh")
	model.free()
	var hull := _hull_points("shield_heater", heater)
	# The shapes are told apart by the part they share with the hull of the model (intersection over union), not by their areas (an ellipse of
	# the same box has about the same area as the shield: it is the corners at the top and the point at the bottom that it does not have).
	var ellipse := PackedVector2Array()
	for i: int in 96:
		var angle := TAU * float(i) / 96.0
		ellipse.append(Vector2(cos(angle) * heater.width * 0.5, sin(angle) * heater.height * 0.5))
	var overlap := func(shape: PackedVector2Array) -> float:
		var common := 0.0
		for piece: PackedVector2Array in Geometry2D.intersect_polygons(shape, hull):
			common += _area(piece)
		return common / (_area(shape) + _area(hull) - common)
	var outline_iou: float = overlap.call(outline)
	var ellipse_iou: float = overlap.call(ellipse)
	check(outline_iou > 0.90, "the outline and the hull of the model share %.1f %% of their union" % (outline_iou * 100.0))
	check(ellipse_iou < outline_iou - 0.05, "the ellipse of the same box shares only %.1f %%: the shape is the point of the shield, not a disc" % (ellipse_iou * 100.0))
	var hull_area := _area(hull)
	var outline_area := _area(outline)
	var ellipse_area := _area(ellipse)
	# No point of the hull is farther than the rim from the outline (the outline is the silhouette drawn, a little over the hull of the collision).
	var worst := 0.0
	for point: Vector2 in hull:
		var inside := Geometry2D.is_point_in_polygon(point, outline)
		var nearest := 1.0e9
		for i: int in outline.size():
			var closest := Geometry2D.get_closest_point_to_segment(point, outline[i], outline[(i + 1) % outline.size()])
			nearest = minf(nearest, point.distance_to(closest))
		worst = maxf(worst, 0.0 if inside else nearest)
	check(worst < 0.012, "the hull of the model never leaves the outline by more than 1.2 cm (%.2f cm)" % (worst * 100.0))
	print("pointed shield: outline area %.4f m2, hull %.4f m2, ellipse %.4f m2; overlap with the hull: outline %.1f %%, ellipse %.1f %%; hull out of the outline by %.2f cm" % [outline_area, hull_area, ellipse_area, outline_iou * 100.0, ellipse_iou * 100.0, worst * 100.0])
	return true


func test_the_hold_offset_is_the_difference_of_the_grips_of_the_two_models() -> bool:
	var round_data := load(ROUND) as ShieldData
	var heater := load(HEATER) as ShieldData
	var round_model := _model("shield_round")
	var heater_model := _model("shield_heater")
	var round_grip := round_model.marker(&"Grip").position - round_data.face_in_model
	var heater_grip := heater_model.marker(&"Grip").position - heater.face_in_model
	var expected := round_grip - heater_grip
	check(heater.hold_offset.distance_to(expected) < 0.002, "ecu hold_offset %s is the difference of the grips %s" % [heater.hold_offset, expected])
	check_eq(round_data.hold_offset, Vector3.ZERO, "the rondache is the reference")
	var tuning := load("res://game/data/visual/unit_visual_tuning.tres") as UnitVisualTuning
	check(tuning.shield_hold_point.distance_to(round_grip) < 0.002, "the hold point of the tuning is the grip of the rondache (%s against %s)" % [tuning.shield_hold_point, round_grip])
	round_model.free()
	heater_model.free()
	return true


## Whether an arrow along z through the point (dx, dy) of the face of the raised shield of `unit` is stopped by the shield.
func _arrow_through(unit: Unit, dx: float, dy: float) -> bool:
	var solid := unit.solid
	var local_from := Vector3(solid.position.x + dx, solid.position.y + dy, -(solid.position.z + 2.0))
	var local_to := Vector3(solid.position.x + dx, solid.position.y + dy, -(solid.position.z - 0.5))
	return ProjectileSystem.shield_hit_fraction(unit, unit.to_global(local_from), unit.to_global(local_to), 0.0) >= 0.0


func _raised(path: String, ellipse: bool = false) -> Unit:
	var stats := _stats(path)
	if ellipse:
		var flat := stats.shield.duplicate() as ShieldData
		flat.outline = PackedVector2Array()
		stats.shield = flat
	var unit := fx.spawn(_origin(), 0.0, 4100 + _lane, ScriptedController.new().block(0, true), 0, stats)
	fx.step([unit] as Array[Unit], 90)
	return unit


func test_the_solid_of_the_pointed_shield_has_its_corners_and_its_point_not_the_ellipse() -> bool:
	var heater := _raised(STATS_HEATER)
	var flat := _raised(STATS_HEATER, true)
	check(heater.solid.position.distance_to(flat.solid.position) < 0.001, "same pose for the polygon and for the ellipse of the same box")
	# The upper corner: on the shield, off the ellipse.
	check(_arrow_through(heater, 0.24, 0.35), "an arrow at the upper corner of the ecu is stopped (the top is as wide as the shield)")
	check(not _arrow_through(flat, 0.24, 0.35), "...an ellipse of the same box lets it through")
	# The flank near the point: off the shield, in the ellipse.
	check(not _arrow_through(heater, 0.15, -0.31), "an arrow at the side of the point of the ecu goes by (the shield narrows to the point)")
	check(_arrow_through(flat, 0.15, -0.31), "...the ellipse would have stopped it")
	# What both have: the middle, and the point itself; and neither goes beyond its box.
	check(_arrow_through(heater, 0.0, 0.0) and _arrow_through(heater, 0.0, -0.37), "the middle and the point are solid")
	check(not _arrow_through(heater, 0.0, -0.40) and not _arrow_through(heater, 0.28, 0.0) and not _arrow_through(heater, 0.0, 0.40), "and nothing is solid beyond the outline")
	var round_unit := _raised(STATS_ROUND)
	check(_arrow_through(round_unit, 0.0, 0.31) and not _arrow_through(round_unit, 0.25, 0.25), "the rondache stays a disc (its edge is hit at 0.31 m, its corner at 0.35 m is not)")
	for unit: Unit in [heater, flat, round_unit]:
		unit.free()
	return true


func test_a_blade_follows_the_shape_of_the_shield_as_an_arrow_does() -> bool:
	# The blade is stopped by the same outline: a segment through the plane of the face at the upper corner meets the ecu, not the ellipse.
	var heater := _raised(STATS_HEATER)
	var flat := _raised(STATS_HEATER, true)
	var results: Array[bool] = []
	for unit: Unit in [heater, flat]:
		var solid := unit.solid
		ProjectileSystem.shield_frame(solid, MeleeSweep._frame)
		var guard := Vector3(solid.position.x + 0.24, solid.position.y + 0.35, -(solid.position.z + 0.5))
		var tip := Vector3(solid.position.x + 0.24, solid.position.y + 0.35, -(solid.position.z - 0.5))
		results.append(MeleeSweep._shield_contact(guard, tip, solid, 0.0) >= 0.0)
		var low_guard := Vector3(solid.position.x + 0.15, solid.position.y - 0.31, -(solid.position.z + 0.5))
		var low_tip := Vector3(solid.position.x + 0.15, solid.position.y - 0.31, -(solid.position.z - 0.5))
		results.append(MeleeSweep._shield_contact(low_guard, low_tip, solid, 0.0) >= 0.0)
	check(results[0] and not results[1], "ecu: the upper corner is hit, the flank of the point is not")
	check(not results[2] and results[3], "ellipse: the opposite")
	heater.free()
	flat.free()
	return true


# --- The high guard, with each shield --------------------------------------------------------------------------------

## What the target saw of a heavy blow at its raised shield, from `distance`: [HitInfo].
func _heavy_blow(stats_path: String, visual: String, distance: float, lod: int = 0) -> Array[HitInfo]:
	var origin := _origin()
	var attacker_script := ScriptedController.new().attack(2, 45)
	var target_script := ScriptedController.new().block(0, true)
	var target_stats := _stats(stats_path)
	var attacker: Unit
	var target: Unit
	match visual:
		"none":
			attacker = UnitSpawner.spawn_without_visual(fx.root, origin, 0.0, 10 + _lane * 2, 0, attacker_script, 0, false)
			target = UnitSpawner.spawn_without_visual(fx.root, origin + Vector3(0.0, 0.0, -distance), PI, 11 + _lane * 2, 1, target_script, 0, false, target_stats)
		"greybox":
			attacker = UnitSpawner.spawn(fx.root, origin, 0.0, 10 + _lane * 2, 0, attacker_script, 0, false, null, UnitSpawner.GREYBOX_SCENE)
			target = UnitSpawner.spawn(fx.root, origin + Vector3(0.0, 0.0, -distance), PI, 11 + _lane * 2, 1, target_script, 0, false, target_stats, UnitSpawner.GREYBOX_SCENE)
		_:
			attacker = fx.spawn(origin, 0.0, 10 + _lane * 2, attacker_script, 0)
			target = fx.spawn(origin + Vector3(0.0, 0.0, -distance), PI, 11 + _lane * 2, target_script, 1, target_stats)
			(attacker.visual as UnitVisual).set_animation_lod(lod)
			(target.visual as UnitVisual).set_animation_lod(lod)
	var received: Array[HitInfo] = []
	target.hit_received.connect(func(info: HitInfo) -> void: received.append(info))
	fx.step([attacker, target] as Array[Unit], 80)
	attacker.free()
	target.free()
	return received


func test_the_high_guard_stops_the_heavy_blow_from_the_front_with_each_shield() -> bool:
	for stats_path: String in [STATS_ROUND, STATS_HEATER]:
		for visual: String in ["greybox", "mannequin", "none"]:
			for distance: float in [0.8, 1.1, 1.4]:
				var seen := _heavy_blow(stats_path, visual, distance)
				var label := "%s, %s, %.1f m" % [stats_path.get_file().get_basename(), visual, distance]
				check(not seen.is_empty(), "%s: the heavy blow lands on something" % label)
				if not seen.is_empty():
					check(seen[0].blocked and seen[0].zone != Unit.Zone.HEAD, "%s: the raised shield stops it, the head is not touched (blocked %s, zone %d)" % [label, seen[0].blocked, seen[0].zone])
	for stats_path: String in [STATS_ROUND, STATS_HEATER]:
		var low := _heavy_blow(stats_path, "mannequin", 1.1, 2)
		check(not low.is_empty() and low[0].blocked, "%s: and at animation level 2" % stats_path.get_file().get_basename())
	return true


func test_the_top_of_the_raised_shield_is_at_the_height_of_the_guard_for_each_shield() -> bool:
	# The window found by the lot baked-blades: the top at 1.71 m (1.69 lets the heavy blow touch the skull, above 1.72 the light one goes under).
	for path: String in [STATS_ROUND, STATS_HEATER]:
		var unit := _raised(path)
		var top: float = unit.solid.position.y + unit.solid.half_height * cos(deg_to_rad(unit.solid.pitch_degrees))
		check(absf(top - 1.71) < 0.015, "%s: the top of the raised shield is %.3f m (1.71 m)" % [path.get_file().get_basename(), top])
		unit.free()
	return true


func test_the_drawn_shield_is_the_solid_one_in_guard_for_each_shield() -> bool:
	# What is seen is what is hit: the drawn face (the node of the shield) against the solid of the simulation, raised.
	for path: String in [STATS_ROUND, STATS_HEATER]:
		var unit := _raised(path)
		var visual := unit.visual as UnitVisual
		var local := unit.global_transform.affine_inverse() * visual._shield_node.global_transform
		var centre := Vector3(local.origin.x, local.origin.y, -local.origin.z)
		var normal := local.basis * Vector3(0.0, 0.0, 1.0)
		var gap := centre.distance_to(unit.solid.position)
		var angle := rad_to_deg(Vector3(normal.x, normal.y, -normal.z).angle_to(Vector3(0.0, 0.0, 1.0)))
		check(gap < 0.05, "%s: the drawn centre is %.1f cm from the solid one" % [path.get_file().get_basename(), gap * 100.0])
		check(angle < 4.0, "%s: the drawn face is %.1f degrees from the solid one" % [path.get_file().get_basename(), angle])
		var top_drawn: float = (local * Vector3(0.0, unit.solid.half_height, 0.0)).y
		print("%s guard: drawn centre %.1f cm from the solid one, face %.1f degrees, drawn top %.3f m" % [path.get_file().get_basename(), gap * 100.0, angle, top_drawn])
		unit.free()
	return true


# --- The sword and the baked blade -----------------------------------------------------------------------------------

func test_the_data_of_the_sword_is_the_model_of_the_sword() -> bool:
	var weapon := load(SWORD) as WeaponData
	var model := _model("arming_sword")
	check_eq(weapon.model_id, &"arming_sword", "the data names the model")
	var guard: Vector3 = model.marker(&"TraceGuard").position
	var tip: Vector3 = model.marker(&"TraceTip").position
	check(absf(guard.y - weapon.grip_length) < 0.002, "the guard of the model (%.1f cm) is the grip length of the data (%.1f cm)" % [guard.y * 100.0, weapon.grip_length * 100.0])
	check(absf(tip.y - (weapon.grip_length + weapon.blade_length)) < 0.002, "the tip of the model (%.1f cm) is the guard plus the blade of the data (%.1f cm)" % [tip.y * 100.0, (weapon.grip_length + weapon.blade_length) * 100.0])
	var mesh_tip := model.lod_aabb(0).end.y
	var gap := absf(mesh_tip - (weapon.grip_length + weapon.blade_length))
	check(gap < 0.006, "what is seen of the blade ends %.2f cm from where the simulation puts the tip" % (gap * 100.0))
	# The crossguard of the mesh is at the guard of the data.
	var guard_hull: Rect2 = Rect2()
	for shape_node in model.collision_shapes():
		if shape_node.name == &"Guard":
			var points: PackedVector3Array = (shape_node.shape as ConvexPolygonShape3D).points
			var low := 1.0e9
			var high := -1.0e9
			for point: Vector3 in points:
				low = minf(low, point.y)
				high = maxf(high, point.y)
			guard_hull = Rect2(0.0, low, 0.0, high - low)
	check(absf(guard_hull.position.y + guard_hull.size.y * 0.5 - weapon.grip_length) < 0.01, "the crossguard of the model is centred on the guard of the data")
	print("sword: model guard %.2f cm, marker tip %.2f cm, mesh tip %.2f cm; data guard %.2f cm, tip %.2f cm (greybox: 20 / 110 cm)" % [guard.y * 100.0, tip.y * 100.0, mesh_tip * 100.0, weapon.grip_length * 100.0, (weapon.grip_length + weapon.blade_length) * 100.0])
	model.free()
	return true


func test_the_baked_blade_is_the_blade_of_the_model_on_screen() -> bool:
	var weapon := load(SWORD) as WeaponData
	var bake := weapon.baked_blows
	check(absf(bake.grip_length - weapon.grip_length) < 0.00001 and absf(bake.blade_length - weapon.blade_length) < 0.00001, "the bake was made with the lengths of the data (%.3f, %.3f)" % [bake.grip_length, bake.blade_length])
	var blow := bake.blow(Unit.AttackKind.LIGHT, 0)
	var origin := _origin()
	var unit := fx.spawn(origin, 0.0, 4200 + _lane, ScriptedController.new().attack(2), 0)
	var visual := unit.visual as UnitVisual
	var units: Array[Unit] = [unit]
	var worst_tip := 0.0
	var worst_guard := 0.0
	var worst_visible := 0.0
	var seen := 0
	var mesh_tip: float = visual._sword.lod_aabb(0).end.y
	for i: int in 60:
		fx.step(units, 1)
		if unit.combat_state == Unit.CombatState.ACTIVE and unit.combat.state_ticks < blow.active_ticks:
			var sample := (unit.combat.state_ticks + 1) * blow.samples_per_tick
			var local := unit.global_transform.affine_inverse()
			# The tip the simulation uses is the baked axis at the length of the data; the one on screen is the end of the mesh of the blade.
			var visible_tip: Vector3 = local * (visual._sword.global_transform * Vector3(0.0, mesh_tip, 0.0))
			var reach_tip: Vector3 = blow.grip[sample] + blow.axis[sample] * (weapon.grip_length + weapon.blade_length)
			var reach_guard: Vector3 = blow.grip[sample] + blow.axis[sample] * weapon.grip_length
			worst_tip = maxf(worst_tip, reach_tip.distance_to(blow.tip[sample]))
			worst_guard = maxf(worst_guard, reach_guard.distance_to(blow.guard[sample]))
			worst_visible = maxf(worst_visible, visible_tip.distance_to(reach_tip))
			seen += 1
	check_eq(seen, blow.active_ticks, "every active tick was compared")
	check(worst_tip < 0.005 and worst_guard < 0.005, "the tip and the guard the simulation builds are the baked ones (%.2f and %.2f cm)" % [worst_tip * 100.0, worst_guard * 100.0])
	check(worst_visible < 0.008, "and the end of the blade on screen is where the simulation has its tip, within 0.8 cm (%.2f cm)" % (worst_visible * 100.0))
	print("real blade against the baked one: tip %.2f cm, guard %.2f cm, visible blade end against the simulated tip %.2f cm at most over %d ticks" % [worst_tip * 100.0, worst_guard * 100.0, worst_visible * 100.0, seen])
	unit.free()
	return true


func test_the_reach_of_the_real_sword_is_shorter_than_the_grey_one() -> bool:
	# The model is 13.5 cm shorter than the grey sword (96.5 cm against 110): a duel at the old distance is no longer touched.
	var weapon := load(SWORD) as WeaponData
	var reach: float = weapon.grip_length + weapon.blade_length
	check(reach > 0.95 and reach < 0.98, "the sword reaches %.3f m from the pommel (the historical sword: 0.88 to 1.06 m)" % reach)
	return true


# --- Colours, levels of detail, fade ---------------------------------------------------------------------------------

func test_the_army_colours_and_the_blazon_are_parameters_of_the_shield() -> bool:
	var palette := load("res://game/data/visual/army_palette.tres") as ArmyPalette
	var seen: Array = []
	for army: int in [0, 1]:
		var unit := fx.spawn(_origin(), 0.0, 4300 + _lane, null, army, _stats(STATS_HEATER))
		var model: WeaponModel = (unit.visual as UnitVisual)._shield_model
		var lod: MeshInstance3D = model.lod(0)
		var field: Color = lod.get_instance_shader_parameter(&"army_color")
		var charge: Color = lod.get_instance_shader_parameter(&"blazon_color")
		var cell: float = lod.get_instance_shader_parameter(&"blazon_cell")
		check(field.is_equal_approx(palette.color_for(army)), "army %d: the field is the colour of the army" % army)
		check(charge.is_equal_approx(palette.charge_color_for(army)) and int(cell) == palette.charge_cell_for(army), "army %d: the charge and its colour are the army's" % army)
		for level: int in 3:
			check((model.lod(level)).get_instance_shader_parameter(&"army_color") == field, "army %d: level %d has the same field" % [army, level])
		seen.append([field, cell])
		unit.free()
	check(seen[0][0] != seen[1][0], "two armies, two colours")
	return true


func test_the_models_of_a_soldier_have_three_levels_of_detail_by_distance() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 4400 + _lane, null, 0, _stats(STATS_HEATER))
	var visual := unit.visual as UnitVisual
	for pair: Array in [[visual._sword as WeaponModel, "sword"], [visual._shield_model, "shield"]]:
		var model: WeaponModel = pair[0]
		var counts: Array[int] = []
		for level: int in 3:
			counts.append(model.triangle_count(level))
		check(counts[0] > counts[1] and counts[1] > counts[2] and counts[2] > 0, "%s: %s triangles" % [pair[1], counts])
		check(model.lod(0).visibility_range_end > 0.0 and model.lod(2).visibility_range_begin > 0.0 and model.lod(1).visibility_range_begin == model.lod(0).visibility_range_end,
				"%s: the levels take over from one another by distance" % pair[1])
	check(visual._sword.get_node_or_null("Collision") == null and visual._shield_model.get_node_or_null("Collision") == null, "a soldier's weapons carry no collision body (the simulation owns the collision)")
	unit.free()
	return true


func test_the_proximity_fade_reaches_the_weapons_and_never_the_head() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 4500 + _lane, null, 0, _stats(STATS_HEATER))
	var visual := unit.visual as UnitVisual
	var tuning: UnitVisualTuning = visual.tuning
	# The weapons fade near the camera, by the parameters of the shader, in the third person and in the first.
	for socket_name: StringName in [&"weapon_r", &"shield_l"]:
		var meshes := visual.get_socket(socket_name).find_children("*", "MeshInstance3D", true, false)
		check(not meshes.is_empty(), "%s has meshes" % socket_name)
		for node: Node in meshes:
			var mesh_instance := node as MeshInstance3D
			for surface: int in mesh_instance.mesh.get_surface_count():
				var material := mesh_instance.get_active_material(surface) as ShaderMaterial
				check(material != null and ProximityFade.shader_fades(material), "%s: every surface has the fade of the weapon shaders" % socket_name)
				if material != null:
					check(absf(float(material.get_shader_parameter(&"proximity_fade_min")) - tuning.fade_min_distance) < 0.0001, "%s: the minimum of the tuning" % socket_name)
					check(float(material.get_shader_parameter(&"proximity_fade_max")) > 0.0, "%s: switched on" % socket_name)
	# The head: no weapon fade or dither is ever put on the skeleton, and in the aim view the camera is farther from the head than the fade reaches.
	var skeleton := visual.get_skeleton()
	for node: Node in skeleton.find_children("*", "MeshInstance3D", true, false):
		if visual.get_socket(&"weapon_r").is_ancestor_of(node) or visual.get_socket(&"shield_l").is_ancestor_of(node):
			continue
		for surface: int in (node as MeshInstance3D).mesh.get_surface_count():
			var material := (node as MeshInstance3D).get_active_material(surface)
			check(not (material is ShaderMaterial), "the body (head included) keeps its own material, no weapon shader")
	visual.set_aim_view(true)
	for node: Node in skeleton.find_children("*", "MeshInstance3D", true, false):
		if visual.get_socket(&"weapon_r").is_ancestor_of(node) or visual.get_socket(&"shield_l").is_ancestor_of(node):
			continue
		for surface: int in (node as MeshInstance3D).mesh.get_surface_count():
			var material := (node as MeshInstance3D).get_active_material(surface) as BaseMaterial3D
			check(material != null and material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED, "in the aim view the body, head included, is not dithered or made transparent")
	visual.set_aim_view(false)
	var camera := load("res://game/data/camera/unit_camera.tres") as UnitCameraSettings
	check(camera.aim_head_clearance > tuning.fade_max_distance, "the aim camera stays %.2f m from the head, beyond the %.2f m of the proximity fade" % [camera.aim_head_clearance, tuning.fade_max_distance])
	unit.free()
	return true


func test_the_shield_on_the_back_is_dithered_to_the_tuned_opacity_in_the_aim_for_each_shield() -> bool:
	for path: String in [STATS_ROUND, STATS_HEATER]:
		var archer := fx.spawn(_origin(), 0.0, 4600 + _lane, ScriptedController.new().look(0, 0.0).block(0, true), 0, _stats(path))
		archer.equipment.slot = Unit.WeaponSlot.BOW
		archer.ranged.reset()
		archer.solid.reset()
		var visual := archer.visual as UnitVisual
		visual._set_shield_slung(true)
		visual.set_aim_view(true)
		for i: int in 30:
			visual._process(1.0 / 60.0)
		var tuned: float = visual.tuning.aimed_slung_shield_opacity
		var found := 0
		for node: Node in visual._shield_node.find_children("*", "MeshInstance3D", true, false):
			var value: Variant = (node as MeshInstance3D).get_instance_shader_parameter(&"dither_opacity")
			if value != null:
				found += 1
				check(absf(float(value) - tuned) < 0.01, "%s: %s is at %.2f" % [path.get_file().get_basename(), node.name, tuned])
		check(found >= 3, "%s: the three levels of the shield are dithered (%d)" % [path.get_file().get_basename(), found])
		visual.set_aim_view(false)
		for i: int in 30:
			visual._process(1.0 / 60.0)
		for node: Node in visual._shield_node.find_children("*", "MeshInstance3D", true, false):
			var opacity: Variant = (node as MeshInstance3D).get_instance_shader_parameter(&"dither_opacity")
			check(opacity == null or absf(float(opacity) - 1.0) < 0.001, "%s: opaque again out of the aim" % path.get_file().get_basename())
		archer.free()
	return true


# --- The hands -------------------------------------------------------------------------------------------------------

func test_the_sword_is_gripped_by_the_hand_on_the_grip_of_the_model() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 4700 + _lane, null, 0, _stats(STATS_ROUND))
	var visual := unit.visual as UnitVisual
	fx.step([unit] as Array[Unit], 5)
	var skeleton := visual.get_skeleton()
	var hand := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightHand")).origin
	var grip: Vector3 = (visual._sword as WeaponModel).marker(&"Grip").global_position
	check(hand.distance_to(grip) < 0.09, "the grip of the sword is at the hand (%.1f cm from the wrist)" % (hand.distance_to(grip) * 100.0))
	unit.free()
	return true
