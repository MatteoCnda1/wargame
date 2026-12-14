extends TestSuite
## The C++ extension (native/, docs/TECH.md 2.1): it loads, it was built with the flags the
## determinism rules require, and its first ported function, DuelGeometry, returns the very same
## bits as the GDScript original (DuelGeometryReference) on random and boundary inputs.

## Directions fed to the direct atan2 check below.
const ATAN2_CASES: int = 100000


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
	# No tolerance: the C++ gets atan2 from the engine (EngineMath), the function GDScript runs, so the
	# bits are the same on Linux and on Windows. Cases: DuelGeometryCases (boundary, then seeded random).
	var cases := DuelGeometryCases.build()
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


func test_bearing_is_the_engines_atan2() -> bool:
	# With the self yaw at 0 the bearing is atan2(-x, -z) itself (wrapf leaves it alone): the native result
	# against GDScript's atan2 checks that single call on many directions and distances. The libm of a
	# Windows DLL (UCRT) and the engine's (MinGW-w64) differ by one ulp on about 1 call in 1000 (lot
	# cpp-win-parity); the cases above only catch a few of them after the cancellation of the subtraction
	# and the 1 mm threshold, this check catches them all.
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var native := DuelGeometry.new()
	var mismatches := 0
	var first_bad := ""
	var checked := 0
	for i in ATAN2_CASES:
		var scale := pow(10.0, rng.randf_range(-2.0, 3.0))
		var off := Vector3(rng.randf_range(-1.0, 1.0) * scale, 0.0, rng.randf_range(-1.0, 1.0) * scale)
		if absf(off.x) < 0.001 and absf(off.z) < 0.001:
			continue
		checked += 1
		native.update(Vector3.ZERO, 0.0, off, 0.0)
		var expected := wrapf(atan2(-off.x, -off.z) - 0.0, -PI, PI)
		if not _same_bits(native.get_bearing(), expected):
			mismatches += 1
			if first_bad.is_empty():
				first_bad = "offset %s: native %s vs engine %s" % [off, native.get_bearing(), expected]
	check(checked > ATAN2_CASES * 9 / 10, "most of the %d directions are checked (%d)" % [ATAN2_CASES, checked])
	check_eq(mismatches, 0, "%d directions: native atan2 identical to the engine's (first difference: %s)" % [checked, first_bad])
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
