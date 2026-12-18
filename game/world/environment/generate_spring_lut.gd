extends SceneTree
## Generates the color-grading LUT of the late-spring look (lot nature-light): a 32x32x32 strip
## (1024x32, 32 horizontal slices) imported by Godot as a lossless Texture3D for
## Environment.adjustment_color_correction. It grades the display-referred image after AgX:
## - olive and yellowish greens are turned toward fresh spring greens (hue push, a little more
##   saturation for the greens, a little less luminance for the yellows);
## - cool teal in the deep shadows, a warm touch in the upper midtones (the low sun);
## - a mild S-curve for contrast (light enough not to crush the shadows of a forest floor), and the saturation roll-off of the highlights (no neon).
## Run: godot --headless --path . --script res://game/world/environment/generate_spring_lut.gd

const LUT_SIZE := 32
const OUTPUT_PNG := "res://game/world/environment/spring_lut.png"
## Hue (0..1) at the centre of the yellow-olive range that is pushed toward green, its half
## width, and the push in hue turns (0.03 = 11 degrees). The range starts above 60 degrees
## (0.1667): heraldic gold, brass and straw (35 to 60 degrees) must come out of the LUT as they went in.
const YELLOW_HUE := 0.21
const YELLOW_WIDTH := 0.045
const GREEN_PUSH := 0.036
## Extra saturation of the greens (hue 0.18 to 0.45), and luminance kept by the yellows.
const GREEN_SATURATION := 0.14
const YELLOW_LUMINANCE := 0.93
const S_CURVE := 0.07


func _init() -> void:
	var strip := Image.create(LUT_SIZE * LUT_SIZE, LUT_SIZE, false, Image.FORMAT_RGB8)
	var denom := float(LUT_SIZE - 1)
	for z in LUT_SIZE:
		var b := float(z) / denom
		for y in LUT_SIZE:
			var g := float(y) / denom
			for x in LUT_SIZE:
				var r := float(x) / denom
				strip.set_pixel(z * LUT_SIZE + x, y, _grade(Color(r, g, b)))
	var err := strip.save_png(OUTPUT_PNG)
	if err != OK:
		push_error("Failed to save LUT PNG to %s: %s" % [OUTPUT_PNG, error_string(err)])
		quit(1)
		return
	print("Saved LUT strip to ", OUTPUT_PNG)
	quit(0)


func _grade(c: Color) -> Color:
	var luma := _luma(c)
	# Hue work, weighted by saturation so that greys and whites stay put.
	var saturation_weight := _smoothstep(0.12, 0.45, c.s)
	var yellow := _smoothstep(YELLOW_HUE - YELLOW_WIDTH, YELLOW_HUE - YELLOW_WIDTH * 0.35, c.h) * _smoothstep(YELLOW_HUE + YELLOW_WIDTH, YELLOW_HUE + YELLOW_WIDTH * 0.35, c.h) * saturation_weight
	var green := _smoothstep(0.17, 0.24, c.h) * _smoothstep(0.46, 0.36, c.h) * saturation_weight
	var hue := c.h + GREEN_PUSH * yellow
	var sat := minf(c.s * (1.0 + GREEN_SATURATION * green), 1.0)
	var value := c.v * lerpf(1.0, YELLOW_LUMINANCE, yellow)
	var graded := Color.from_hsv(fposmod(hue, 1.0), sat, value)

	# Cool teal in the shadows, warm touch in the upper midtones.
	var shadow_w := _smoothstep(0.0, 0.08, luma) * _smoothstep(0.45, 0.08, luma)
	var hi_w := _smoothstep(0.40, 0.78, luma) * _smoothstep(1.0, 0.88, luma)
	var r := graded.r - 0.014 * shadow_w + 0.016 * hi_w
	var g := graded.g + 0.004 * shadow_w + 0.006 * hi_w
	var b := graded.b + 0.020 * shadow_w - 0.014 * hi_w

	# Saturation roll-off of the highlights.
	var luma2 := 0.2126 * r + 0.7152 * g + 0.0722 * b
	var roll := lerpf(1.0, 0.9, _smoothstep(0.65, 1.0, luma))
	r = lerpf(luma2, r, roll)
	g = lerpf(luma2, g, roll)
	b = lerpf(luma2, b, roll)

	# S-curve contrast.
	r = lerpf(r, r * r * (3.0 - 2.0 * r), S_CURVE)
	g = lerpf(g, g * g * (3.0 - 2.0 * g), S_CURVE)
	b = lerpf(b, b * b * (3.0 - 2.0 * b), S_CURVE)
	return Color(clampf(r, 0.0, 1.0), clampf(g, 0.0, 1.0), clampf(b, 0.0, 1.0))


func _luma(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	if is_equal_approx(edge0, edge1):
		return 0.0
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
