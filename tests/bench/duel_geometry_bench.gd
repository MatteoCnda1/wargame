extends SceneTree
## Micro-bench of the first C++ port (DuelGeometry): the same geometry reading in GDScript and in
## the native class, over the same inputs, to see what a GDScript -> C++ call costs against what it
## saves on a function this small (docs/TECH.md, "Construire le C++").
##   godot --headless --path . --script res://tests/bench/duel_geometry_bench.gd
## Prints ns per call, median of several rounds. The loop overhead (array reads, the three result
## reads) is part of both columns, as in DuelPerception.update.

const POINTS: int = 4096
const CALLS_PER_ROUND: int = 400000
const ROUNDS: int = 9


func _initialize() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var self_positions := PackedVector3Array()
	var other_positions := PackedVector3Array()
	var self_yaws := PackedFloat64Array()
	var other_yaws := PackedFloat64Array()
	for i in POINTS:
		var a := Vector3(rng.randf_range(-100.0, 100.0), 0.0, rng.randf_range(-100.0, 100.0))
		self_positions.append(a)
		other_positions.append(a + Vector3(rng.randf_range(-8.0, 8.0), 0.0, rng.randf_range(-8.0, 8.0)))
		self_yaws.append(rng.randf_range(-6.0, 6.0))
		other_yaws.append(rng.randf_range(-6.0, 6.0))
	var gd := DuelGeometryReference.new()
	var native := DuelGeometry.new()
	var empty: Array[float] = []
	var gd_times: Array[float] = []
	var native_times: Array[float] = []
	var empty_times: Array[float] = []
	var update_times: Array[float] = []
	var reads_times: Array[float] = []
	var sink := 0.0
	for round_index in ROUNDS:
		var t0 := Time.get_ticks_usec()
		for i in CALLS_PER_ROUND:
			var k := i & (POINTS - 1)
			gd.update(self_positions[k], self_yaws[k], other_positions[k], other_yaws[k])
			sink += gd.distance + gd.bearing + gd.facing_error
		var t1 := Time.get_ticks_usec()
		for i in CALLS_PER_ROUND:
			var k := i & (POINTS - 1)
			native.update(self_positions[k], self_yaws[k], other_positions[k], other_yaws[k])
			sink += native.get_distance() + native.get_bearing() + native.get_facing_error()
		var t2 := Time.get_ticks_usec()
		for i in CALLS_PER_ROUND:
			var k := i & (POINTS - 1)
			sink += self_positions[k].x + self_yaws[k] + other_positions[k].x + other_yaws[k]
		var t3 := Time.get_ticks_usec()
		var t4 := Time.get_ticks_usec()
		for i in CALLS_PER_ROUND:
			var k := i & (POINTS - 1)
			native.update(self_positions[k], self_yaws[k], other_positions[k], other_yaws[k])
		var t5 := Time.get_ticks_usec()
		for i in CALLS_PER_ROUND:
			sink += native.get_distance() * 0.0 + 1.0
		var t6 := Time.get_ticks_usec()
		update_times.append(float(t5 - t4) * 1000.0 / CALLS_PER_ROUND)
		reads_times.append(float(t6 - t5) * 1000.0 / CALLS_PER_ROUND)
		gd_times.append(float(t1 - t0) * 1000.0 / CALLS_PER_ROUND)
		native_times.append(float(t2 - t1) * 1000.0 / CALLS_PER_ROUND)
		empty_times.append(float(t3 - t2) * 1000.0 / CALLS_PER_ROUND)
	gd_times.sort()
	native_times.sort()
	empty_times.sort()
	update_times.sort()
	reads_times.sort()
	var m := ROUNDS / 2
	print("BENCH duel geometry (ns per call, median of %d rounds of %d calls):" % [ROUNDS, CALLS_PER_ROUND])
	print("  GDScript  : %.0f ns (min %.0f)" % [gd_times[m], gd_times[0]])
	print("  C++       : %.0f ns (min %.0f)" % [native_times[m], native_times[0]])
	print("  loop only : %.0f ns (array reads, no call)" % empty_times[m])
	print("  C++ parts : update() call with its 4 arguments %.0f ns (loop included), one getter call %.0f ns (loop included)" % [update_times[m], reads_times[m]])
	print("  gain      : %.2fx (minus the loop: %.2fx), sink %f" % [gd_times[m] / native_times[m],
			(gd_times[m] - empty_times[m]) / maxf(1.0, native_times[m] - empty_times[m]), sink])
	quit(0)
