"""Swords of phase 2b: the arming sword (V1, Oakeshott type XV blade) and the hand-and-a-half longsword (V2).

Origin at the lowest point of the pommel, blade along +Y, the flat of the blade facing +Z / -Z (the edges are along X).
Markers: Grip (middle of the grip, +Y up the blade), GripOff (second hand, longsword), TraceGuard (the guard, where the
blade starts: what the weapon trace sweeps from) and TraceTip (the point).

Blade: a flat hexagonal section (type XV: slender, tapering to an acute point for thrusting against mail and plate; the
type XVIII of the longsword has the same family of section), a few nicks cut in the edges (real geometry, visible in first
person), a wheel pommel, a crossguard that droops towards the blade with swelling ends, a grip of leather wound with cord.
"""
import math

from wl_lib import *  # noqa: F401,F403

ARMING = dict(
	pommel_r=0.0235, pommel_h=0.030, button_r=0.0075, grip_len=0.099, grip_r=0.0138, grip_bands=7,
	guard_half=0.092, guard_h=0.016, guard_d=0.026, guard_droop=0.007, guard_knob=0.0085, guard_block=(0.040, 0.030),
	blade_len=0.815, blade_w=0.046, blade_h=0.0068, blade_flat=0.38, taper=1.45,
	nicks=[(0.52, "a", 0.0020), (0.67, "b", 0.0015), (0.79, "a", 0.0011)], two_hand=False,
)
LONG = dict(
	pommel_r=0.0285, pommel_h=0.036, button_r=0.0085, grip_len=0.205, grip_r=0.0148, grip_bands=14,
	guard_half=0.112, guard_h=0.018, guard_d=0.028, guard_droop=0.012, guard_knob=0.0095, guard_block=(0.044, 0.032),
	blade_len=0.880, blade_w=0.050, blade_h=0.0078, blade_flat=0.30, taper=1.25,
	nicks=[(0.35, "b", 0.0018), (0.58, "a", 0.0022), (0.71, "b", 0.0013), (0.86, "a", 0.0010)], two_hand=True,
)


def _sword(d: Detail, P: dict) -> Model:
	m = Model()
	mb = m.mb
	seg = d.pick(18, 12, 7)
	y_button = 0.005
	y_pommel0 = y_button
	y_pommel1 = y_pommel0 + P["pommel_h"]
	y_grip0 = y_pommel1
	y_grip1 = y_grip0 + P["grip_len"]
	y_guard0 = y_grip1
	y_guard1 = y_guard0 + P["guard_h"]
	y_guard_mid = (y_guard0 + y_guard1) / 2
	y_tip = y_guard1 + P["blade_len"]
	r, h = P["pommel_r"], P["pommel_h"]
	# Peen button, then the wheel pommel (a flattened disc with a rounded rim).
	lathe(mb, [(0, 0.0), (P["button_r"] * 0.8, 0.0), (P["button_r"], 0.0015), (P["button_r"], y_button), (0, y_button)], "steel", G(0, 0, 0), segments=seg, wear=1.0)
	if d.level == 0:
		prof = [(0, y_pommel0), (r * 0.55, y_pommel0), (r * 0.86, y_pommel0 + 0.12 * h), (r * 0.98, y_pommel0 + 0.30 * h), (r, y_pommel0 + 0.5 * h),
				(r * 0.98, y_pommel0 + 0.70 * h), (r * 0.86, y_pommel0 + 0.88 * h), (r * 0.55, y_pommel1), (0, y_pommel1)]
	else:
		prof = [(0, y_pommel0), (r * 0.8, y_pommel0), (r, y_pommel0 + 0.5 * h), (r * 0.8, y_pommel1), (0, y_pommel1)]
	lathe(mb, prof, "steel", G(0, 0, 0), segments=seg, wear=1.0)
	# Grip: oval section, swelling in the middle, wound with cord (bands of the radius).
	stations = d.pick(P["grip_bands"] * 4 + 1, 7, 3)
	gr = P["grip_r"]

	def grip_section(i: int, t: float) -> list:
		swell = 1.0 + 0.10 * math.sin(math.pi * t)
		band = 1.0 + (0.045 * (0.5 + 0.5 * math.cos(2 * math.pi * P["grip_bands"] * t)) if d.level == 0 else 0.0)
		return circle(gr * swell * band, seg, 1.12, 1.0)

	sweep(mb, [G(0, y_grip0 + (y_grip1 - y_grip0) * i / (stations - 1), 0) for i in range(stations)], grip_section, "leather_dark", up=G(0, 0, 1), wear=0.25, dirt=1.1)
	# Crossguard: a block and two drooping arms with swelling ends.
	bx, bz = P["guard_block"]
	box(mb, G(0, y_guard0, 0), G(0, y_guard1, 0), bx, bz, "steel", up=G(0, 0, 1), chamfer=0.0012)
	arm_pts = d.pick(10, 6, 3)
	for sign in (1, -1):
		path = []
		for i in range(arm_pts):
			t = i / (arm_pts - 1)
			x = sign * (bx / 2 + (P["guard_half"] - bx / 2) * t)
			path.append(G(x, y_guard_mid - P["guard_droop"] * t * t, 0))
		sweep(mb, path, lambda i, t: rect(P["guard_h"] * (1.0 - 0.32 * t) * (1.0 + 0.5 * max(0.0, t - 0.82) * 4), P["guard_d"] * (1.0 - 0.42 * t), 0.0012 if d.level == 0 else 0.0),
			"steel", up=G(0, 0, 1), smooth=False, caps=(False, True))
		if d.level < 2:
			sphere(mb, path[-1], P["guard_knob"], d.pick(10, 7, 5), d.pick(7, 5, 4), "steel", axis=G(1, 0, 0))
	# Blade: hexagonal section, width and thickness tapering to the point, with nicks cut in the edges.
	w0, h0, flat = P["blade_w"], P["blade_h"], P["blade_flat"]
	count = d.pick(34, 12, 6)
	ts = [i / (count - 1) for i in range(count)]
	if d.level == 0:
		extra = []
		for (tn, _side, _depth) in P["nicks"]:
			extra += [tn - 0.012, tn - 0.004, tn, tn + 0.004, tn + 0.012]
		ts = sorted(set([round(t, 5) for t in ts] + [round(t, 5) for t in extra if 0.0 < t < 1.0]))
	ts[-1] = 0.995

	def blade_section(i: int, t: float) -> list:
		tt = ts[i]
		width = w0 * (1.0 - tt ** P["taper"]) ** 0.85
		half_a, half_b = width / 2, width / 2
		if d.level == 0:
			for (tn, side, depth) in P["nicks"]:
				k = max(0.0, 1.0 - abs(tt - tn) / 0.010)
				if side == "a":
					half_a -= depth * k
				else:
					half_b -= depth * k
		thick = h0 * (1.0 - 0.45 * tt)
		xa, xb = half_a, half_b
		return [(-xa, 0.0, 'c'), (-xa * flat, -thick / 2, 'c'), (xb * flat, -thick / 2, 'c'), (xb, 0.0, 'c'), (xb * flat, thick / 2, 'c'), (-xa * flat, thick / 2, 'c')]

	path = [G(0, y_guard1 + P["blade_len"] * tt, 0) for tt in ts]
	sweep(mb, path, blade_section, "steel", up=G(0, 0, 1), caps=(False, True), wear=1.0, dirt=0.7)
	# Markers and collision.
	m.marker("Grip", G(0, y_grip0 + (0.72 if P["two_hand"] else 0.5) * P["grip_len"], 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	if P["two_hand"]:
		m.marker("GripOff", G(0, y_grip0 + 0.22 * P["grip_len"], 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("TraceGuard", G(0, y_guard_mid, 0))
	m.marker("TraceTip", G(0, y_tip, 0))
	m.marker("Pommel", G(0, 0, 0))
	ring = lambda y, rad: [G(rad * math.cos(a), y, rad * math.sin(a)) for a in [2 * math.pi * k / 10 for k in range(10)]]
	m.hull("Handle", ring(0.0, P["button_r"]) + ring(y_pommel0 + 0.1 * h, r) + ring(y_pommel1 - 0.1 * h, r) + ring(y_grip1, gr * 1.1))
	m.hull("Guard", box_points(G(0, y_guard_mid, 0), G(P["guard_half"] + P["guard_knob"], P["guard_h"] / 2, P["guard_d"] / 2)))
	m.hull("Blade", [G(sx * w0 / 2, y_guard1, sz * h0 / 2) for sx in (-1, 1) for sz in (-1, 1)] + [G(sx * w0 * 0.3, y_guard1 + P["blade_len"] * 0.45, sz * h0 * 0.4) for sx in (-1, 1) for sz in (-1, 1)] + [G(0, y_tip, 0)])
	return m


def build_arming(d: Detail, state=None) -> Model:
	return _sword(d, ARMING)


def build_long(d: Detail, state=None) -> Model:
	return _sword(d, LONG)
