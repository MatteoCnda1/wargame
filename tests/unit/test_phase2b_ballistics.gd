extends TestSuite
## Phase 2b: the flight of an arrow (Ballistics) against closed forms and a fine reference integration, the numbers of
## the .tres (a longbow at full draw: 50 to 55 m/s, a range of the order of the historical ones), and the aim solver.

const DT: float = 1.0 / 60.0
const G: float = 9.81


## Flies a shot tick by tick with the integrator of the simulation. Returns [x at landing, time, apex height].
func _fly(speed: float, pitch_deg: float, k: float, ticks: int = 6000) -> Array[float]:
	var position := Vector3.ZERO
	var velocity := Vector3(cos(deg_to_rad(pitch_deg)), sin(deg_to_rad(pitch_deg)), 0.0) * speed
	var out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var apex := 0.0
	for i: int in ticks:
		Ballistics.step(position, velocity, k, G, DT, out)
		if out[0].y <= 0.0 and velocity.y < 0.0:
			var fraction := position.y / (position.y - out[0].y)
			return [lerpf(position.x, out[0].x, fraction), (i + fraction) * DT, apex]
		position = out[0]
		velocity = out[1]
		apex = maxf(apex, position.y)
	return [position.x, ticks * DT, apex]


## Reference: the same equation with RK4 at 0.2 ms.
func _reference(speed: float, pitch_deg: float, k: float) -> Array[float]:
	var p := Vector2.ZERO
	var v := Vector2(cos(deg_to_rad(pitch_deg)), sin(deg_to_rad(pitch_deg))) * speed
	var dt := 0.0002
	var t := 0.0
	while t < 30.0:
		var k1v := _accel(v, k)
		var k1p := v
		var k2v := _accel(v + k1v * dt * 0.5, k)
		var k2p := v + k1v * dt * 0.5
		var k3v := _accel(v + k2v * dt * 0.5, k)
		var k3p := v + k2v * dt * 0.5
		var k4v := _accel(v + k3v * dt, k)
		var k4p := v + k3v * dt
		var next_p := p + (k1p + 2.0 * k2p + 2.0 * k3p + k4p) * (dt / 6.0)
		var next_v := v + (k1v + 2.0 * k2v + 2.0 * k3v + k4v) * (dt / 6.0)
		if next_p.y <= 0.0 and v.y < 0.0:
			var f := p.y / (p.y - next_p.y)
			return [lerpf(p.x, next_p.x, f), t + dt * f]
		p = next_p
		v = next_v
		t += dt
	return [p.x, t]


func _accel(v: Vector2, k: float) -> Vector2:
	return Vector2(-k * v.length() * v.x, -G - k * v.length() * v.y)


func test_vacuum_range_and_apex_match_the_closed_forms() -> bool:
	for pitch: float in [10.0, 25.0, 45.0, 60.0]:
		var speed := 53.0
		var landed := _fly(speed, pitch, 0.0)
		var expected_range := speed * speed * sin(deg_to_rad(2.0 * pitch)) / G
		var expected_time := 2.0 * speed * sin(deg_to_rad(pitch)) / G
		var expected_apex := pow(speed * sin(deg_to_rad(pitch)), 2.0) / (2.0 * G)
		check(absf(landed[0] - expected_range) < 0.02, "vacuum range at %d deg: %.3f m, expected %.3f" % [pitch, landed[0], expected_range])
		check(absf(landed[1] - expected_time) < 0.005, "vacuum flight time at %d deg" % pitch)
		check(absf(landed[2] - expected_apex) < 0.02, "vacuum apex at %d deg" % pitch)
	return true


func test_vacuum_drop_of_a_horizontal_shot() -> bool:
	# y(x) = -g x^2 / (2 v^2) for a flat shot.
	var speed := 53.0
	var position := Vector3.ZERO
	var velocity := Vector3(speed, 0.0, 0.0)
	var out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var worst := 0.0
	for i: int in 120:
		Ballistics.step(position, velocity, 0.0, G, DT, out)
		position = out[0]
		velocity = out[1]
		var expected := -G * position.x * position.x / (2.0 * speed * speed)
		worst = maxf(worst, absf(position.y - expected))
	check(worst < 0.0005, "drop of a flat shot over 2 s within half a millimetre of the closed form (worst %.6f)" % worst)
	return true


func test_horizontal_drag_follows_the_closed_form() -> bool:
	# Without gravity: v(t) = v0 / (1 + k v0 t), x(t) = ln(1 + k v0 t) / k.
	var k := 0.0019
	var v0 := 53.0
	var position := Vector3.ZERO
	var velocity := Vector3(v0, 0.0, 0.0)
	var out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	for i: int in 180:
		Ballistics.step(position, velocity, k, 0.0, DT, out)
		position = out[0]
		velocity = out[1]
	var t := 180.0 * DT
	check(absf(velocity.x - v0 / (1.0 + k * v0 * t)) < 0.0001, "speed after 3 s is v0 / (1 + k v0 t)")
	check(absf(position.x - log(1.0 + k * v0 * t) / k) < 0.02, "distance after 3 s is ln(1 + k v0 t) / k (%.3f vs %.3f)" % [position.x, log(1.0 + k * v0 * t) / k])
	return true


func test_drag_with_gravity_agrees_with_a_fine_rk4_reference() -> bool:
	for pitch: float in [5.0, 20.0, 45.0]:
		var k := 0.0019
		var simulated := _fly(53.0, pitch, k)
		var reference := _reference(53.0, pitch, k)
		check(absf(simulated[0] - reference[0]) < 0.4, "range at %d deg with drag: %.2f m vs reference %.2f m" % [pitch, simulated[0], reference[0]])
		check(absf(simulated[1] - reference[1]) < 0.02, "flight time at %d deg with drag" % pitch)
	return true


func test_longbow_numbers_are_in_the_historical_range() -> bool:
	var bow := load("res://game/data/ranged/longbow.tres") as RangedWeaponData
	var arrow := bow.projectile
	var rules := load("res://game/data/combat/projectile_rules.tres") as ProjectileRules
	check(bow.full_speed >= 50.0 and bow.full_speed <= 55.0, "a longbow at full draw: 50 to 55 m/s")
	var k := arrow.drag_k(rules.air_density)
	check(k > 0.0012 and k < 0.0028, "drag per metre of the war arrow %.5f 1/m" % k)
	var best := 0.0
	for pitch: float in range(30, 56, 5):
		best = maxf(best, _fly(bow.full_speed, float(pitch), k)[0])
	check(best > 200.0 and best < 290.0, "greatest range of a war arrow at full draw %.0f m (historical order: 220 to 270 m)" % best)
	# At 100 m an arrow has kept about four fifths of its speed.
	var keep := exp(-k * 100.0)
	check(keep > 0.7 and keep < 0.9, "speed kept after 100 m: %.2f" % keep)
	return true


func test_speed_follows_the_tension() -> bool:
	var bow := load("res://game/data/ranged/longbow.tres") as RangedWeaponData
	check(absf(bow.speed_at(1.0) - bow.full_speed) < 0.0001, "full tension gives the full speed")
	check(absf(bow.speed_at(0.0) - bow.full_speed * bow.min_speed_fraction) < 0.0001, "no tension gives the minimum")
	check(bow.speed_at(0.5) > bow.speed_at(0.25) and bow.speed_at(0.75) > bow.speed_at(0.5), "the speed grows with the tension")
	var arrow := bow.projectile
	check(arrow.energy_scale(bow.speed_at(1.0)) > arrow.energy_scale(bow.speed_at(0.5)), "the damage grows with the tension")
	check(is_equal_approx(arrow.energy_scale(arrow.reference_speed), 1.0), "damage is 1.0 at the reference speed")
	check_eq(arrow.energy_scale(arrow.min_damage_speed - 1.0), 0.0, "a spent arrow does no damage")
	return true


func test_pitch_solver_hits_the_aimed_point() -> bool:
	var k := 0.0019
	for target: Vector2 in [Vector2(10.0, 0.0), Vector2(30.0, 1.5), Vector2(60.0, -3.0), Vector2(100.0, 5.0)]:
		var pitch := Ballistics.pitch_for(53.0, target.x, target.y, k, G)
		var height := Ballistics.fly_to_range(53.0, pitch, k, G, target.x, DT)[0]
		check(absf(height - target.y) < 0.15, "the pitch for %s lands %.3f m off" % [target, height - target.y])
	return true


func test_zeroing_crosses_the_line_of_sight_at_the_set_distance() -> bool:
	var bow := load("res://game/data/ranged/longbow.tres") as RangedWeaponData
	var k := bow.projectile.drag_k(1.225)
	var pitch := Ballistics.zeroing_pitch(bow.full_speed, bow.zero_distance, k, G)
	var height := Ballistics.fly_to_range(bow.full_speed, pitch, k, G, bow.zero_distance, DT)[0]
	check(absf(height) < 0.12, "a shot with the sights' pitch is on the line of sight at the zero distance (%.3f m)" % height)
	check(pitch > 0.0 and pitch < deg_to_rad(5.0), "the sights add a small positive pitch (%.2f deg)" % rad_to_deg(pitch))
	return true


func test_lead_solution_meets_a_moving_target() -> bool:
	var k := 0.0019
	var origin := Vector3(0.0, 1.6, 0.0)
	var target := Vector3(8.0, 1.0, -40.0)
	var velocity := Vector3(4.0, 0.0, 0.0) # crossing at a run
	var aim := Ballistics.lead_solution(origin, target, velocity, 53.0, k, G)
	var direction := Basis.from_euler(Vector3(aim.y, aim.x, 0.0)) * Vector3.FORWARD
	# Fly the shot and see where it is when the target is closest.
	var position := origin
	var shot_velocity := direction * 53.0
	var out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var best := 1.0e9
	for i: int in 300:
		Ballistics.step(position, shot_velocity, k, G, DT, out)
		position = out[0]
		shot_velocity = out[1]
		var target_now := target + velocity * (float(i + 1) * DT)
		best = minf(best, position.distance_to(target_now))
	check(best < 0.6, "the led shot passes %.2f m from the moving target" % best)
	# Without the lead it misses by metres.
	var flat := Ballistics.lead_solution(origin, target, velocity, 53.0, k, G, 0.0)
	var flat_direction := Basis.from_euler(Vector3(flat.y, flat.x, 0.0)) * Vector3.FORWARD
	position = origin
	shot_velocity = flat_direction * 53.0
	var worst_best := 1.0e9
	for i: int in 300:
		Ballistics.step(position, shot_velocity, k, G, DT, out)
		position = out[0]
		shot_velocity = out[1]
		worst_best = minf(worst_best, position.distance_to(target + velocity * (float(i + 1) * DT)))
	check(worst_best > 1.5, "without the lead the shot misses by %.2f m" % worst_best)
	return true


func test_every_value_of_the_ranged_data_is_written_in_its_tres() -> bool:
	var files: Array[String] = [
		"res://game/data/ranged/longbow.tres", "res://game/data/ranged/crossbow.tres",
		"res://game/data/ranged/arrow_war.tres", "res://game/data/ranged/bolt_quarrel.tres",
		"res://game/data/combat/projectile_rules.tres"]
	for path: String in files:
		var resource := load(path) as Resource
		var text := FileAccess.get_file_as_string(path)
		check(resource != null and not text.is_empty(), "%s loads" % path)
		for property: Dictionary in resource.get_property_list():
			if (int(property["usage"]) & PROPERTY_USAGE_STORAGE) == 0 or (int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
				continue
			var name_: String = property["name"]
			check(text.contains("\n%s = " % name_), "%s writes %s" % [path.get_file(), name_])
	return true
