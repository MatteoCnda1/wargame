class_name DuelGeometryCases
extends RefCounted
## The inputs of the C++ / GDScript parity checks of DuelGeometry (test_cpp_duel_geometry.gd and
## tools/probe_duel_geometry_ulp.gd): boundary cases first, then seeded random ones. Each case is
## [self_position, self_yaw, other_position, other_yaw].

const RANDOM_CASES: int = 60000
const SEED: int = 20261214


static func build() -> Array[Array]:
	var cases: Array[Array] = []
	# Boundary cases first: coincident, just under / over the 1 mm threshold, axis-aligned, behind,
	# yaws exactly on +-PI and on multiples of it, a huge yaw.
	var self_positions: Array[Vector3] = [Vector3.ZERO, Vector3(10.5, 3.0, -7.25), Vector3(-123.456, 0.0, 987.654)]
	var offsets: Array[Vector3] = [
		Vector3.ZERO, Vector3(0.0009, 0.0, 0.0), Vector3(0.001, 0.0, 0.0), Vector3(0.0011, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.0011), Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 0.0, -1.0), Vector3(3.0, 0.0, 4.0), Vector3(-3.0, 5.0, -4.0), Vector3(1e-7, 0.0, 0.0),
		Vector3(0.0, 0.0, -0.0), Vector3(250.0, 0.0, 250.0), Vector3(-0.0, 0.0, 1.0),
		# Bearing just under +PI (atan2 = PI - 1e-6 or - 1e-5): wrapf's snap (result close to the maximum -> the minimum) fires.
		Vector3(-1e-6, 0.0, 1.0), Vector3(-1e-5, 0.0, 10.0), Vector3(-1e-3, 0.0, 100.0)]
	var yaws: Array[float] = [0.0, -0.0, PI, -PI, 2.0 * PI, -2.0 * PI, PI / 2.0, -PI / 2.0, 3.0 * PI, 1.0e6, -1.0e6, 0.5, -2.5,
			PI - 1.0e-6, -PI + 1.0e-6, PI + 1.0e-6, 2.0 * PI - 1.0e-6, PI - 2.0e-5]
	for self_position in self_positions:
		for offset in offsets:
			for self_yaw in yaws:
				for other_yaw in yaws:
					cases.append([self_position, self_yaw, self_position + offset, other_yaw])
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	for i in RANDOM_CASES:
		var a := Vector3(rng.randf_range(-300.0, 300.0), rng.randf_range(0.0, 20.0), rng.randf_range(-300.0, 300.0))
		var spread := 10.0 if i % 3 != 0 else 0.01
		var b := a + Vector3(rng.randf_range(-spread, spread), 0.0, rng.randf_range(-spread, spread))
		cases.append([a, rng.randf_range(-12.0, 12.0), b, rng.randf_range(-12.0, 12.0)])
	return cases
