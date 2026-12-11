extends SceneTree
## Generates a 32x32x32 color-grading LUT PNG strip (1024x32, 32 horizontal slices)
## imported by Godot as a lossless Texture3D for Environment.adjustment_color_correction.
## Run: godot --headless --path . --script res://game/world/environment/generate_day_lut.gd

const LUT_SIZE := 32
const OUTPUT_PNG := "res://game/world/environment/day_lut.png"


func _init() -> void:
	var strip := Image.create(LUT_SIZE * LUT_SIZE, LUT_SIZE, false, Image.FORMAT_RGB8)
	var denom := float(LUT_SIZE - 1)
	for z in LUT_SIZE:
		var b := float(z) / denom
		var x_offset := z * LUT_SIZE
		for y in LUT_SIZE:
			var g := float(y) / denom
			for x in LUT_SIZE:
				var r := float(x) / denom
				strip.set_pixel(x_offset + x, y, _grade(Color(r, g, b)))

	var err := strip.save_png(OUTPUT_PNG)
	if err != OK:
		push_error("Failed to save LUT PNG to %s: %s" % [OUTPUT_PNG, error_string(err)])
		quit(1)
		return
	print("Saved LUT strip to ", OUTPUT_PNG)
	quit(0)


func _grade(c: Color) -> Color:
	var luma := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b

	# Subtle cool slate tint in shadows, preserving pure black.
	var shadow_w := _smoothstep(0.0, 0.08, luma) * _smoothstep(0.45, 0.08, luma)
	# Gentle warm sunlit tint in upper midtones, keeping bright cloud whites clean.
	var hi_w := _smoothstep(0.40, 0.78, luma) * _smoothstep(1.0, 0.88, luma)

	var r := c.r - 0.012 * shadow_w + 0.018 * hi_w
	var g := c.g - 0.002 * shadow_w + 0.008 * hi_w
	var b := c.b + 0.022 * shadow_w - 0.016 * hi_w

	# Gentle highlight saturation roll-off to keep sunlit foliage natural.
	var luma2 := 0.2126 * r + 0.7152 * g + 0.0722 * b
	var sat := lerpf(1.0, 0.90, _smoothstep(0.65, 1.0, luma))
	r = lerpf(luma2, r, sat)
	g = lerpf(luma2, g, sat)
	b = lerpf(luma2, b, sat)

	# Very mild S-curve contrast without crushing shadows.
	r = lerpf(r, r * r * (3.0 - 2.0 * r), 0.06)
	g = lerpf(g, g * g * (3.0 - 2.0 * g), 0.06)
	b = lerpf(b, b * b * (3.0 - 2.0 * b), 0.06)

	return Color(clampf(r, 0.0, 1.0), clampf(g, 0.0, 1.0), clampf(b, 0.0, 1.0))


func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	if is_equal_approx(edge0, edge1):
		return 0.0
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
