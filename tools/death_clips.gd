extends RefCounted
## Key poses of the death clips (built by tools/build_animation_library.gd, kind "fk").
##
## Every key is a pose of the whole body at time `t` (seconds). All angles are degrees and all vectors are
## in the unit's frame, as if it stood upright: x to the right, y up, z forward. The body of the
## clip is the guard pose of the fighters (Sword_Idle) moved by the keys:
##   hips      offset of the hips from the guard pose (m)
##   hips_rot  (pitch, yaw, roll) of the whole body about the hips: pitch + leans the top forward,
##             yaw + turns to the right, roll + leans the top to the right. -90 pitch = lying on the back,
##             +90 = lying on the belly, +90 roll = lying on the right side
##   spine     bend of the three spine bones together; head: bend of neck and head together
##   arm_r, arm_l, leg_r, leg_l   a limb pose (ARMS, LEGS below), a dictionary of one, or
##             [pose, other pose, share] to blend two. The limb of the right side is authored; the
##             left one is its mirror image
##   ground    the hips are lowered (or raised) until the lowest bone of the body rests on the floor
##   ease      curve of the move that ENDS at this key: "smooth" (default), "in" (a fall speeds up),
##             "out" (a blow that slows down), "linear"
## A clip with `mirror_of` is the mirror image of another (left and right swapped).

## Arm poses: `target` is the hand relative to the shoulder in the frame of the chest, `hint` the way the
## elbow points. The reach of an arm is 0.55 m.
const ARMS: Dictionary = {
	"down": {"target": Vector3(0.10, -0.52, 0.02), "hint": Vector3(0.3, 0.0, -1.0)},
	"out": {"target": Vector3(0.50, -0.08, 0.05), "hint": Vector3(0.0, -1.0, -0.3)},
	"out_low": {"target": Vector3(0.40, -0.35, 0.10), "hint": Vector3(0.3, -0.3, -1.0)},
	"up": {"target": Vector3(0.36, 0.38, 0.08), "hint": Vector3(0.8, -0.4, -0.4)},
	"stretch": {"target": Vector3(0.18, 0.52, 0.0), "hint": Vector3(0.8, -0.2, -0.3)},
	"up_back": {"target": Vector3(0.30, 0.42, -0.30), "hint": Vector3(0.8, -0.5, -0.2)},
	"reach": {"target": Vector3(0.12, 0.02, 0.55), "hint": Vector3(0.7, -0.8, 0.0)},
	"brace": {"target": Vector3(0.18, -0.20, 0.48), "hint": Vector3(0.8, -0.5, -0.2)},
	"back": {"target": Vector3(0.18, -0.30, -0.45), "hint": Vector3(0.5, -0.4, 0.8)},
	"cover": {"target": Vector3(-0.02, 0.28, 0.30), "hint": Vector3(0.9, -0.1, 0.0)},
	"across": {"target": Vector3(-0.30, -0.25, 0.30), "hint": Vector3(0.2, -0.8, -0.5)},
}

## Leg poses: `target` is the foot relative to the hip joint in the frame of the hips (frame "hips"),
## or relative to where the foot stood in the guard (frame "unit": a step or a planted foot, the foot
## stays on the ground wherever the hips go). `hint`: the way the knee points.
const LEGS: Dictionary = {
	"plant": {"frame": "unit", "target": Vector3(0.0, 0.0, 0.0), "hint": Vector3(0.0, 0.0, 1.0)},
	"sprawl": {"frame": "hips", "target": Vector3(0.22, -0.74, -0.05), "hint": Vector3(0.2, 0.2, 1.0)},
	"sprawl_wide": {"frame": "hips", "target": Vector3(0.38, -0.68, -0.10), "hint": Vector3(0.3, 0.2, 1.0)},
	"folded": {"frame": "hips", "target": Vector3(0.15, -0.38, 0.30), "hint": Vector3(0.3, 0.3, 1.0)},
	"trail": {"frame": "hips", "target": Vector3(0.10, -0.68, -0.38), "hint": Vector3(0.0, 0.5, 1.0)},
	"kneel": {"frame": "hips", "target": Vector3(0.10, -0.40, -0.52), "hint": Vector3(0.0, 0.2, 1.0)},
	"kick": {"frame": "hips", "target": Vector3(0.10, -0.62, 0.36), "hint": Vector3(0.0, 0.5, 1.0)},
}

const CLIPS: Dictionary = {
	# A blow from the front: the chest is thrown back, the knees give, the body falls on its back.
	"death_front": {"fk": {"keys": [
		{"t": 0.00},
		{"t": 0.10, "ease": "out", "hips": Vector3(0.0, -0.03, -0.08), "hips_rot": Vector3(-6.0, 0.0, 0.0), "spine": Vector3(-26.0, 0.0, 0.0), "head": Vector3(-28.0, 0.0, 0.0),
			"arm_r": "up_back", "arm_l": "out", "leg_r": "plant", "leg_l": "plant"},
		{"t": 0.40, "ease": "in", "hips": Vector3(0.0, -0.22, -0.34), "hips_rot": Vector3(-34.0, 0.0, 0.0), "spine": Vector3(-14.0, 0.0, 0.0), "head": Vector3(-8.0, 0.0, 0.0),
			"arm_r": "out", "arm_l": "up", "leg_r": "plant", "leg_l": "plant"},
		{"t": 0.90, "ease": "in", "hips": Vector3(0.0, 0.0, -0.95), "hips_rot": Vector3(-88.0, 0.0, 0.0), "spine": Vector3(-4.0, 0.0, 0.0), "head": Vector3(-6.0, 0.0, 0.0), "ground": true,
			"arm_r": "out", "arm_l": "out_low", "leg_r": "sprawl", "leg_l": "sprawl_wide"},
		{"t": 1.40, "ease": "out", "hips": Vector3(0.0, 0.0, -1.0), "hips_rot": Vector3(-90.0, 6.0, 0.0), "spine": Vector3(0.0, 0.0, 0.0), "head": Vector3(-2.0, 8.0, 4.0), "ground": true,
			"arm_r": "out_low", "arm_l": "out", "leg_r": "sprawl_wide", "leg_l": "sprawl"},
	]}},
	# A blow from behind: the back arches, the arms fly back, the knees give and the body falls on its belly.
	"death_back": {"fk": {"keys": [
		{"t": 0.00},
		{"t": 0.10, "ease": "out", "hips": Vector3(0.0, -0.02, 0.10), "hips_rot": Vector3(5.0, 0.0, 0.0), "spine": Vector3(-22.0, 0.0, 0.0), "head": Vector3(-26.0, 0.0, 0.0),
			"arm_r": "back", "arm_l": "back", "leg_r": "plant", "leg_l": "plant"},
		{"t": 0.42, "ease": "in", "hips": Vector3(0.0, -0.20, 0.40), "hips_rot": Vector3(32.0, 0.0, 0.0), "spine": Vector3(18.0, 0.0, 0.0), "head": Vector3(12.0, 0.0, 0.0),
			"arm_r": "reach", "arm_l": "reach", "leg_r": "plant", "leg_l": "plant"},
		{"t": 0.90, "ease": "in", "hips": Vector3(0.0, 0.0, 1.10), "hips_rot": Vector3(88.0, 0.0, 0.0), "spine": Vector3(4.0, 0.0, 0.0), "head": Vector3(14.0, 0.0, 0.0), "ground": true,
			"arm_r": "stretch", "arm_l": "out_low", "leg_r": "trail", "leg_l": "sprawl"},
		{"t": 1.40, "ease": "out", "hips": Vector3(0.0, 0.0, 1.15), "hips_rot": Vector3(90.0, -8.0, 0.0), "spine": Vector3(0.0, 0.0, 0.0), "head": Vector3(8.0, -10.0, -6.0), "ground": true,
			"arm_r": "out_low", "arm_l": "stretch", "leg_r": "sprawl", "leg_l": "trail"},
	]}},
	# A blow from the left: the body is spun, thrown to the right and lands on its right side.
	"death_from_left": {"fk": {"keys": [
		{"t": 0.00},
		{"t": 0.10, "ease": "out", "hips": Vector3(0.06, -0.02, 0.0), "hips_rot": Vector3(0.0, 10.0, 8.0), "spine": Vector3(-5.0, -25.0, 14.0), "head": Vector3(0.0, -15.0, 12.0),
			"arm_r": "out", "arm_l": "up", "leg_r": "plant", "leg_l": "plant"},
		{"t": 0.42, "ease": "in", "hips": Vector3(0.30, -0.22, 0.05), "hips_rot": Vector3(5.0, 35.0, 38.0), "spine": Vector3(0.0, -10.0, 8.0), "head": Vector3(0.0, 0.0, 10.0),
			"arm_r": "out_low", "arm_l": "up", "leg_r": "plant", "leg_l": "plant"},
		{"t": 0.95, "ease": "in", "hips": Vector3(0.90, 0.0, 0.0), "hips_rot": Vector3(10.0, 45.0, 90.0), "spine": Vector3(0.0, 0.0, 0.0), "head": Vector3(0.0, 0.0, -6.0), "ground": true,
			"arm_r": "stretch", "arm_l": "across", "leg_r": "folded", "leg_l": "sprawl"},
		{"t": 1.45, "ease": "out", "hips": Vector3(0.95, 0.0, 0.0), "hips_rot": Vector3(8.0, 50.0, 90.0), "spine": Vector3(0.0, 4.0, 0.0), "head": Vector3(0.0, 0.0, -8.0), "ground": true,
			"arm_r": "stretch", "arm_l": "across", "leg_r": "folded", "leg_l": "folded"},
	]}},
	"death_from_right": {"fk": {"mirror_of": "death_from_left"}},
	# A blow to the head: the head snaps back, the legs go at once, the body folds onto its knees and rolls over.
	"death_head": {"fk": {"keys": [
		{"t": 0.00},
		{"t": 0.08, "ease": "out", "hips": Vector3(0.0, -0.03, -0.02), "hips_rot": Vector3(-3.0, 0.0, 0.0), "spine": Vector3(-8.0, 0.0, 0.0), "head": Vector3(-35.0, 0.0, 0.0),
			"arm_r": "up", "arm_l": "out", "leg_r": "plant", "leg_l": "plant"},
		{"t": 0.30, "ease": "in", "hips": Vector3(0.0, -0.40, -0.04), "hips_rot": Vector3(6.0, 0.0, 0.0), "spine": Vector3(22.0, 0.0, 0.0), "head": Vector3(30.0, 0.0, 5.0),
			"arm_r": "down", "arm_l": "down", "leg_r": "plant", "leg_l": "plant"},
		{"t": 0.65, "ease": "smooth", "hips": Vector3(0.08, -0.56, 0.18), "hips_rot": Vector3(22.0, 10.0, 16.0), "spine": Vector3(40.0, 0.0, 8.0), "head": Vector3(25.0, 0.0, 20.0),
			"arm_r": "down", "arm_l": "across", "leg_r": "plant", "leg_l": "plant"},
		{"t": 1.10, "ease": "in", "hips": Vector3(0.15, 0.0, 0.55), "hips_rot": Vector3(70.0, 15.0, 40.0), "spine": Vector3(10.0, 0.0, 6.0), "head": Vector3(10.0, 0.0, 15.0), "ground": true,
			"arm_r": "stretch", "arm_l": "down", "leg_r": "folded", "leg_l": "trail"},
		{"t": 1.50, "ease": "out", "hips": Vector3(0.15, 0.0, 0.55), "hips_rot": Vector3(72.0, 18.0, 44.0), "spine": Vector3(8.0, 0.0, 6.0), "head": Vector3(8.0, 0.0, 18.0), "ground": true,
			"arm_r": "stretch", "arm_l": "down", "leg_r": "folded", "leg_l": "trail"},
	]}},
	"death_head_m": {"fk": {"mirror_of": "death_head"}},
	# A blow to the legs: one leg gives, the knee hits the ground, the body topples forward.
	"death_legs": {"fk": {"keys": [
		{"t": 0.00},
		{"t": 0.12, "ease": "out", "hips": Vector3(0.10, -0.16, 0.05), "hips_rot": Vector3(6.0, 0.0, 12.0), "spine": Vector3(12.0, 0.0, -6.0), "head": Vector3(8.0, 0.0, -4.0),
			"arm_r": "out", "arm_l": "out", "leg_r": {"frame": "unit", "target": Vector3(0.0, 0.10, -0.25), "hint": Vector3(0.0, 0.3, 1.0)}, "leg_l": "plant"},
		{"t": 0.42, "ease": "in", "hips": Vector3(0.08, -0.38, 0.22), "hips_rot": Vector3(24.0, 0.0, 10.0), "spine": Vector3(28.0, 0.0, 0.0), "head": Vector3(14.0, 0.0, 0.0),
			"arm_r": "reach", "arm_l": "brace", "leg_r": "kneel", "leg_l": "plant"},
		{"t": 0.95, "ease": "in", "hips": Vector3(0.10, 0.0, 0.70), "hips_rot": Vector3(82.0, -10.0, -25.0), "spine": Vector3(6.0, 0.0, 0.0), "head": Vector3(8.0, 0.0, 0.0), "ground": true,
			"arm_r": "stretch", "arm_l": "out_low", "leg_r": "trail", "leg_l": "folded"},
		{"t": 1.40, "ease": "out", "hips": Vector3(0.10, 0.0, 0.74), "hips_rot": Vector3(84.0, -12.0, -28.0), "spine": Vector3(4.0, 0.0, 0.0), "head": Vector3(6.0, 0.0, 0.0), "ground": true,
			"arm_r": "stretch", "arm_l": "out_low", "leg_r": "trail", "leg_l": "folded"},
	]}},
	"death_legs_m": {"fk": {"mirror_of": "death_legs"}},
	# A heavy blow from the front: thrown back, two stumbling steps, then down.
	"death_heavy_front": {"fk": {"keys": [
		{"t": 0.00},
		{"t": 0.08, "ease": "out", "hips": Vector3(0.0, -0.04, -0.18), "hips_rot": Vector3(-12.0, 0.0, 0.0), "spine": Vector3(-30.0, 0.0, 0.0), "head": Vector3(-38.0, 0.0, 0.0),
			"arm_r": "up_back", "arm_l": "out", "leg_r": {"frame": "unit", "target": Vector3(0.0, 0.06, -0.40), "hint": Vector3(0.0, 0.2, 1.0)}, "leg_l": "plant"},
		{"t": 0.30, "ease": "smooth", "hips": Vector3(0.0, -0.08, -0.52), "hips_rot": Vector3(-24.0, 0.0, 0.0), "spine": Vector3(-20.0, 0.0, 0.0), "head": Vector3(-22.0, 0.0, 0.0),
			"arm_r": "out", "arm_l": "up", "leg_r": {"frame": "unit", "target": Vector3(0.0, 0.0, -0.42), "hint": Vector3(0.0, 0.2, 1.0)}, "leg_l": {"frame": "unit", "target": Vector3(0.0, 0.08, -0.62), "hint": Vector3(0.0, 0.2, 1.0)}},
		{"t": 0.58, "ease": "smooth", "hips": Vector3(0.0, -0.22, -0.95), "hips_rot": Vector3(-42.0, 0.0, 0.0), "spine": Vector3(-12.0, 0.0, 0.0), "head": Vector3(-12.0, 0.0, 0.0),
			"arm_r": "up", "arm_l": "out", "leg_r": {"frame": "unit", "target": Vector3(0.0, 0.12, -1.00), "hint": Vector3(0.0, 0.2, 1.0)}, "leg_l": {"frame": "unit", "target": Vector3(0.0, 0.0, -0.80), "hint": Vector3(0.0, 0.2, 1.0)}},
		{"t": 1.10, "ease": "in", "hips": Vector3(0.0, 0.0, -1.60), "hips_rot": Vector3(-90.0, 0.0, 0.0), "spine": Vector3(-2.0, 0.0, 0.0), "head": Vector3(-6.0, 0.0, 0.0), "ground": true,
			"arm_r": "out", "arm_l": "out_low", "leg_r": "sprawl_wide", "leg_l": "sprawl"},
		{"t": 1.60, "ease": "out", "hips": Vector3(0.0, 0.0, -1.68), "hips_rot": Vector3(-90.0, -6.0, 0.0), "spine": Vector3(0.0, 0.0, 0.0), "head": Vector3(-2.0, -10.0, -4.0), "ground": true,
			"arm_r": "out_low", "arm_l": "out", "leg_r": "sprawl", "leg_l": "sprawl_wide"},
	]}},
	# A heavy blow from behind: pitched forward, two stumbling steps, then down on the face.
	"death_heavy_back": {"fk": {"keys": [
		{"t": 0.00},
		{"t": 0.08, "ease": "out", "hips": Vector3(0.0, -0.04, 0.20), "hips_rot": Vector3(10.0, 0.0, 0.0), "spine": Vector3(-28.0, 0.0, 0.0), "head": Vector3(-34.0, 0.0, 0.0),
			"arm_r": "back", "arm_l": "back", "leg_r": {"frame": "unit", "target": Vector3(0.0, 0.06, 0.40), "hint": Vector3(0.0, 0.2, 1.0)}, "leg_l": "plant"},
		{"t": 0.32, "ease": "smooth", "hips": Vector3(0.0, -0.10, 0.56), "hips_rot": Vector3(26.0, 0.0, 0.0), "spine": Vector3(10.0, 0.0, 0.0), "head": Vector3(0.0, 0.0, 0.0),
			"arm_r": "reach", "arm_l": "up", "leg_r": {"frame": "unit", "target": Vector3(0.0, 0.0, 0.50), "hint": Vector3(0.0, 0.2, 1.0)}, "leg_l": {"frame": "unit", "target": Vector3(0.0, 0.10, 0.70), "hint": Vector3(0.0, 0.2, 1.0)}},
		{"t": 0.60, "ease": "smooth", "hips": Vector3(0.0, -0.24, 1.00), "hips_rot": Vector3(46.0, 0.0, 0.0), "spine": Vector3(14.0, 0.0, 0.0), "head": Vector3(-8.0, 0.0, 0.0),
			"arm_r": "reach", "arm_l": "reach", "leg_r": {"frame": "unit", "target": Vector3(0.0, 0.0, 0.85), "hint": Vector3(0.0, 0.2, 1.0)}, "leg_l": {"frame": "unit", "target": Vector3(0.0, 0.10, 1.00), "hint": Vector3(0.0, 0.2, 1.0)}},
		{"t": 1.10, "ease": "in", "hips": Vector3(0.0, 0.0, 1.75), "hips_rot": Vector3(90.0, 0.0, 0.0), "spine": Vector3(2.0, 0.0, 0.0), "head": Vector3(12.0, 0.0, 0.0), "ground": true,
			"arm_r": "stretch", "arm_l": "stretch", "leg_r": "trail", "leg_l": "sprawl"},
		{"t": 1.60, "ease": "out", "hips": Vector3(0.0, 0.0, 1.82), "hips_rot": Vector3(90.0, 8.0, 0.0), "spine": Vector3(0.0, 0.0, 0.0), "head": Vector3(10.0, 12.0, 4.0), "ground": true,
			"arm_r": "out_low", "arm_l": "stretch", "leg_r": "sprawl", "leg_l": "trail"},
	]}},
	# Running when the blow lands: the body goes on, tips forward and skids on its front.
	"death_run": {"fk": {"keys": [
		{"t": 0.00},
		{"t": 0.10, "ease": "out", "hips": Vector3(0.0, -0.04, 0.30), "hips_rot": Vector3(16.0, 0.0, 0.0), "spine": Vector3(14.0, 0.0, 0.0), "head": Vector3(6.0, 0.0, 0.0),
			"arm_r": "reach", "arm_l": "back", "leg_r": {"frame": "unit", "target": Vector3(0.0, 0.18, 0.55), "hint": Vector3(0.0, 0.2, 1.0)}, "leg_l": {"frame": "unit", "target": Vector3(0.0, 0.05, -0.20), "hint": Vector3(0.0, 0.2, 1.0)}},
		{"t": 0.36, "ease": "in", "hips": Vector3(0.05, -0.26, 1.00), "hips_rot": Vector3(48.0, 6.0, 6.0), "spine": Vector3(14.0, 0.0, 0.0), "head": Vector3(-6.0, 0.0, 0.0),
			"arm_r": "reach", "arm_l": "reach", "leg_r": "kick", "leg_l": "trail"},
		{"t": 0.75, "ease": "in", "hips": Vector3(0.10, 0.0, 2.10), "hips_rot": Vector3(86.0, 10.0, 8.0), "spine": Vector3(4.0, 0.0, 0.0), "head": Vector3(-10.0, 0.0, 0.0), "ground": true,
			"arm_r": "stretch", "arm_l": "stretch", "leg_r": "trail", "leg_l": "sprawl"},
		{"t": 1.25, "ease": "out", "hips": Vector3(0.10, 0.0, 2.25), "hips_rot": Vector3(90.0, 12.0, 8.0), "spine": Vector3(0.0, 0.0, 0.0), "head": Vector3(-6.0, 10.0, 0.0), "ground": true,
			"arm_r": "out_low", "arm_l": "stretch", "leg_r": "sprawl", "leg_l": "trail"},
	]}},
	"death_run_m": {"fk": {"mirror_of": "death_run"}},
	# A death without a blow: the legs give way, the body slumps and rolls onto its side.
	"death_collapse": {"fk": {"keys": [
		{"t": 0.00},
		{"t": 0.30, "ease": "in", "hips": Vector3(0.0, -0.40, -0.05), "hips_rot": Vector3(4.0, 0.0, 0.0), "spine": Vector3(16.0, 0.0, 0.0), "head": Vector3(12.0, 0.0, 0.0),
			"arm_r": "down", "arm_l": "down", "leg_r": "plant", "leg_l": "plant"},
		{"t": 0.70, "ease": "smooth", "hips": Vector3(0.05, -0.58, 0.10), "hips_rot": Vector3(18.0, 0.0, 10.0), "spine": Vector3(30.0, 0.0, 8.0), "head": Vector3(20.0, 0.0, 15.0),
			"arm_r": "down", "arm_l": "across", "leg_r": "plant", "leg_l": "plant"},
		{"t": 1.15, "ease": "in", "hips": Vector3(0.12, 0.0, 0.45), "hips_rot": Vector3(66.0, 12.0, 35.0), "spine": Vector3(8.0, 0.0, 6.0), "head": Vector3(8.0, 0.0, 14.0), "ground": true,
			"arm_r": "stretch", "arm_l": "down", "leg_r": "folded", "leg_l": "trail"},
		{"t": 1.65, "ease": "out", "hips": Vector3(0.12, 0.0, 0.45), "hips_rot": Vector3(68.0, 14.0, 38.0), "spine": Vector3(6.0, 0.0, 6.0), "head": Vector3(6.0, 0.0, 16.0), "ground": true,
			"arm_r": "stretch", "arm_l": "down", "leg_r": "folded", "leg_l": "trail"},
	]}},
}


## The limb of a key as a dictionary {frame, target, hint}; empty = leave the guard pose.
static func limb(spec: Variant, is_arm: bool) -> Dictionary:
	if spec is String or spec is StringName:
		if spec == "guard" or spec == "stand":
			return {}
		return ((ARMS if is_arm else LEGS)[String(spec)] as Dictionary).duplicate()
	if spec is Dictionary:
		return (spec as Dictionary).duplicate()
	if spec is Array:
		var a: Dictionary = limb(spec[0], is_arm)
		var b: Dictionary = limb(spec[1], is_arm)
		var w: float = float(spec[2])
		return {"frame": a.get("frame", b.get("frame", "chest")), "target": (a["target"] as Vector3).lerp(b["target"] as Vector3, w),
				"hint": (a.get("hint", Vector3.ZERO) as Vector3).lerp(b.get("hint", Vector3.ZERO) as Vector3, w)}
	return {}


## The keys of a clip with left and right swapped.
static func mirrored_keys(keys: Array) -> Array:
	var out: Array = []
	for key: Dictionary in keys:
		var m: Dictionary = key.duplicate(true)
		if m.has("hips"):
			var h: Vector3 = m["hips"]
			m["hips"] = Vector3(-h.x, h.y, h.z)
		for name: String in ["hips_rot", "spine", "head"]:
			if m.has(name):
				var e: Vector3 = m[name]
				m[name] = Vector3(e.x, -e.y, -e.z)
		var arm_r: Variant = m.get("arm_r", "guard")
		m["arm_r"] = m.get("arm_l", "guard")
		m["arm_l"] = arm_r
		var leg_r: Variant = m.get("leg_r", "plant")
		m["leg_r"] = m.get("leg_l", "plant")
		m["leg_l"] = leg_r
		out.append(m)
	return out
