extends TestSuite
## The C++ extension (native/, docs/TECH.md 2.1): it loads, it was built with the flags the
## determinism rules require, and its first ported function, DuelGeometry, returns the very same
## bits as the GDScript original (DuelGeometryReference) on random and boundary inputs.

const RANDOM_CASES: int = 60000


func test_extension_is_loaded_with_deterministic_flags() -> bool:
	check(ClassDB.class_exists(&"DuelGeometry"), "DuelGeometry is registered by the extension")
	check(ClassDB.class_exists(&"SimInfo"), "SimInfo is registered by the extension")
	var info: Dictionary = SimInfo.describe()
	print("SimInfo: ", info)
	check_eq(info["real_t_bits"], 32, "single precision build, as the engine")
	check_eq(info["fast_math"], false, "the library is not built with -ffast-math")
	check_eq(info["fma_or_avx"], false, "the library targets baseline x86-64: no FMA / AVX instruction")
	return true


func test_geometry_matches_gdscript_bit_for_bit() -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261214
	var cases: Array[Array] = []
	# Boundary cases first: coincident, just under / over the 1 mm threshold, axis-aligned, behind,
	# yaws exactly on +-PI and on multiples of it, a huge yaw.
	var self_positions: Array[Vector3] = [Vector3.ZERO, Vector3(10.5, 3.0, -7.25), Vector3(-123.456, 0.0, 987.654)]
	var offsets: Array[Vector3] = [
		Vector3.ZERO, Vector3(0.0009, 0.0, 0.0), Vector3(0.001, 0.0, 0.0), Vector3(0.0011, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.0011), Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 0.0, -1.0), Vector3(3.0, 0.0, 4.0), Vector3(-3.0, 5.0, -4.0), Vector3(1e-7, 0.0, 0.0),
		Vector3(0.0, 0.0, -0.0), Vector3(250.0, 0.0, 250.0), Vector3(-0.0, 0.0, 1.0)]
	var yaws: Array[float] = [0.0, -0.0, PI, -PI, 2.0 * PI, -2.0 * PI, PI / 2.0, -PI / 2.0, 3.0 * PI, 1.0e6, -1.0e6, 0.5, -2.5]
	for self_position in self_positions:
		for offset in offsets:
			for self_yaw in yaws:
				for other_yaw in yaws:
					cases.append([self_position, self_yaw, self_position + offset, other_yaw])
	for i in RANDOM_CASES:
		var a := Vector3(rng.randf_range(-300.0, 300.0), rng.randf_range(0.0, 20.0), rng.randf_range(-300.0, 300.0))
		var spread := 10.0 if i % 3 != 0 else 0.01
		var b := a + Vector3(rng.randf_range(-spread, spread), 0.0, rng.randf_range(-spread, spread))
		cases.append([a, rng.randf_range(-12.0, 12.0), b, rng.randf_range(-12.0, 12.0)])
	var native := DuelGeometry.new()
	var reference := DuelGeometryReference.new()
	var mismatches := 0
	var first_bad := ""
	for c in cases:
		native.update(c[0], c[1], c[2], c[3])
		reference.update(c[0], c[1], c[2], c[3])
		if not _same_bits(native.get_distance(), reference.distance) or not _same_bits(native.get_bearing(), reference.bearing) \
				or not _same_bits(native.get_facing_error(), reference.facing_error):
			mismatches += 1
			if first_bad.is_empty():
				first_bad = "%s: native (%s, %s, %s) vs gdscript (%s, %s, %s)" % [c, native.get_distance(), native.get_bearing(),
						native.get_facing_error(), reference.distance, reference.bearing, reference.facing_error]
	check_eq(mismatches, 0, "%d cases identical to the bit (first difference: %s)" % [cases.size(), first_bad])
	return true


func test_geometry_values_make_sense() -> bool:
	var native := DuelGeometry.new()
	# Opponent straight ahead: Godot's forward is -Z, yaw 0 faces it. It looks back at me (yaw PI).
	native.update(Vector3.ZERO, 0.0, Vector3(0.0, 0.0, -5.0), PI)
	check_eq(native.get_distance(), 5.0, "distance")
	check(absf(native.get_bearing()) < 1e-12, "dead ahead: bearing 0")
	check(native.get_facing_error() < 1e-12, "it looks at me: facing error 0")
	# Opponent on my left (-X is left when facing -Z with yaw 0): positive bearing.
	native.update(Vector3.ZERO, 0.0, Vector3(-5.0, 0.0, 0.0), 0.0)
	check(native.get_bearing() > 0.0, "opponent on the left: positive bearing")
	# Coincident: nothing computed.
	native.update(Vector3(1.0, 2.0, 3.0), 1.0, Vector3(1.0, 2.0, 3.0), 2.0)
	check_eq(native.get_distance(), 0.0, "coincident: distance 0")
	check_eq(native.get_bearing(), 0.0, "coincident: bearing 0")
	check_eq(native.get_facing_error(), 0.0, "coincident: facing error 0")
	return true


func _same_bits(a: float, b: float) -> bool:
	return var_to_bytes(a) == var_to_bytes(b)
