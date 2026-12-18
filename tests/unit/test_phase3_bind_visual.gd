extends TestSuite
## Phase 3, the look of the parry and the bind (docs/TECH.md 5.13, step 5): the sword hand holds the authored ward of a guard made with the weapon alone, the
## blade is held through the point of contact in a bind, a shield guard keeps the animation's sword, a burst of sparks per clash (not one per unit), the ring
## and the keys of the bind on the HUD, and the sound of iron once per clash.

const HAND_TOLERANCE := 0.04 # lot `mpfb2-body`: measured 1.2 to 2.0 cm (guard, ward, every tick) at 1.78, 1.72 and 1.66 m, the contacts 0.2 to 0.7 cm: no margin needed over the 4 cm

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	Unit.report_setup_errors = false
	rules = load("res://game/data/combat/parry_rules.tres") as ParryRules
	# A heavy blow on a light guard would carry the parry away: for the look of the bind the blades must hold (restored after).
	_saved_overpower = rules.overpower_ratio
	rules.overpower_ratio = 1000.0


var rules: ParryRules
var _saved_overpower: float = 0.0


func after_all() -> void:
	rules.overpower_ratio = _saved_overpower
	Unit.report_setup_errors = true
	await fx.teardown()


func _origin() -> Vector3:
	_lane += 1
	return Vector3(-1000.0 + float(_lane) * 20.0, 0.0, 0.0)


## `a` swings a heavy blow at `b`, who holds a guard (sword alone unless `shield`); returns [a, b].
func _pair(shield: bool = false) -> Array[Unit]:
	var origin := _origin()
	var ca := BindTestController.new()
	ca.attack_at = 2
	ca.hold = 40
	var cb := BindTestController.new()
	cb.guard = true
	cb.look_yaw = PI
	var a := fx.spawn(origin, 0.0, 10 + _lane * 2, ca, 0)
	var b := fx.spawn(origin + Vector3(0.0, 0.0, -1.6), PI, 11 + _lane * 2, cb, 1)
	if not shield:
		b.equipment.shield = null
	var units: Array[Unit] = [a, b]
	return units


func _free(units: Array[Unit]) -> void:
	for unit: Unit in units:
		unit.free()


func _distance_to_segment(point: Vector3, from: Vector3, to: Vector3) -> float:
	var along := to - from
	var t := clampf((point - from).dot(along) / maxf(along.length_squared(), 0.0001), 0.0, 1.0)
	return point.distance_to(from + along * t)


func test_a_sword_alone_guard_puts_the_blade_on_the_authored_ward() -> bool:
	var pair := _pair()
	var b := pair[1]
	var weapon := b.equipment.weapon
	var visual := b.visual as UnitVisual
	var trace: Array[Node3D] = visual.weapon_trace_points()
	for i: int in 30:
		fx.step([b], 1)
	check_eq(b.combat_state, Unit.CombatState.BLOCKING, "the unit guards")
	var local := b.global_transform.affine_inverse()
	var guard: Vector3 = local * trace[0].global_position
	var tip: Vector3 = local * trace[1].global_position
	var want_guard: Vector3 = weapon.parry_grip + weapon.parry_axis.normalized() * weapon.grip_length
	var want_tip: Vector3 = weapon.parry_grip + weapon.parry_axis.normalized() * (weapon.grip_length + weapon.blade_length)
	check(guard.distance_to(want_guard) < HAND_TOLERANCE, "the guard of the sword is on the ward (%.2f m off)" % guard.distance_to(want_guard))
	check(tip.distance_to(want_tip) < HAND_TOLERANCE * 1.5, "the tip of the sword is on the ward (%.2f m off)" % tip.distance_to(want_tip))
	_free(pair)
	return true


func test_a_shield_guard_keeps_the_animations_sword() -> bool:
	var pair := _pair(true)
	var b := pair[1]
	for i: int in 30:
		fx.step([b], 1)
	check_eq(b.combat_state, Unit.CombatState.BLOCKING, "the unit guards with its shield")
	check_eq(float((b.visual as UnitVisual).get("_ward_weight")), 0.0, "the right arm is the animation's")
	_free(pair)
	return true


func test_the_drawn_sword_stays_the_blade_of_the_simulation_while_the_unit_guards_and_the_blows_come() -> bool:
	# The simulation reads the sword at the end of the tick: the pose of the ward (`_unshift_blade` first, then `_apply_sword_ward`). The blade that is thrown back
	# by a parry is drawn per frame after that (`_process`) and must never be what the next tick reads. Measured at the end of every tick the unit guards (the
	# blow comes at it, and the contact makes the pair bound), with the frames drawn between two ticks.
	var pair := _pair()
	var b := pair[1]
	var weapon := b.equipment.weapon
	var visual := b.visual as UnitVisual
	var trace: Array[Node3D] = visual.weapon_trace_points()
	var checked := 0
	var impacts := 0
	var worst := 0.0
	for i: int in 140:
		fx.step(pair, 1)
		if b.combat_state != Unit.CombatState.BLOCKING and b.combat_state != Unit.CombatState.BLOCK_IMPACT:
			continue
		if b.combat_state == Unit.CombatState.BLOCKING and b.combat.state_ticks < weapon.parry_raise_ticks + 2:
			continue # still being raised
		var local := b.global_transform.affine_inverse()
		var axis := weapon.parry_axis.normalized()
		var tip_at_tick := local * trace[1].global_position
		worst = maxf(worst, maxf((local * trace[0].global_position).distance_to(weapon.parry_grip + axis * weapon.grip_length), tip_at_tick.distance_to(weapon.parry_grip + axis * (weapon.grip_length + weapon.blade_length))))
		checked += 1
		if b.combat_state == Unit.CombatState.BLOCK_IMPACT:
			impacts += 1
		for frame: int in 2:
			visual._process(1.0 / 60.0) # the frames between two ticks draw the rebound
	check(checked > 20, "the guard was held while the blow came (%d ticks, %d in the impact)" % [checked, impacts])
	check(worst < HAND_TOLERANCE, "at the end of every tick the drawn sword is the blade of the simulation (%.3f m at most)" % worst)
	_free(pair)
	return true


func test_the_blade_is_held_through_the_contact_in_a_bind_and_the_state_draws_the_block() -> bool:
	var pair := _pair()
	var a := pair[0]
	var b := pair[1]
	var contact: Array[Vector3] = []
	a.bind_started.connect(func(_other: Unit, point: Vector3) -> void: contact.append(point))
	var trace_a: Array[Node3D] = (a.visual as UnitVisual).weapon_trace_points()
	var trace_b: Array[Node3D] = (b.visual as UnitVisual).weapon_trace_points()
	var held := 0
	var best_a := 9.0
	var best_b := 9.0
	for i: int in 120:
		fx.step(pair, 1)
		if a.combat_state == Unit.CombatState.BOUND and b.combat_state == Unit.CombatState.BOUND and not contact.is_empty():
			held += 1
			if held >= 8:
				best_a = minf(best_a, _distance_to_segment(contact[0], trace_a[0].global_position, trace_a[1].global_position))
				best_b = minf(best_b, _distance_to_segment(contact[0], trace_b[0].global_position, trace_b[1].global_position))
				check_eq((a.visual as UnitVisual).get("_state"), &"Block", "a bound unit draws the block")
				break
	check(held >= 8, "the pair stays bound long enough to look at (%d ticks)" % held)
	check(best_a < 0.04, "the blade of the attacker passes through the contact (%.3f m)" % best_a)
	check(best_b < 0.04, "the blade of the defender passes through the contact (%.3f m)" % best_b)
	check(float((a.visual as UnitVisual).get("_ward_weight")) > 0.5, "the sword arm is mixed into the bind pose")
	_free(pair)
	return true


func test_one_burst_of_sparks_per_clash_not_one_per_unit() -> bool:
	var pair := _pair()
	var a := pair[0]
	var clashes := [0]
	a.blades_met.connect(func(_o: Unit, _p: Vector3, _s: float, _us: float, _uo: float) -> void: clashes[0] += 1)
	var before := BladeClashView.drawn
	for i: int in 60:
		fx.step(pair, 1)
	check_eq(clashes[0], 1, "one clash")
	check_eq(BladeClashView.drawn - before, 1, "one burst for it (both units announce it, the lower id draws)")
	_free(pair)
	await tree.create_timer(0.7).timeout
	check_eq(BladeClashView.alive, 0, "the burst is gone after its lifetime")
	return true


func test_a_burst_has_more_points_when_the_clash_is_stronger() -> bool:
	var view := BladeClashView.new()
	fx.root.add_child(view)
	var weak := view.burst(Vector3(0.0, 1.0, 0.0), 0.0, Vector3.BACK)
	var strong := view.burst(Vector3(0.0, 1.0, 0.0), 1.0, Vector3.BACK)
	check(strong.amount > weak.amount, "more sparks")
	check(strong.initial_velocity_max > weak.initial_velocity_max, "thrown farther")
	check(weak.one_shot and strong.one_shot, "bursts, not streams")
	view.free()
	BladeClashView.alive = 0
	return true


func test_the_bursts_alive_at_once_are_limited() -> bool:
	var view := BladeClashView.new()
	fx.root.add_child(view)
	var a := fx.spawn(_origin(), 0.0, 4001, null, 0)
	var b := fx.spawn(_origin(), 0.0, 4002, null, 1)
	view.bind(a)
	BladeClashView.alive = BladeClashView.MAX_BURSTS
	var before := BladeClashView.drawn
	a.blades_met.emit(b, Vector3.UP, 1.0, 0.5, 0.5)
	check_eq(BladeClashView.drawn, before, "no burst past the limit")
	BladeClashView.alive = 0
	a.blades_met.emit(b, Vector3.UP, 1.0, 0.5, 0.5)
	check(BladeClashView.drawn > before, "a burst again once there is room") # (the unit's own view draws as well as this one)
	BladeClashView.alive = 0
	view.free()
	a.free()
	b.free()
	return true


func test_the_hud_shows_the_ring_and_the_keys_for_the_bind_and_goes_with_it() -> bool:
	var pair := _pair()
	var a := pair[0]
	var hud := BindHud.new()
	fx.root.add_child(hud)
	hud.bind(a)
	check(not hud.visible, "hidden before a bind")
	var text := hud.actions_text()
	for word: String in ["Forcer", "Se dégager", "Rompre", "Tenir"]:
		check(text.contains(word), "the text names '%s'" % word)
	check(not text.contains("?"), "each action has a key in the InputMap (%s)" % text)
	var shown := false
	var hidden_after := false
	for i: int in 160:
		fx.step(pair, 1)
		if a.combat_state == Unit.CombatState.BOUND:
			shown = shown or hud.visible
		elif shown and not hud.visible:
			hidden_after = true
			break
	check(shown, "shown during the bind")
	check(hidden_after, "hidden when the bind ends")
	hud.free()
	_free(pair)
	return true


func test_the_ring_runs_to_the_latest_resolution_after_the_players_own_choice_and_never_shows_the_others() -> bool:
	var pair := _pair()
	var a := pair[0]
	var hud := BindHud.new()
	fx.root.add_child(hud)
	hud.bind(a)
	var rules := a.combat.parry
	var window := float(rules.bind_window_ticks)
	var reading_dim := false
	var before_choice := -1.0
	var after_choice := -1.0
	var expected_after := -1.0
	var chosen_text := ""
	for i: int in 160:
		fx.step(pair, 1)
		if a.combat_state != Unit.CombatState.BOUND or a.combat.bind == null:
			continue
		hud._process(0.0)
		var bind := a.combat.bind
		if bind.age < rules.bind_read_ticks and hud._reading:
			reading_dim = true
		if bind.commit_a < 0 and bind.age == 7:
			before_choice = hud.fraction_left()
			(a.controller as BindTestController).choice = Bind.Choice.DISENGAGE
			(a.controller as BindTestController).delay = 0
		elif bind.commit_a >= 0 and bind.age == bind.commit_a + 2 and after_choice < 0.0:
			after_choice = hud.fraction_left()
			expected_after = float(rules.commit_grace_ticks - (bind.age - maxi(bind.commit_a, rules.bind_read_ticks))) / window
			chosen_text = hud._label.text
	check(reading_dim, "the ring is dim while the iron is being read")
	check(before_choice > 0.5, "before the choice the ring is the window (%.2f)" % before_choice)
	check(after_choice >= 0.0 and is_equal_approx(after_choice, expected_after), "after it, the ring only runs to the grace, counted from the later of the choice and the end of the reading (%.2f, expected %.2f)" % [after_choice, expected_after])
	check(chosen_text.contains("Se dégager"), "and the text names the choice (%s)" % chosen_text)
	hud.free()
	_free(pair)
	return true


func test_the_playable_sword_duel_has_swords_only_the_player_and_the_bind_hud() -> bool:
	var scene := load("res://tests/duel/duel_swords_player.tscn") as PackedScene
	var duel := scene.instantiate() as DuelGreybox
	fx.root.add_child(duel)
	await tree.physics_frame
	check_eq(duel.player.equipment.shield, null, "the player has no shield")
	check_eq(duel.dummy.equipment.shield, null, "nor the opponent")
	check(duel.player.controller is PlayerController, "the player plays it")
	check(duel.dummy.controller is DuelAIController, "against the duel AI")
	check(duel.bind_hud() != null and duel.bind_hud().unit == duel.player, "the bind HUD follows the player")
	check(duel.player.equipment.weapon != null and not duel.player.equipment.weapon.parry_segments.is_empty(), "with a sword that parries")
	duel.queue_free()
	await tree.process_frame
	return true


var _plays: Array[Dictionary] = []


func _on_played(role: SoundRole, _position: Vector3, volume_db: float, pitch: float, _local: bool) -> void:
	_plays.append({"role": role, "volume_db": volume_db, "pitch": pitch})


func test_iron_sounds_once_per_clash_louder_and_higher_when_stronger() -> bool:
	var pair := _pair()
	var low := pair[0]
	var high := pair[1]
	if low.unit_id > high.unit_id:
		low = pair[1]
		high = pair[0]
	var audio := low.get_node("Audio") as UnitAudio
	check(audio.sound_set != null and audio.sound_set.block_metal != null, "the sound set has its iron")
	var hub := audio.hub
	hub.stop_all()
	hub.listener_override = low.global_position
	_plays.clear()
	hub.played.connect(_on_played)
	# The signal is told to both units of the clash; one sound is played, by the unit with the lower id.
	low.blades_met.emit(high, low.global_position + Vector3.UP, 1.0, 0.5, 0.5)
	high.blades_met.emit(low, low.global_position + Vector3.UP, 1.0, 0.5, 0.5)
	check_eq(_plays.size(), 1, "one sound for one clash")
	check(_plays[0]["role"] == audio.sound_set.block_metal, "iron on iron")
	var strong_db: float = _plays[0]["volume_db"]
	var strong_pitch: float = _plays[0]["pitch"]
	_plays.clear()
	low.blades_met.emit(high, low.global_position + Vector3.UP, 0.2, 0.5, 0.5)
	check(_plays[0]["volume_db"] < strong_db - 1.0, "a weak clash is quieter")
	check(_plays[0]["pitch"] < strong_pitch, "and a little lower")
	hub.played.disconnect(_on_played)
	_free(pair)
	return true
