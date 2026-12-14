extends SceneTree
## Probe of the C++ / GDScript parity of DuelGeometry: how far apart the two are, per component, in
## units in the last place (ULP), and which operation is to blame. Used by lot cpp-win-parity.
##   godot --headless --path . --script res://tools/probe_duel_geometry_ulp.gd [-- out=<file>] [atan2=<n>]
## 1. the cases of the parity test (DuelGeometryCases): distance, bearing, facing error compared apart;
## 2. `atan2=<n>` random directions (default 100000): with the self yaw at 0 the bearing is
##    atan2(-x, -z) itself, so native.get_bearing() against GDScript's atan2 isolates that one call.
## With `out=<file>` the atan2 inputs and both results are written, as hexadecimal bytes of the
## doubles (x z gdscript native), for an offline check against a correctly rounded atan2.

const NO_ATAN2_CASES: int = 100000


func _initialize() -> void:
	var out_path := ""
	var atan2_cases := NO_ATAN2_CASES
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("out="):
			out_path = arg.substr(4)
		elif arg.begins_with("atan2="):
			atan2_cases = int(arg.substr(6))
	print("PROBE ", SimInfo.describe(), " os=", OS.get_name(), " engine=", Engine.get_version_info()["string"])
	_probe_parity_cases()
	_probe_atan2(atan2_cases, out_path)
	quit(0)


func _probe_parity_cases() -> void:
	var cases := DuelGeometryCases.build()
	var native := DuelGeometry.new()
	var reference := DuelGeometryReference.new()
	var names := ["distance", "bearing", "facing_error"]
	var differing := [0, 0, 0]
	var max_ulp := [0, 0, 0]
	var any_differing := 0
	var examples: Array[String] = []
	for c in cases:
		native.update(c[0], c[1], c[2], c[3])
		reference.update(c[0], c[1], c[2], c[3])
		var native_values := [native.get_distance(), native.get_bearing(), native.get_facing_error()]
		var reference_values := [reference.distance, reference.bearing, reference.facing_error]
		var any := false
		var line := ""
		for k in 3:
			var ulp := _ulp_distance(native_values[k], reference_values[k])
			if ulp != 0:
				any = true
				differing[k] += 1
				max_ulp[k] = maxi(max_ulp[k], ulp)
				line += " %s %d ulp (native %s, gdscript %s);" % [names[k], ulp, _hex(native_values[k]), _hex(reference_values[k])]
		if any:
			any_differing += 1
			if examples.size() < 8:
				examples.append("%s%s" % [c, line])
	print("PARITY cases=%d differing=%d" % [cases.size(), any_differing])
	for k in 3:
		print("PARITY   %-12s differing=%d max_ulp=%d" % [names[k], differing[k], max_ulp[k]])
	for example in examples:
		print("PARITY   example: ", example)


func _probe_atan2(count: int, out_path: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var native := DuelGeometry.new()
	var differing := 0
	var max_ulp := 0
	var histogram := {}
	var lines := PackedStringArray()
	for i in count:
		# Offsets as float32 components, from tiny to far, any direction: what the game feeds atan2.
		var scale := pow(10.0, rng.randf_range(-2.0, 3.0))
		var off := Vector3(rng.randf_range(-1.0, 1.0) * scale, 0.0, rng.randf_range(-1.0, 1.0) * scale)
		if absf(off.x) < 0.001 and absf(off.z) < 0.001:
			continue
		native.update(Vector3.ZERO, 0.0, off, 0.0)
		var gd := wrapf(atan2(-off.x, -off.z) - 0.0, -PI, PI)
		var ulp := _ulp_distance(native.get_bearing(), gd)
		if ulp != 0:
			differing += 1
			max_ulp = maxi(max_ulp, ulp)
			histogram[ulp] = int(histogram.get(ulp, 0)) + 1
		if not out_path.is_empty():
			lines.append("%s %s %s %s" % [_hex(-off.x), _hex(-off.z), _hex(gd), _hex(native.get_bearing())])
	print("ATAN2 cases=%d differing=%d max_ulp=%d histogram(ulp:count)=%s" % [count, differing, max_ulp, histogram])
	if not out_path.is_empty():
		var file := FileAccess.open(out_path, FileAccess.WRITE)
		if file == null:
			push_error("cannot write %s" % out_path)
			return
		file.store_string("\n".join(lines) + "\n")
		file.close()
		print("ATAN2 wrote %d lines to %s" % [lines.size(), out_path])


## Distance in representable doubles between a and b (0 = same bits up to the sign of zero).
static func _ulp_distance(a: float, b: float) -> int:
	var ia := _ordered_bits(a)
	var ib := _ordered_bits(b)
	return absi(ia - ib)


## The double's bits as an integer that grows with the value (negative doubles mirrored).
static func _ordered_bits(value: float) -> int:
	var bits := PackedFloat64Array([value]).to_byte_array().decode_s64(0)
	if bits < 0:
		bits = -9223372036854775807 - 1 - bits
	return bits


static func _hex(value: float) -> String:
	return PackedFloat64Array([value]).to_byte_array().hex_encode()
