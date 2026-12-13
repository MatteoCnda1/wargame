extends TestSuite
## Phase 2: the weapon trace. Which zone a swing reaches first, how the swept blade is sampled, what
## the visual may add, and what is reported when a unit cannot be hit or cannot hit.

const ACTIVE_STATE := Unit.CombatState.ACTIVE

var fx: Phase2Fixture
var _lane: int = 0


## A visual whose blade lies inside its own torso: without the exclusion of its own hitboxes the
## unit would hit itself.
class InsideBladeVisual extends GreyboxVisual:
	var _inside: Array[Node3D] = []

	func _ready() -> void:
		super()
		for height: float in [1.0, 1.3]:
			var marker := Marker3D.new()
			marker.position = Vector3(0.0, height, 0.0)
			add_child(marker)
			_inside.append(marker)

	func weapon_trace_points() -> Array[Node3D]:
		return _inside


## A visual that gives no trace point at all (the unit can never hit anything).
class NoTraceVisual extends GreyboxVisual:
	func weapon_trace_points() -> Array[Node3D]:
		return []


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = true # these tests measure the greybox geometry; the mannequin has its own tests in test_phase2_visual
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()


func _tough() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	return stats


## Plays `kind` ("light" = the 3-hit chain, "heavy") against a target `distance` away and returns
## the zone of each blow as {combo_index: zone}.
func _zones(kind: String, distance: float, rules: DamageRules = null) -> Dictionary:
	_lane += 1
	var origin := Vector3(-2000.0, 0.0, 0.0) # the units of the previous call are freed: the spot is free
	var script := ScriptedController.new()
	if kind == "light":
		script.attack(2).attack(28).attack(54)
	else:
		script.attack(2, 40)
	var attacker := fx.spawn(origin, 0.0, 10 + _lane, script, 0, _tough())
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -distance), PI, 900 + _lane, DummyController.new(), 1, _tough())
	if rules != null:
		attacker.combat.rules = rules
	# The target stays where it is: this measures the trace, not the shove (HitReactionRules) of the blows it takes.
	var still := HitReactionRules.new()
	still.shove_light = 0.0
	still.shove_heavy = 0.0
	target.combat.reactions = still
	var zones: Dictionary = {}
	attacker.hit_landed.connect(func(info: HitInfo) -> void: zones[info.combo_index] = info.zone)
	var units: Array[Unit] = [attacker, target]
	fx.step(units, 130)
	attacker.free()
	target.free()
	return zones


func _rules(substeps: int, points: int) -> DamageRules:
	var rules := (load("res://game/data/combat/damage_rules.tres") as DamageRules).duplicate() as DamageRules
	rules.trace_substeps = substeps
	rules.trace_points_per_blade = points
	return rules


func test_the_zone_is_the_first_one_the_blade_crosses() -> bool:
	check_eq(_zones("heavy", 1.2), {0: Unit.Zone.HEAD}, "an overhead heavy blow at 1.2 m lands on the head")
	var light := _zones("light", 1.2)
	check_eq(light[2], Unit.Zone.HEAD, "the third light blow (overhead) at 1.2 m lands on the head")
	check_eq(light[0], Unit.Zone.ARMS, "the first light blow, from the right, meets the arm first")
	check_eq(light[1], Unit.Zone.ARMS, "so does the second, from the left")
	return true


func test_the_trace_agrees_with_a_dense_sweep() -> bool:
	var dense := _rules(32, 11)
	var compared := 0
	var different: Array[String] = []
	for kind: String in ["light", "heavy"]:
		for centimetres: int in range(80, 165, 10):
			var distance := float(centimetres) / 100.0
			var production := _zones(kind, distance)
			var reference := _zones(kind, distance, dense)
			check_eq(production.keys().size(), reference.keys().size(), "%s at %.1f m: same number of blows" % [kind, distance])
			for combo: int in reference:
				compared += 1
				if production.get(combo, -1) != reference[combo]:
					different.append("%s %.1f m blow %d" % [kind, distance, combo])
	check(compared >= 36, "enough blows compared (%d)" % compared)
	check_eq(different, [], "the default trace gives the same zone as a 32 sub-step, 11 point sweep")
	return true


func test_a_sparse_trace_does_disagree() -> bool:
	# Guard against a test that cannot fail: one sub-step and two points (the tips and the blade
	# only, like the first version) lands on another zone somewhere.
	var sparse := _rules(1, 2)
	var dense := _rules(32, 11)
	var different := 0
	for kind: String in ["light", "heavy"]:
		for centimetres: int in range(80, 165, 10):
			var distance := float(centimetres) / 100.0
			var a := _zones(kind, distance, sparse)
			var b := _zones(kind, distance, dense)
			for combo: int in b:
				if a.get(combo, -1) != b[combo]:
					different += 1
	check(different > 0, "a 1 sub-step trace misses the true first zone in %d blows" % different)
	return true


func test_the_visual_can_supply_the_intermediate_blades() -> bool:
	var origin := Vector3(-2960.0, 0.0, 0.0)
	var attacker := fx.spawn(origin, 0.0, 30, null, 0, _tough())
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.2), PI, 31, DummyController.new(), 1, _tough())
	var units: Array[Unit] = [attacker, target]
	fx.step(units, 3)
	var combat := attacker.combat
	var high := Vector3(0.0, 3.0, -1.2) + origin
	var head_blade_guard := Vector3(-0.5, 1.62, -1.2) + origin
	var head_blade_tip := Vector3(0.5, 1.62, -1.2) + origin
	var zones: Array[int] = []
	attacker.hit_landed.connect(func(info: HitInfo) -> void: zones.append(info.zone))
	# The blade starts and ends high above the target: a straight interpolation never goes near the head.
	for supplied: bool in [false, true]:
		zones.clear()
		combat._hit_set.clear()
		combat._swing_guard = high
		combat._swing_tip = high + Vector3(0.0, 0.9, 0.0)
		combat._swing_valid = true
		combat._swing_first_trace = true
		combat._cur_guard = high + Vector3(0.0, 0.0, 0.3)
		combat._cur_tip = high + Vector3(0.0, 0.9, 0.3)
		combat._cur_valid = true
		combat.attack_kind = Unit.AttackKind.LIGHT
		var high_guard := high
		var high_tip := high + Vector3(0.0, 0.9, 0.0)
		# The visual's samples: the blade dips to the head in the middle of the tick.
		combat._cur_samples = PackedVector3Array([high_guard, high_tip, head_blade_guard, head_blade_tip, high_guard, high_tip]) if supplied else PackedVector3Array()
		combat._sweep()
		check_eq(CombatResolver.pending_count(), 1 if supplied else 0, "samples %s: the blow is %s" % ["given" if supplied else "absent", "detected" if supplied else "missed"])
		CombatResolver.end_tick()
		check_eq(zones, [Unit.Zone.HEAD] if supplied else [], "samples %s: zone of the blow" % ("given" if supplied else "absent"))
	for unit: Unit in units:
		unit.free()
	return true


func test_the_greybox_blades_follow_the_real_arc() -> bool:
	var unit := fx.spawn(Vector3(-2970.0, 0.0, 0.0), 0.0, 40, ScriptedController.new().attack(2), 0, _tough())
	var units: Array[Unit] = [unit]
	var checked := false
	for i: int in 30:
		fx.step(units)
		if unit.combat_state == ACTIVE_STATE and unit.state_progress > 0.3:
			var samples := unit.weapon_blade_samples(3)
			check_eq(samples.size(), 6, "three blades, a guard and a tip each")
			var points := unit.weapon_trace_points()
			var tip_now := points[1].global_position
			for blade: int in 3:
				var guard := samples[blade * 2]
				var tip := samples[blade * 2 + 1]
				check(absf(guard.distance_to(tip) - 0.9) < 0.005, "intermediate blade %d keeps the blade length" % blade)
			# The previous blade of the tick, the three samples and the current one move steadily.
			var tips: Array[Vector3] = [samples[1], samples[3], samples[5], tip_now]
			var steps: Array[float] = []
			for k: int in range(1, tips.size()):
				steps.append(tips[k - 1].distance_to(tips[k]))
			check(steps[0] > 0.0 and absf(steps[0] - steps[1]) < steps[0] * 0.6, "the samples are spread along the motion (%s)" % [steps])
			checked = true
			break
	check(checked, "an active swing was sampled")
	unit.free()
	return true


func test_blade_interpolation_turns_instead_of_cutting_the_corner() -> bool:
	var guard := Vector3.ZERO
	# A blade pointing forward (-Z) turns to point right (+X): its middle is at 45 degrees, one blade long.
	var middle := UnitCombat.interpolate_blade(guard, Vector3(0.0, 0.0, -1.0), guard, Vector3(1.0, 0.0, 0.0), 0.5)
	check(absf(middle[0].length()) < 0.0001, "the guard stays")
	check(absf(middle[1].length() - 1.0) < 0.001, "the blade keeps its length (a straight lerp would shrink it to 0.71)")
	check(absf(middle[1].x - sin(PI / 4.0)) < 0.001 and absf(middle[1].z + cos(PI / 4.0)) < 0.001, "and points half way")
	return true


func _spawn_with_visual(script: GDScript, origin: Vector3, unit_id: int, controller: UnitController = null) -> Unit:
	var unit := UnitSpawner.GREYBOX_SCENE.instantiate() as Unit
	unit.auto_tick = false
	unit.unit_id = unit_id
	unit.position = origin
	if script != null:
		unit.get_node("Visual").set_script(script)
	fx.root.add_child(unit)
	if controller != null:
		unit.set_controller(controller)
	return unit


func test_a_unit_never_hits_itself() -> bool:
	var unit := _spawn_with_visual(InsideBladeVisual, Vector3(-2980.0, 0.0, 0.0), 50, ScriptedController.new().attack(2).attack(28))
	var landed: Array[HitInfo] = []
	unit.hit_landed.connect(func(info: HitInfo) -> void: landed.append(info))
	var units: Array[Unit] = [unit]
	fx.step(units, 80)
	check_eq(landed.size(), 0, "a blade inside the unit's own body hits nothing")
	check_eq(unit.health_value, 100.0, "no damage to itself")
	unit.free()
	return true


func test_units_without_hitboxes_or_trace_points_are_reported() -> bool:
	Unit.report_setup_errors = false
	var no_visual := UnitSpawner.GREYBOX_SCENE.instantiate() as Unit
	no_visual.auto_tick = false
	no_visual.get_node("Visual").set_script(null)
	fx.root.add_child(no_visual)
	var errors := no_visual.setup_errors
	var joined := " | ".join(errors)
	check(errors.size() >= 3, "a visual without any interface is reported many times (%s)" % joined)
	check(joined.contains("no Hitbox"), "no hitbox: the unit cannot be hit")
	check(joined.contains("get_socket"), "no get_socket")
	check(joined.contains("weapon_trace_points"), "no trace points: the unit cannot hit")
	no_visual.free()
	var blind := _spawn_with_visual(NoTraceVisual, Vector3(-2940.0, 0.0, 0.0), 61, ScriptedController.new().attack(2))
	var victim := _spawn_with_visual(null, Vector3(-2940.0, 0.0, -1.0), 62)
	victim.rotation.y = PI
	var blind_errors := " | ".join(blind.setup_errors)
	check(blind_errors.contains("weapon_trace_points"), "a unit whose visual gives no trace points says so (%s)" % blind_errors)
	var units: Array[Unit] = [blind, victim]
	fx.step(units, 60)
	check_eq(victim.health_value, 100.0, "and indeed it never hits")
	for unit: Unit in units:
		unit.free()
	var complete := _spawn_with_visual(null, Vector3(-2930.0, 0.0, 0.0), 63)
	check_eq(complete.setup_errors.size(), 0, "the greybox visual is complete")
	complete.free()
	Unit.report_setup_errors = true
	return true
