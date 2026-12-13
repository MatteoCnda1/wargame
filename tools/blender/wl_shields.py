"""Shields of phase 2b: the heater shield (écu) and the round shield (rondache), both candidates for the swordsman, and the
pavise of the crossbowman.

Origin: the centre of the face, front apex at z = 0. The face looks along +Z, the body of the shield is behind it (-Z), up is +Y.
The back (what the player sees in first person) carries the arm straps (enarmes) and the hand grip. The painted face is the
`shield_paint` material (UV2 = the silhouette mapped to 0..1, for the blazon). Markers: Grip (hand), ArmStrap (forearm),
ShieldCentre (the middle of the face); the pavise also GroundContact (bottom edge) and PropFoot.
"""
import math

from wl_lib import *  # noqa: F401,F403


def _outward(points: list, centre: tuple, d: float) -> list:
	out = []
	for (x, y) in points:
		vx, vy = x - centre[0], y - centre[1]
		length = math.hypot(vx, vy) or 1.0
		out.append((x + d * vx / length, y + d * vy / length))
	return out


def heater_outline(n_top: int, n_side: int, n_curve: int) -> list:
	w, y_top, y_bot = 0.25, 0.29, -0.43
	pts = []
	for i in range(n_top):
		x = w - 2 * w * i / n_top
		pts.append((x, y_top + 0.022 * (1 - (x / w) ** 2)))
	for i in range(n_side):
		pts.append((-w, y_top - (y_top - 0.0) * i / n_side))
	for k in range(n_curve + 1):
		t = k / n_curve
		pts.append((-w * (1 - t ** 2.1) ** 0.55, y_bot * t))
	for k in range(n_curve - 1, -1, -1):
		t = k / n_curve
		pts.append((w * (1 - t ** 2.1) ** 0.55, y_bot * t))
	for i in range(n_side - 1, 0, -1):
		pts.append((w, y_top - (y_top - 0.0) * i / n_side))
	return pts


def _straps(m: Model, d: Detail, z_back, y_strap: list, half: float, height: float, y_grip: float, grip_half: float, grip_depth: float) -> None:
	"""Two arm straps (loops) and a hand grip on the back. `z_back(x, y)` is the back surface."""
	mb = m.mb
	n = d.pick(9, 5, 3)
	for y0 in y_strap:
		path = []
		for i in range(n):
			x = -half + 2 * half * i / (n - 1)
			lift = height * (1 - (x / half) ** 2) ** 0.7
			path.append(G(x, y0, z_back(x, y0) - lift - 0.002))
		sweep(mb, path, rect(0.040, 0.0045, 0.0006), "leather_dark", up=G(0, 0, 1), smooth=True, wear=0.3, dirt=1.1)
		if d.level < 2:
			for sx in (-1, 1):
				sphere(mb, G(sx * half, y0, z_back(sx * half, y0) - 0.002), 0.0075, d.pick(8, 5, 4), d.pick(5, 3, 3), "iron", axis=G(0, 0, -1), stretch=0.55)
	# Hand grip: a wooden bar wrapped in leather, held by two small straps.
	a = G(-grip_half, y_grip, z_back(-grip_half, y_grip) - grip_depth)
	b = G(grip_half, y_grip, z_back(grip_half, y_grip) - grip_depth)
	sweep(mb, [a, (a + b) / 2, b], lambda i, t: circle(0.0135 * (1.0 + 0.12 * math.sin(math.pi * t)), d.pick(12, 8, 5)), "leather_dark", up=G(0, 0, 1), wear=0.3, dirt=1.1)
	if d.level < 2:
		for sx in (-1, 1):
			x = sx * grip_half * 0.95
			box(mb, G(x, y_grip, z_back(x, y_grip) - 0.002), G(x, y_grip, z_back(x, y_grip) - grip_depth + 0.004), 0.026, 0.012, "leather_dark", up=G(1, 0, 0), chamfer=0.001)
	m.marker("Grip", G(0, y_grip, z_back(0, y_grip) - grip_depth), up=G(1, 0, 0), forward=G(0, 0, -1))
	m.marker("ArmStrap", G(0, sum(y_strap) / len(y_strap), z_back(0, 0) - height * 0.6), up=G(0, 1, 0), forward=G(0, 0, -1))


def _rim(m: Model, d: Detail, outline: list, centre: tuple, dish, mat: str, width: float, thick_z: float, plate_thick: float) -> None:
	"""A band along the edge of the silhouette, covering the rim of the plate."""
	pts = _outward(outline, centre, 0.0)
	path = [G(x, y, dish(x, y) - plate_thick * 0.5) for (x, y) in pts]
	sweep(m.mb, path, rect(width, thick_z, 0.0012 if d.level == 0 else 0.0), mat, up=G(0, 0, 1), closed_path=True, smooth=False, wear=1.0, dirt=0.8)


def _rivets(m: Model, d: Detail, outline: list, centre: tuple, dish, every: int, inset: float, plate_thick: float) -> None:
	if d.level > 0:
		return
	pts = _outward(outline, centre, -inset)
	for i in range(0, len(pts), every):
		x, y = pts[i]
		sphere(m.mb, G(x, y, dish(x, y) + 0.003), 0.0072, 7, 4, "iron", axis=G(0, 0, 1), stretch=0.55)


def _hull_plate(m: Model, name: str, outline: list, dish, plate_thick: float, extra: float = 0.0) -> None:
	"""Convex hull of the shield: the front surface (rim and middle) and the back surface 1.6 cm behind the plate (straps and rib)."""
	pts = []
	for scale in (1.0, 0.5, 0.0):
		for (x, y) in outline[::max(1, len(outline) // 18)]:
			x, y = x * scale, y * scale
			pts.append(G(x, y, dish(x, y) + extra))
			pts.append(G(x, y, dish(x, y) - plate_thick - 0.016))
	m.hull(name, pts)


def build_heater(d: Detail, state=None) -> Model:
	m = Model()
	mb = m.mb
	outline = heater_outline(*d.pick((12, 4, 10), (6, 2, 5), (4, 1, 3)))
	centre = (0.0, 0.0)
	plate_thick = 0.014

	def dish(x: float, y: float) -> float:
		return -0.05 * (x / 0.25) ** 2 - 0.012 * (y / 0.35) ** 2

	steps = d.pick([1.0, 0.86, 0.68, 0.5, 0.32, 0.15, 0.0], [1.0, 0.6, 0.25, 0.0], [1.0, 0.45, 0.0])
	plate(mb, outline, G(0, 0, 0), G(1, 0, 0), G(0, 1, 0), G(0, 0, 1), "shield_paint", "ash", "ash", plate_thick, dish=dish, steps=steps, center=centre,
		wear=1.0, dirt=1.0, uv2=True, rim_thickness=0.012)
	_rim(m, d, outline, centre, dish, "leather_tan", 0.026, 0.020, plate_thick)
	_rivets(m, d, outline, centre, dish, 3, 0.022, plate_thick)

	def z_back(x: float, y: float) -> float:
		return dish(x, y) - plate_thick

	# A short vertical rib of wood on the back, behind the grip.
	if d.level < 2:
		rib = [G(0, y, z_back(0, y) - 0.007) for y in (-0.30, -0.1, 0.1, 0.27)]
		sweep(mb, rib, rect(0.05, 0.014, 0.001), "ash", up=G(0, 0, 1), smooth=False, wear=0.8)
	_straps(m, d, z_back, [0.02, -0.15], 0.062, 0.042, 0.215, 0.06, 0.044)
	m.marker("ShieldCentre", G(0, 0, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	_hull_plate(m, "Shield", outline, dish, plate_thick)
	return m


def build_round(d: Detail, state=None) -> Model:
	m = Model()
	mb = m.mb
	radius = 0.31
	n = d.pick(40, 22, 12)
	outline = [(radius * math.cos(2 * math.pi * i / n), radius * math.sin(2 * math.pi * i / n)) for i in range(n)]
	centre = (0.0, 0.0)
	plate_thick = 0.013

	def dish(x: float, y: float) -> float:
		return -0.07 * (math.hypot(x, y) / radius) ** 2

	steps = d.pick([1.0, 0.9, 0.78, 0.64, 0.5, 0.36, 0.22, 0.0], [1.0, 0.75, 0.5, 0.25, 0.0], [1.0, 0.5, 0.0])
	plate(mb, outline, G(0, 0, 0), G(1, 0, 0), G(0, 1, 0), G(0, 0, 1), "shield_paint", "ash", "ash", plate_thick, dish=dish, steps=steps, center=centre,
		uv2=True, rim_thickness=0.012)
	_rim(m, d, outline, centre, dish, "iron", 0.024, 0.019, plate_thick)
	_rivets(m, d, outline, centre, dish, 4, 0.022, plate_thick)
	# Boss (umbo): a steel dome with a flange, riveted; its inside holds the hand.
	seg = d.pick(24, 14, 8)
	r0 = 0.078
	prof = [(0, 0.058), (0.02, 0.0575), (0.04, 0.052), (0.06, 0.04), (0.071, 0.026), (0.074, 0.016), (0.083, 0.011), (0.1, 0.006), (0.1, 0.003), (0.083, 0.003), (0.074, 0.0)] if d.level == 0 else \
		[(0, 0.058), (0.05, 0.048), (0.074, 0.02), (0.1, 0.006), (0.1, 0.002)]
	lathe(mb, prof, "steel", G(0, 0, 0.002), G(0, 0, 1), seg, ref=G(1, 0, 0), wear=1.0, dirt=0.8)
	if d.level == 0:
		for k in range(6):
			a = 2 * math.pi * k / 6
			sphere(mb, G(0.091 * math.cos(a), 0.091 * math.sin(a), 0.011), 0.0065, 7, 4, "iron", axis=G(0, 0, 1), stretch=0.6)

	def z_back(x: float, y: float) -> float:
		return dish(x, y) - plate_thick

	_straps(m, d, z_back, [-0.12], 0.062, 0.04, 0.02, 0.055, 0.04)
	m.marker("ShieldCentre", G(0, 0, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	_hull_plate(m, "Shield", outline, dish, plate_thick, extra=0.0)
	m.hull("Boss", [G(0.1 * math.cos(a), 0.1 * math.sin(a), 0.004) for a in [2 * math.pi * k / 10 for k in range(10)]] + [G(0, 0, 0.06)])
	return m


def pavise_outline(n_top: int, n_side: int) -> list:
	w, h = 0.275, 0.62
	pts = []
	for i in range(n_top):  # top edge: a gentle gable, right -> left
		x = w - 2 * w * i / n_top
		pts.append((x, h + 0.045 * (1 - abs(x) / w) ** 1.3))
	for i in range(n_side):
		pts.append((-w, h - 2 * h * i / n_side))
	for i in range(n_top):  # bottom edge: left -> right, the corners slightly cut
		x = -w + 2 * w * i / n_top
		pts.append((x, -h - 0.0 * x))
	for i in range(n_side):
		pts.append((w, -h + 2 * h * i / n_side))
	return pts


def build_pavise(d: Detail, state=None) -> Model:
	m = Model()
	mb = m.mb
	outline = pavise_outline(*d.pick((10, 12), (6, 8), (4, 4)))
	centre = (0.0, 0.0)
	plate_thick = 0.018
	w = 0.275

	def dish(x: float, y: float) -> float:
		u = abs(x) / w
		ridge = -0.095 * math.sqrt(u * u + 0.02) + 0.0134
		return ridge - 0.012 * (y / 0.62) ** 2

	steps = d.pick([1.0, 0.85, 0.7, 0.55, 0.4, 0.22, 0.0], [1.0, 0.7, 0.4, 0.15, 0.0], [1.0, 0.5, 0.0])
	plate(mb, outline, G(0, 0, 0), G(1, 0, 0), G(0, 1, 0), G(0, 0, 1), "shield_paint", "ash", "ash", plate_thick, dish=dish, steps=steps, center=centre,
		uv2=True, rim_thickness=0.014)
	_rim(m, d, outline, centre, dish, "leather_tan", 0.03, 0.024, plate_thick)
	_rivets(m, d, outline, centre, dish, 4, 0.026, plate_thick)

	def z_back(x: float, y: float) -> float:
		return dish(x, y) - plate_thick

	# Back: the spine and two battens of oak, the hinged prop (étai) and its strap.
	n = d.pick(8, 4, 2)
	spine = [G(0, -0.58 + 1.16 * i / 6, z_back(0, 0) - 0.016) for i in range(7)]
	if d.level < 2:
		sweep(mb, spine, rect(0.058, 0.030, 0.0015), "oak", up=G(0, 0, 1), smooth=False, wear=0.9)
		for y0 in (0.30, -0.28):
			xs = [-0.245 + 0.49 * i / (n - 1) for i in range(max(n, 2))]
			sweep(mb, [G(x, y0, z_back(x, y0) - 0.012) for x in xs], rect(0.05, 0.022, 0.0012), "oak", up=G(0, 0, 1), smooth=False, wear=0.9)
	hinge = G(0, 0.40, z_back(0, 0) - 0.05)
	foot = G(0, -0.62, z_back(0, 0) - 0.43)
	sweep(mb, [hinge, (hinge + foot) / 2, foot], rect(0.034, 0.046, 0.002), "ash", up=G(1, 0, 0), smooth=False, wear=1.0, dirt=1.2)
	if d.level < 2:
		box(mb, G(-0.04, 0.40, hinge.z + 0.01), G(0.04, 0.40, hinge.z + 0.01), 0.03, 0.024, "iron", up=G(0, 0, 1), chamfer=0.001)
		sphere(mb, foot, 0.019, 8, 5, "iron", axis=(foot - hinge).normalized(), stretch=1.2)
	_straps(m, d, z_back, [0.12], 0.07, 0.045, 0.34, 0.055, 0.05)
	m.marker("ShieldCentre", G(0, 0, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("GroundContact", G(0, -0.62, -0.02), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("PropFoot", foot, up=G(0, 1, 0), forward=G(0, 0, 1))
	_hull_plate(m, "Shield", outline, dish, plate_thick)
	m.hull("Prop", [hinge + G(sx * 0.017, 0, sz * 0.02) for sx in (-1, 1) for sz in (-1, 1)] + [foot + G(sx * 0.017, 0, sz * 0.02) for sx in (-1, 1) for sz in (-1, 1)])
	return m
