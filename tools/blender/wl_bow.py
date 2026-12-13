"""The longbow of phase 2b (V1): a yew warbow, D section, horn nocks, leather-wrapped grip, hemp string with a served middle.

Origin at the centre of the grip. Long axis +Y, the bow shoots towards +Z: the belly (the face towards the archer) is -Z,
the back is +Z, and the braced limbs curve towards -Z (towards the archer), the way a braced longbow stands.

Two states with the same topology (the Godot import turns the second into the blend shape `drawn_71cm`):
    rest   braced: the string is straight from tip to tip, brace height (grip to string) 16 cm.
    drawn  the string pulled to 71 cm from the grip (the draw of a 28 inch arrow), the limbs bent more. The string keeps the
           same length: the bend of the limbs is solved for it (bisection, see `_solve_bend`), not drawn by eye.

Markers (rest state): Grip, NockingPoint (where the nock of the arrow sits on the string), StringCentre (the string at the
height of the grip centre), ArrowRest (where the arrow passes on the hand, to the left of the archer), and the same two
points of the drawn state, NockingPointDrawn and StringCentreDrawn.
Sizes: nock to nock 1.90 m (the Mary Rose bows are 1.87 to 2.11 m, Hildred 2011), D section 33 x 30 mm at the grip.
"""
import math

from wl_lib import *  # noqa: F401,F403

STATES = {"longbow": {"drawn_71cm": "drawn"}}

HALF = 0.95  # arc length of a limb from the grip centre to the tip
HANDLE = 0.09  # the stiff part of the handle (no bend)
BRACE = 0.16  # brace height (m)
DRAW = 0.71  # draw length (m)
NOCK_HEIGHT = 0.03  # height of the nocking point above the grip centre
NOCK_OFFSET = 0.021  # from the tip of the limb to the string groove of the horn nock


def _smooth(a: float, b: float, x: float) -> float:
	t = min(1.0, max(0.0, (x - a) / (b - a)))
	return t * t * (3.0 - 2.0 * t)


def _stiffness(s: float) -> float:
	"""How much of the bend is taken at arc length s: nothing in the handle, most of it in the middle of the limb, a bit less
	at the tip (tapered limbs are stiffer at the ends of a longbow than a plain arc would be)."""
	return _smooth(HANDLE, HANDLE + 0.30, s) * (1.0 - 0.45 * _smooth(0.70, HALF, s))


def _limb(bend: float, count: int) -> tuple:
	"""Points of the upper limb (y >= 0) and their tangents, for a bend factor (radians of tip deflection per unit stiffness)."""
	pts, tans = [], []
	y = z = angle = 0.0
	ds = HALF / (count - 1)
	for i in range(count):
		s = i * ds
		pts.append(G(0, y, z))
		tans.append(G(0, math.cos(angle), -math.sin(angle)))
		angle += bend * _stiffness(s + ds / 2) * ds
		y += math.cos(angle) * ds
		z -= math.sin(angle) * ds
	return pts, tans


def _tip(bend: float) -> Vector:
	"""Where the string is tied: on the horn nock, 21 mm beyond the tip of the limb along its tangent."""
	pts, tans = _limb(bend, 96)
	return pts[-1] + tans[-1] * NOCK_OFFSET


def _solve_bend() -> tuple:
	"""The bend of the braced bow (tip 16 cm in front of the grip line) and of the drawn bow (string of the same length)."""
	lo, hi = 0.0, 6.0
	for _ in range(60):
		mid = (lo + hi) / 2
		if -_tip(mid).z < BRACE:
			lo = mid
		else:
			hi = mid
	braced = (lo + hi) / 2
	tip = _tip(braced)
	string_len = abs(tip.y - NOCK_HEIGHT) + abs(tip.y + NOCK_HEIGHT)  # braced: the string is the chord, straight
	lo, hi = braced, braced * 6.0
	for _ in range(60):
		mid = (lo + hi) / 2
		t = _tip(mid)
		length = math.hypot(t.y - NOCK_HEIGHT, t.z + DRAW) + math.hypot(t.y + NOCK_HEIGHT, t.z + DRAW)
		if length > string_len:
			lo = mid
		else:
			hi = mid
	return braced, (lo + hi) / 2


BEND_BRACED, BEND_DRAWN = _solve_bend()


def build_longbow(d: Detail, state=None) -> Model:
	m = Model()
	mb = m.mb
	bend = BEND_DRAWN if state == "drawn" else BEND_BRACED
	count = d.pick(35, 15, 7)
	arc = d.pick(14, 7, 3)
	ring = d.pick(12, 8, 5)
	up, tup = _limb(bend, count)
	# One path from the lower tip, through the grip, to the upper tip (the lower limb is the mirror of the upper one).
	path = [G(0, -p.y, p.z) for p in reversed(up)] + up[1:]
	tans = [G(0, -t.y, t.z) for t in reversed(tup)] + tup[1:]
	s_of = [HALF - i * HALF / (len(up) - 1) for i in range(len(up))] + [(i + 1) * HALF / (len(up) - 1) for i in range(len(up) - 1)]

	def section(i: int, t: float) -> list:
		s = s_of[i]
		f = min(1.0, s / HALF)
		w = 0.0345 - 0.0185 * f ** 0.9
		th = 0.0310 - 0.0130 * f ** 1.2
		pts = [(w / 2, -th / 2, 'c')]
		for a in range(1, arc + 1):
			ang = math.pi * a / (arc + 1)
			pts.append((w / 2 * math.cos(ang), -th / 2 + th * math.sin(ang)))
		pts.append((-w / 2, -th / 2, 'c'))
		return pts

	sweep(mb, path, section, "yew", up=G(0, 0, 1), caps=(False, False), wear=0.9, dirt=1.0)
	# The caps are the nocks (horn), put on over the ends of the limbs.
	tips, ends = [path[0], path[-1]], [tans[0] * -1.0, tans[-1]]
	nock_points = []
	for tip, direction in zip(tips, ends):
		a = tip - direction * 0.012
		b = tip + direction * 0.030
		sweep(mb, [a, tip + direction * 0.004, b], lambda i, t: circle([0.0098, 0.0112, 0.0058][i], ring), "horn", caps=(True, True), wear=1.2)
		# The string groove: a small ring of dark dirt is left to the baker (crevice between the horn and the limb).
		nock_points.append(tip + direction * NOCK_OFFSET)
	# Leather grip: a wrap with two bindings at each end.
	wrap = [G(0, -0.078 + 0.156 * i / 7, 0) for i in range(8)]
	profile = [0.82, 1.0, 1.04, 1.04, 1.04, 1.04, 1.0, 0.82]
	sweep(mb, wrap, lambda i, t: circle(0.0215 * profile[i], ring, 1.0, 1.06), "leather_dark", caps=(True, True), wear=0.7, dirt=1.2)
	for y0 in (-0.078, 0.070):
		sweep(mb, [G(0, y0, 0), G(0, y0 + 0.008, 0)], lambda i, t: circle(0.0232, ring, 1.0, 1.06), "leather_tan", caps=(True, True), wear=0.6)
	# The string: hemp, served (thicker, wound with thread) for 7.5 cm each side of the nocking point.
	kink = G(0, NOCK_HEIGHT, -DRAW if state == "drawn" else nock_points[1].z)
	e_low, e_up = nock_points[0], nock_points[1]
	to_low, to_up = (e_low - kink).normalized(), (e_up - kink).normalized()
	spath = [e_low, kink + to_low * 0.080, kink + to_low * 0.075, kink, kink + to_up * 0.075, kink + to_up * 0.080, e_up]
	radii = [0.0017, 0.0017, 0.0027, 0.0027, 0.0027, 0.0017, 0.0017]
	sweep(mb, spath, lambda i, t: circle(radii[i], d.pick(6, 4, 3)), "linen", up=G(1, 0, 0), caps=(True, True), wear=0.2, dirt=0.5)
	# Markers (rest state; the drawn ones are put where the string goes when drawn).
	braced_z = _tip(BEND_BRACED).z
	m.marker("Grip", G(0, 0, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("NockingPoint", G(0, NOCK_HEIGHT, braced_z), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("StringCentre", G(0, 0, braced_z), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("NockingPointDrawn", G(0, NOCK_HEIGHT, -DRAW), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("StringCentreDrawn", G(0, 0, -DRAW), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("ArrowRest", G(0.021, NOCK_HEIGHT + 0.012, 0.0), up=G(0, 1, 0), forward=G(0, 0, 1))
	# Collision: the handle and two convex pieces per limb (a single hull of a curved limb would be a wide wedge).
	m.hull("Handle", box_points(G(0, 0, 0), G(0.023, 0.085, 0.024)))
	mid = len(up) - 1
	for name, sign in (("Upper", 1), ("Lower", -1)):
		span = [p for p in (up if sign > 0 else [G(0, -q.y, q.z) for q in up])]
		cuts = [0, mid // 2, mid]
		for k in range(2):
			pts = []
			for p in span[cuts[k]:cuts[k + 1] + 1]:
				pts += [p + G(sx * 0.016, 0, sz * 0.016) for sx in (-1, 1) for sz in (-1, 1)]
			m.hull(f"Limb{name}{k}", pts)
	return m
