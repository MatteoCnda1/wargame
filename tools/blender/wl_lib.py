"""Geometry toolkit of the weapon scripts (phase 2b). Blender 4.3, run in the background:

    blender -b --factory-startup --python-exit-code 1 --python tools/blender/build_weapons.py -- [--only name,name]

All the geometry is written in GODOT SPACE (X right, Y up, Z forward, metres) and converted when the
Blender objects are made; the glTF exporter converts it back, so what is modelled here is what Godot
gets. Conventions of the project: the long axis of a weapon is +Y (blade, shaft), the front of a shield
and the shooting direction of a bow, a crossbow or a projectile are +Z. Windings are counter-clockwise
seen from outside (right-handed), and `signed_volume()` is used by the self-test to check it.

Nothing here is random: same script, same Blender, same file. Textures are not made here: the meshes
carry UVs in metres divided by a tile size per material (TILE), a second UV set when asked (the blazon of
a shield) and three baked per-vertex values in the vertex colour:
    R  ambient occlusion (rays cast against the weapon itself, 24 fixed directions per vertex)
    G  edge wear (convex edges: worn bright metal, rubbed wood)
    B  dirt (crevices and a position noise)
The Godot shaders (game/weapons/*.gdshader) read them.
"""
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

# Metres of surface covered by one repeat of the texture of a material.
TILE = {
	"yew": 0.55, "walnut": 0.55, "ash": 0.55, "oak": 0.55, "paint_base": 0.7, "horn": 0.3,
	"steel": 0.45, "iron": 0.40, "leather_dark": 0.30, "leather_tan": 0.30, "linen": 0.25,
	"shield_paint": 0.7, "feather": 1.0,
}
AO_DIRECTIONS = 24
AO_DISTANCE = 0.14


def G(x: float, y: float, z: float) -> Vector:
	return Vector((x, y, z))


def to_blender(p: Vector) -> Vector:
	"""Godot space -> Blender space (a proper rotation: windings are kept)."""
	return Vector((p.x, -p.z, p.y))


class Detail:
	"""Level of detail being built (0 = finest). `pick(a, b, c)` returns the value of the level."""
	def __init__(self, level: int):
		self.level = level

	def pick(self, *values):
		return values[min(self.level, len(values) - 1)]


# --- The mesh being built --------------------------------------------------------------------------------------------

class MB:
	"""Vertices, faces with per-corner UVs, and per-vertex wear / dirt multipliers (Godot space)."""
	def __init__(self):
		self.P: list[Vector] = []
		self.WEAR: list[float] = []
		self.DIRT: list[float] = []
		self.F: list[tuple] = []  # (vids, uvs, uv2s or None, material id, smooth)

	def v(self, p: Vector, wear: float = 1.0, dirt: float = 1.0) -> int:
		self.P.append(Vector(p))
		self.WEAR.append(wear)
		self.DIRT.append(dirt)
		return len(self.P) - 1

	def face(self, vids: list, uvs: list, mat: str, smooth: bool = True, uv2: list | None = None) -> None:
		# A pole of a lathe repeats a vertex: drop consecutive duplicates (and the matching corners).
		keep = [i for i in range(len(vids)) if vids[i] != vids[i - 1]]
		if len(keep) < 3:
			return
		self.F.append(([vids[i] for i in keep], [uvs[i] for i in keep], None if uv2 is None else [uv2[i] for i in keep], mat, smooth))

	def tris(self) -> int:
		return sum(len(f[0]) - 2 for f in self.F)

	def materials(self) -> list:
		seen: list = []
		for f in self.F:
			if f[3] not in seen:
				seen.append(f[3])
		return seen

	def signed_volume(self) -> float:
		"""Volume enclosed by the faces, positive when the windings look outwards (closed parts only)."""
		total = 0.0
		for vids, _uvs, _uv2, _m, _s in self.F:
			a = self.P[vids[0]]
			for k in range(1, len(vids) - 1):
				total += a.dot(self.P[vids[k]].cross(self.P[vids[k + 1]])) / 6.0
		return total

	def bounds(self) -> tuple:
		lo = Vector((min(p.x for p in self.P), min(p.y for p in self.P), min(p.z for p in self.P)))
		hi = Vector((max(p.x for p in self.P), max(p.y for p in self.P), max(p.z for p in self.P)))
		return lo, hi


# --- Sections (2D, counter-clockwise in the local (right, up) plane; a third item 'c' marks a hard corner) -----------

def circle(radius: float, segments: int, sx: float = 1.0, sy: float = 1.0, phase: float = 0.0) -> list:
	return [(radius * sx * math.cos(phase + 2 * math.pi * i / segments), radius * sy * math.sin(phase + 2 * math.pi * i / segments)) for i in range(segments)]


def rect(w: float, h: float, chamfer: float = 0.0) -> list:
	"""Rectangle w (right) x h (up), hard corners, optionally chamfered."""
	x, y, c = w / 2, h / 2, min(chamfer, w / 2 - 1e-6, h / 2 - 1e-6)
	if c <= 0.0:
		return [(x, -y, 'c'), (x, y, 'c'), (-x, y, 'c'), (-x, -y, 'c')]
	return [(x, -y + c, 'c'), (x, y - c, 'c'), (x - c, y, 'c'), (-x + c, y, 'c'), (-x, y - c, 'c'), (-x, -y + c, 'c'), (-x + c, -y, 'c'), (x - c, -y, 'c')]


def poly(points: list, corners: bool = True) -> list:
	return [(p[0], p[1], 'c') if corners else (p[0], p[1]) for p in points]


def lens(w: float, h: float, segments: int = 6, sharp_edges: bool = True) -> list:
	"""A lenticular (pointed ellipse) section w across, h thick, with the two edges as hard corners."""
	pts = []
	for i in range(segments):  # lower half, left edge -> right edge
		t = i / segments
		pts.append((-w / 2 + w * t, -h / 2 * math.sin(math.pi * t)))
	pts[0] = (-w / 2, 0.0, 'c')
	pts.append((w / 2, 0.0, 'c'))
	for i in range(1, segments):  # upper half, right edge -> left edge
		t = i / segments
		pts.append((w / 2 - w * t, h / 2 * math.sin(math.pi * t)))
	# Counter-clockwise: lower half goes left -> right under the axis, upper half comes back over it.
	return pts


def hexagon(w: float, h: float, flat: float = 0.5) -> list:
	"""Flattened hexagonal section: the thickness peaks at a central ridge (blade of a type XV or XVIII sword)."""
	x = w / 2
	return [(-x, 0.0, 'c'), (-x * flat, -h / 2, 'c'), (x * flat, -h / 2, 'c'), (x, 0.0, 'c'), (x * flat, h / 2, 'c'), (-x * flat, h / 2, 'c')]


# --- Frames along a path -----------------------------------------------------------------------------------------------

def _frames(path: list, up: Vector, closed: bool) -> list:
	n = len(path)
	tangents = []
	for i in range(n):
		if closed:
			a, b = path[(i - 1) % n], path[(i + 1) % n]
		else:
			a, b = path[max(i - 1, 0)], path[min(i + 1, n - 1)]
		tangents.append((b - a).normalized())
	up = Vector(up)
	if abs(up.dot(tangents[0])) > 0.98:
		up = Vector((1, 0, 0)) if abs(tangents[0].x) < 0.9 else Vector((0, 0, 1))
	u0 = (up - tangents[0] * up.dot(tangents[0])).normalized()
	frames = []
	u = u0
	for i in range(n):
		if i > 0:
			rot = tangents[i - 1].rotation_difference(tangents[i])
			u = rot @ u
		u = (u - tangents[i] * u.dot(tangents[i])).normalized()
		r = u.cross(tangents[i])  # r x u = t: counter-clockwise sections look along +t
		frames.append((tangents[i], r, u))
	return frames


def _ring(mb: MB, pts3: list, corners: list, wear: float, dirt: float) -> tuple:
	"""Vertices of a ring; a corner gets two vertices (one for each side) so that the edge is hard."""
	vin, vout = [], []
	for p, c in zip(pts3, corners):
		a = mb.v(p, wear, dirt)
		vin.append(a)
		vout.append(mb.v(p, wear, dirt) if c else a)
	return vin, vout


def _cum(points: list, closed: bool) -> list:
	out = [0.0]
	for i in range(1, len(points)):
		out.append(out[-1] + (points[i] - points[i - 1]).length)
	if closed:
		out.append(out[-1] + (points[0] - points[-1]).length)
	return out


def sweep(mb: MB, path: list, section, mat: str, up: Vector = Vector((0, 1, 0)), caps=(True, True), smooth: bool = True,
		wear: float = 1.0, dirt: float = 1.0, closed_ring: bool = True, closed_path: bool = False, roll=None, tile: float | None = None,
		uv_flip: bool = False) -> None:
	"""Extrudes a section along a path. `section` is a list of 2D points, or a function (i, t) -> list of 2D points
	(same count each time). The section is placed in the frame (right, up) of the path; `roll(i, t)` turns it around the
	path (radians). Caps are flat copies. The V coordinate runs along the path (grain along a shaft), U around the ring."""
	tile = tile or TILE[mat]
	n = len(path)
	frames = _frames(path, up, closed_path)
	rings = []
	vlen = _cum(path, closed_path)
	for i in range(n):
		t = i / max(n - 1, 1)
		pts2 = section(i, t) if callable(section) else section
		angle = roll(i, t) if roll else 0.0
		ca, sa = math.cos(angle), math.sin(angle)
		_tan, r, u = frames[i]
		pts3, corners = [], []
		for p in pts2:
			x, y = p[0] * ca - p[1] * sa, p[0] * sa + p[1] * ca
			pts3.append(path[i] + r * x + u * y)
			corners.append(len(p) > 2)
		vin, vout = _ring(mb, pts3, corners, wear, dirt)
		rings.append((vin, vout, _cum(pts3, closed_ring), vlen[i], pts3))
	m = len(rings[0][0])
	faces_per_ring = m if closed_ring else m - 1
	last = n if closed_path else n - 1
	for i in range(last):
		A = rings[i]
		B = rings[(i + 1) % n]
		for j in range(faces_per_ring):
			j2 = (j + 1) % m
			ua0, ua1 = A[2][j], A[2][j + 1]
			ub0, ub1 = B[2][j], B[2][j + 1]
			va, vb = A[3] / tile, (B[3] if not (closed_path and i == n - 1) else vlen[-1]) / tile
			uvs = [(ua0 / tile, va), (ua1 / tile, va), (ub1 / tile, vb), (ub0 / tile, vb)]
			if uv_flip:
				uvs = [(v, u) for u, v in uvs]
			mb.face([A[1][j], A[0][j2], B[0][j2], B[1][j]], uvs, mat, smooth)
	if closed_path or not closed_ring:
		return
	for end in (0, 1):
		if not caps[end]:
			continue
		ring = rings[0] if end == 0 else rings[-1]
		pts3 = ring[4]
		ids = [mb.v(p, wear, dirt) for p in pts3]
		frame = frames[0] if end == 0 else frames[-1]
		uvs = [(((p - pts3[0]).dot(frame[1])) / tile, ((p - pts3[0]).dot(frame[2])) / tile) for p in pts3]
		if end == 0:
			ids.reverse()
			uvs.reverse()
		mb.face(ids, uvs, mat, False)


def lathe(mb: MB, profile: list, mat: str, origin: Vector, axis: Vector = Vector((0, 1, 0)), segments: int = 16, ref: Vector | None = None,
		smooth: bool = True, wear: float = 1.0, dirt: float = 1.0, scale: tuple = (1.0, 1.0), tile: float | None = None) -> None:
	"""Revolves a profile of (radius, height[, 'c']) points (heights increasing) around an axis. A radius of zero is
	a pole (no degenerate faces); a flat step (same height) is shaded flat with hard edges. `scale` squashes the ring
	along (ref, ref x axis...)."""
	tile = tile or TILE[mat]
	axis = Vector(axis).normalized()
	if ref is None:
		ref = Vector((0, 0, 1)) if abs(axis.z) < 0.9 else Vector((1, 0, 0))
	e1 = (ref - axis * ref.dot(axis)).normalized()
	e2 = axis.cross(e1)
	# Hard corners: explicit, and both ends of a flat step.
	prof = []
	for k, p in enumerate(profile):
		prof.append(p)
	rings = []
	vlen = 0.0
	prev_pt = None
	for k, p in enumerate(prof):
		r, h = p[0], p[1]
		pt = origin + axis * h
		if prev_pt is not None:
			vlen += math.hypot(r - prof[k - 1][0], h - prof[k - 1][1])
		prev_pt = pt
		flat_before = k > 0 and abs(h - prof[k - 1][1]) < 1e-9
		flat_after = k < len(prof) - 1 and abs(h - prof[k + 1][1]) < 1e-9
		corner = (len(p) > 2) or flat_before or flat_after
		pole = r < 1e-9
		if pole:
			vid = mb.v(pt, wear, dirt)
			rings.append(dict(vin=[vid] * segments, vout=[vid] * segments, u=[0.0] * (segments + 1), v=vlen, r=0.0, pole=True, corner=False))
			continue
		pts3 = [pt + (e1 * (math.cos(2 * math.pi * j / segments) * scale[0]) + e2 * (math.sin(2 * math.pi * j / segments) * scale[1])) * r for j in range(segments)]
		vin = [mb.v(q, wear, dirt) for q in pts3]
		vout = [mb.v(q, wear, dirt) for q in pts3] if corner else vin
		circ = 2 * math.pi * r
		rings.append(dict(vin=vin, vout=vout, u=[circ * j / segments for j in range(segments + 1)], v=vlen, r=r, pole=False, corner=corner))
	for k in range(len(rings) - 1):
		A, B = rings[k], rings[k + 1]
		flat = abs(prof[k][1] - prof[k + 1][1]) < 1e-9
		for j in range(segments):
			j2 = (j + 1) % segments
			# Rings shared by two segments carry two vertex sets when they are corners: `vout` is for the segment after.
			ua0, ua1 = A["u"][j], A["u"][j + 1]
			ub0, ub1 = B["u"][j], B["u"][j + 1]
			if A["pole"]:
				ua0, ua1 = ub0, ub1
			if B["pole"]:
				ub0, ub1 = ua0, ua1
			uvs = [(ua0 / tile, A["v"] / tile), (ua1 / tile, A["v"] / tile), (ub1 / tile, B["v"] / tile), (ub0 / tile, B["v"] / tile)]
			# The corner copies are along the profile: the segment A -> B uses A's "after" copy and B's "before" copy.
			mb.face([A["vout"][j], A["vout"][j2], B["vin"][j2], B["vin"][j]], uvs, mat, smooth and not flat)


def plate(mb: MB, outline: list, origin: Vector, ex: Vector, ey: Vector, ez: Vector, mat_front: str, mat_back: str, mat_rim: str,
		thickness, dish=None, steps: list | None = None, center: tuple = (0.0, 0.0), wear: float = 1.0, dirt: float = 1.0,
		uv2: bool = False, tile_front: float | None = None, rim_thickness: float | None = None) -> dict:
	"""A plate with a silhouette `outline` (2D, counter-clockwise seen from +ez, star-shaped around `center`), with a
	front surface z = dish(x, y) and a back surface `thickness(x, y)` behind it (a number or a function). `steps` are
	the ring scales from 1 (rim) to 0 (centre). Front, back and the edge wall have their own materials and hard edges.
	Returns the rings' vertex ids {front: [[...]...], back: ...} for what must be glued on (rivets, straps)."""
	steps = steps or [1.0, 0.8, 0.6, 0.4, 0.2, 0.0]
	cx, cy = center
	xs = [p[0] for p in outline]
	ys = [p[1] for p in outline]
	w, h = max(xs) - min(xs), max(ys) - min(ys)
	x0, y0 = min(xs), min(ys)
	tile_f = tile_front or TILE[mat_front]
	thick = thickness if callable(thickness) else (lambda x, y, th=thickness: th)
	surface = dish or (lambda x, y: 0.0)
	n = len(outline)

	def place(x: float, y: float, z: float) -> Vector:
		return origin + ex * x + ey * y + ez * z

	front, back = [], []
	for s in steps:
		fr, bk = [], []
		for (px, py) in outline:
			x, y = cx + (px - cx) * s, cy + (py - cy) * s
			z = surface(x, y)
			t = thick(x, y) if s < 1.0 else (rim_thickness if rim_thickness is not None else thick(x, y))
			fr.append((mb.v(place(x, y, z), wear, dirt) if s > 0.0 else None, (x, y)))
			bk.append((mb.v(place(x, y, z - t), wear, dirt) if s > 0.0 else None, (x, y)))
		if s == 0.0:
			zf = surface(cx, cy)
			zb = zf - thick(cx, cy)
			vf, vb = mb.v(place(cx, cy, zf), wear, dirt), mb.v(place(cx, cy, zb), wear, dirt)
			fr = [(vf, (cx, cy))] * n
			bk = [(vb, (cx, cy))] * n
		front.append(fr)
		back.append(bk)

	def uv(x: float, y: float) -> tuple:
		return (x / tile_f, y / tile_f)

	def uv_b(x: float, y: float) -> tuple:
		return (x / TILE[mat_back], y / TILE[mat_back])

	def uv_2(x: float, y: float) -> tuple:
		return ((x - x0) / w, (y - y0) / h)

	for k in range(len(steps) - 1):
		for j in range(n):
			j2 = (j + 1) % n
			quad = [front[k][j], front[k][j2], front[k + 1][j2], front[k + 1][j]]
			mb.face([q[0] for q in quad], [uv(*q[1]) for q in quad], mat_front, True, [uv_2(*q[1]) for q in quad] if uv2 else None)
			quad = [back[k][j], back[k + 1][j], back[k + 1][j2], back[k][j2]]
			mb.face([q[0] for q in quad], [uv_b(*q[1]) for q in quad], mat_back, True)
	# Edge wall: its own vertices, so that the rim of the plate is a hard edge.
	perimeter = 0.0
	for j in range(n):
		j2 = (j + 1) % n
		p0, p1 = outline[j], outline[j2]
		seg = math.hypot(p1[0] - p0[0], p1[1] - p0[1])
		f0, f1 = front[0][j][0], front[0][j2][0]
		b0, b1 = back[0][j][0], back[0][j2][0]
		ids = [mb.v(mb.P[f0], wear, dirt), mb.v(mb.P[b0], wear, dirt), mb.v(mb.P[b1], wear, dirt), mb.v(mb.P[f1], wear, dirt)]
		depth = (mb.P[f0] - mb.P[b0]).length
		tl = TILE[mat_rim]
		mb.face(ids, [(perimeter / tl, 0.0), (perimeter / tl, depth / tl), ((perimeter + seg) / tl, depth / tl), ((perimeter + seg) / tl, 0.0)], mat_rim, False)
		perimeter += seg
	return {"front": [[q[0] for q in ring] for ring in front], "back": [[q[0] for q in ring] for ring in back]}


# --- Small shapes built from the primitives ----------------------------------------------------------------------------

def box(mb: MB, a: Vector, b: Vector, w: float, d: float, mat: str, up: Vector = Vector((0, 1, 0)), chamfer: float = 0.0, wear: float = 1.0, dirt: float = 1.0) -> None:
	"""A bar from point a to point b, w wide (along `up` x axis) and d deep (along `up`)."""
	sweep(mb, [a, b], rect(w, d, chamfer), mat, up, smooth=False, wear=wear, dirt=dirt)


def cyl(mb: MB, a: Vector, b: Vector, r0: float, r1: float, segments: int, mat: str, caps=(True, True), up: Vector = Vector((0, 1, 0)),
		wear: float = 1.0, dirt: float = 1.0, smooth: bool = True) -> None:
	sweep(mb, [a, b], lambda i, t: circle(r0 + (r1 - r0) * t, segments), mat, up, caps=caps, wear=wear, dirt=dirt, smooth=smooth)


def sphere(mb: MB, c: Vector, r: float, segments: int, rings: int, mat: str, axis: Vector = Vector((0, 1, 0)), scale: tuple = (1.0, 1.0), stretch: float = 1.0,
		wear: float = 1.0, dirt: float = 1.0) -> None:
	prof = [(r * math.sin(math.pi * i / rings), -r * stretch * math.cos(math.pi * i / rings)) for i in range(rings + 1)]
	lathe(mb, prof, mat, c, axis, segments, scale=scale, wear=wear, dirt=dirt)


def polyline_rounded(points: list, radius: float, steps: int = 4) -> list:
	"""Path through `points` with the corners rounded (radius), for stirrups, hooks and handles."""
	out = [points[0]]
	for i in range(1, len(points) - 1):
		p0, p1, p2 = points[i - 1], points[i], points[i + 1]
		d0, d1 = (p0 - p1).normalized(), (p2 - p1).normalized()
		r = min(radius, (p0 - p1).length * 0.45, (p2 - p1).length * 0.45)
		a, b = p1 + d0 * r, p1 + d1 * r
		for s in range(steps + 1):
			t = s / steps
			out.append((1 - t) ** 2 * a + 2 * (1 - t) * t * p1 + t ** 2 * b)
	out.append(points[-1])
	return out


def bezier(points: list, count: int) -> list:
	"""Points of a Bezier curve (any degree) through its control points."""
	out = []
	for k in range(count):
		t = k / (count - 1)
		pts = [Vector(p) for p in points]
		while len(pts) > 1:
			pts = [pts[i] * (1 - t) + pts[i + 1] * t for i in range(len(pts) - 1)]
		out.append(pts[0])
	return out


# --- A finished model --------------------------------------------------------------------------------------------------

class Model:
	"""What a weapon script returns for one level of detail and one state."""
	def __init__(self):
		self.mb = MB()
		self.markers: dict = {}
		self.hulls: dict = {}

	def marker(self, name: str, pos: Vector, up: Vector = Vector((0, 1, 0)), forward: Vector = Vector((0, 0, 1))) -> None:
		"""A named point with an orientation: its +Y is `up` and its +Z is `forward` (made orthogonal)."""
		y = Vector(up).normalized()
		z = (Vector(forward) - y * Vector(forward).dot(y)).normalized()
		self.markers[name] = (Vector(pos), y, z)

	def hull(self, name: str, points: list) -> None:
		"""A collision shape: the convex hull of `points`."""
		self.hulls[name] = [Vector(p) for p in points]


def box_points(centre: Vector, half: Vector, basis: Matrix | None = None) -> list:
	"""The 8 corners of a box (for hulls)."""
	basis = basis or Matrix.Identity(3)
	return [centre + basis @ Vector((sx * half.x, sy * half.y, sz * half.z)) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]


def capsule_points(a: Vector, b: Vector, r: float, segments: int = 8) -> list:
	"""Points of a capsule from a to b (for hulls)."""
	axis = (b - a).normalized()
	ref = Vector((0, 0, 1)) if abs(axis.z) < 0.9 else Vector((1, 0, 0))
	e1 = (ref - axis * ref.dot(axis)).normalized()
	e2 = axis.cross(e1)
	pts = []
	for end, sign in ((a, -1), (b, 1)):
		for ring in (0.0, 0.7):
			radius = r * math.sqrt(1 - ring * ring)
			for j in range(segments):
				ang = 2 * math.pi * j / segments
				pts.append(end + axis * (sign * ring * r) + (e1 * math.cos(ang) + e2 * math.sin(ang)) * radius)
		pts.append(end + axis * sign * r)
	return pts


# --- Baking: ambient occlusion, edge wear and dirt per vertex ------------------------------------------------------------

def _fibonacci_directions(count: int) -> list:
	golden = math.pi * (3.0 - math.sqrt(5.0))
	out = []
	for i in range(count):
		y = 1.0 - (i + 0.5) / count * 2.0  # on the whole sphere; flipped below when they point into the surface
		radius = math.sqrt(max(0.0, 1.0 - y * y))
		out.append(Vector((math.cos(golden * i) * radius, y, math.sin(golden * i) * radius)))
	return out


_DIRECTIONS = _fibonacci_directions(AO_DIRECTIONS * 2)


def bake_vertex_colors(mb: MB) -> list:
	"""Returns [(ao, wear, dirt)] per vertex."""
	n = len(mb.P)
	tri_polys, tri_verts = [], [tuple(p) for p in mb.P]
	normals = [Vector((0, 0, 0)) for _ in range(n)]
	face_normals: dict = {}
	for fi, (vids, _u, _u2, _m, _s) in enumerate(mb.F):
		a = mb.P[vids[0]]
		fn = Vector((0, 0, 0))
		for k in range(1, len(vids) - 1):
			tri_polys.append((vids[0], vids[k], vids[k + 1]))
			c = (mb.P[vids[k]] - a).cross(mb.P[vids[k + 1]] - a)
			fn += c
		face_normals[fi] = fn
		for vid in vids:
			normals[vid] += fn
	tree = BVHTree.FromPolygons(tri_verts, tri_polys, all_triangles=True, epsilon=0.0)
	# Edge wear: group the vertices by position; a hard convex edge (large angle between the normals of the faces meeting
	# there) is worn, a concave one collects dirt.
	groups: dict = {}
	for vid, p in enumerate(mb.P):
		groups.setdefault((round(p.x, 5), round(p.y, 5), round(p.z, 5)), []).append(vid)
	vert_faces: dict = {}
	for fi, (vids, _u, _u2, _m, _s) in enumerate(mb.F):
		for vid in vids:
			vert_faces.setdefault(vid, []).append(fi)
	centroids = {fi: sum((mb.P[v] for v in f[0]), Vector((0, 0, 0))) / len(f[0]) for fi, f in enumerate(mb.F)}
	group_wear: dict = {}
	for key, vids in groups.items():
		fis = sorted({fi for vid in vids for fi in vert_faces.get(vid, [])})
		if len(fis) < 2:
			group_wear[key] = (0.0, 0.0)
			continue
		ns = [face_normals[fi].normalized() for fi in fis if face_normals[fi].length > 1e-12]
		widest, convex_sum, pairs = 0.0, 0.0, 0
		for i in range(len(ns)):
			for j in range(i + 1, len(ns)):
				ang = math.degrees(math.acos(max(-1.0, min(1.0, ns[i].dot(ns[j])))))
				if ang < 8.0:
					continue
				fa, fb = fis[i], fis[j]
				# Two smooth faces of a low-poly curve are not an edge: only creases above 40 degrees count.
				if mb.F[fa][4] and mb.F[fb][4] and ang < 40.0:
					continue
				p = Vector(key)
				convex = ((centroids[fb] - p).dot(ns[i]) + (centroids[fa] - p).dot(ns[j])) < 0.0
				widest = max(widest, ang)
				convex_sum += 1.0 if convex else -1.0
				pairs += 1
		if pairs == 0:
			group_wear[key] = (0.0, 0.0)
		elif convex_sum > 0:
			group_wear[key] = (min(1.0, max(0.0, (widest - 12.0) / 55.0)), 0.0)
		else:
			group_wear[key] = (0.0, min(1.0, max(0.0, (widest - 12.0) / 70.0)))
	out = []
	for vid, p in enumerate(mb.P):
		nrm = normals[vid]
		nrm = nrm.normalized() if nrm.length > 1e-12 else Vector((0, 1, 0))
		origin = p + nrm * 0.0006
		occ = 0.0
		used = 0
		for d in _DIRECTIONS:
			if d.dot(nrm) <= 0.05:
				continue
			used += 1
			hit = tree.ray_cast(origin, d, AO_DISTANCE)
			if hit[0] is not None:
				occ += 1.0 - hit[3] / AO_DISTANCE
		ao = 1.0 - (occ / used if used else 0.0)
		ew, crev = group_wear[(round(p.x, 5), round(p.y, 5), round(p.z, 5))]
		nz = 0.5 + 0.5 * noise.fractal(p * 9.0, 0.5, 2.0, 3)
		dirt = min(1.0, max(0.0, (1.0 - ao) * 1.4 + crev * 0.6 + 0.35 * max(0.0, nz - 0.35)))
		out.append((ao, min(1.0, ew * mb.WEAR[vid]), min(1.0, dirt * mb.DIRT[vid])))
	return out


# --- Blender objects and export ----------------------------------------------------------------------------------------

def _material(mat_id: str):
	name = "wl_" + mat_id
	mat = bpy.data.materials.get(name)
	if mat is None:
		mat = bpy.data.materials.new(name)
	return mat


def make_object(name: str, mb: MB, colors: list, shapes: dict | None = None, uv2: bool = False, order: list | None = None):
	"""Builds the Blender mesh object of a model. `shapes` maps a shape key name to a MB with the same topology."""
	mesh = bpy.data.meshes.new(name)
	mesh.from_pydata([to_blender(p) for p in mb.P], [], [f[0] for f in mb.F])
	mats = order or mb.materials()
	for mid in mats:
		mesh.materials.append(_material(mid))
	uv1 = mesh.uv_layers.new(name="UVMap")
	uv_b = mesh.uv_layers.new(name="Blazon") if uv2 else None
	for poly, f in zip(mesh.polygons, mb.F):
		poly.material_index = mats.index(f[3])
		poly.use_smooth = f[4]
		for loop_index, uv in zip(poly.loop_indices, f[1]):
			uv1.data[loop_index].uv = uv
		if uv_b is not None and f[2] is not None:
			for loop_index, uv in zip(poly.loop_indices, f[2]):
				uv_b.data[loop_index].uv = uv
	attr = mesh.color_attributes.new("Col", 'FLOAT_COLOR', 'POINT')
	for i, c in enumerate(colors):
		attr.data[i].color = (c[0], c[1], c[2], 1.0)
	mesh.update()
	ob = bpy.data.objects.new(name, mesh)
	bpy.context.scene.collection.objects.link(ob)
	if shapes:
		ob.shape_key_add(name="Basis")
		for key, other in shapes.items():
			assert len(other.P) == len(mb.P), f"shape key {key}: topology differs ({len(other.P)} vs {len(mb.P)} vertices)"
			sk = ob.shape_key_add(name=key)
			for i, p in enumerate(other.P):
				sk.data[i].co = to_blender(p)
	return ob


def make_hull(name: str, points: list):
	bm = bmesh.new()
	for p in points:
		bm.verts.new(to_blender(p))
	bmesh.ops.convex_hull(bm, input=bm.verts)
	mesh = bpy.data.meshes.new(name)
	bm.to_mesh(mesh)
	bm.free()
	ob = bpy.data.objects.new(name, mesh)
	bpy.context.scene.collection.objects.link(ob)
	return ob


def make_marker(name: str, pos: Vector, up: Vector, forward: Vector):
	ob = bpy.data.objects.new(name, None)
	ob.empty_display_type = 'ARROWS'
	ob.empty_display_size = 0.03
	bpy.context.scene.collection.objects.link(ob)
	# Godot basis: columns x, y, z with y = up, z = forward, x = y cross z.
	x = up.cross(forward)
	basis_godot = Matrix((x, up, forward)).transposed()
	conv = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))
	# The basis is a rotation in Godot space: in Blender it is C B C^-1 (C = Godot -> Blender), and the glTF exporter applies
	# C^-1 ... C on the way back, so what Godot reads is exactly `basis_godot`.
	ob.matrix_world = Matrix.Translation(to_blender(pos)) @ (conv @ basis_godot @ conv.inverted()).to_4x4()
	return ob


def reset_scene() -> None:
	bpy.ops.wm.read_factory_settings(use_empty=True)


def export_glb(path: str) -> None:
	os.makedirs(os.path.dirname(path), exist_ok=True)
	bpy.ops.export_scene.gltf(
		filepath=path, export_format='GLB', use_selection=False, export_apply=False, export_yup=True,
		export_morph=True, export_morph_normal=True, export_morph_tangent=False, export_vertex_color='ACTIVE',
		export_texcoords=True, export_normals=True, export_tangents=False, export_extras=False, export_cameras=False,
		export_lights=False, export_animations=False, export_image_format='NONE', export_materials='EXPORT',
		export_all_vertex_colors=False)
	# Godot import options, written before the first import: the levels of detail are modelled, so the engine must not
	# generate its own, and the shadow meshes are not needed for objects this small.
	import_file = path + ".import"
	if not os.path.exists(import_file):
		with open(import_file, "w", encoding="utf-8") as f:
			f.write(GLB_IMPORT)


GLB_IMPORT = """[remap]

importer="scene"
importer_version=1
type="PackedScene"

[params]

nodes/root_type=""
nodes/root_name=""
nodes/apply_root_scale=true
nodes/root_scale=1.0
nodes/import_as_skeleton_bones=false
nodes/use_name_suffixes=true
nodes/use_node_type_suffixes=true
meshes/ensure_tangents=true
meshes/generate_lods=false
meshes/create_shadow_meshes=false
meshes/light_baking=1
meshes/lightmap_texel_size=0.2
meshes/force_disable_compression=false
skins/use_named_skins=true
animation/import=false
gltf/naming_version=2
gltf/embedded_image_handling=1
"""


def build_weapon(name: str, build, out_dir: str, states: dict | None = None, uv2: bool = False, budget: tuple | None = None, lod_ratio: tuple = (0.62, 0.34)) -> dict:
	"""Builds the 3 levels of detail of a weapon and writes <out_dir>/<name>/<name>.glb.
	`build(detail, state)` returns a Model. `states` = {shape key name: state passed to `build`}; the state used for the
	Basis is None. Returns a report (triangles, bounds) that the caller prints and checks."""
	reset_scene()
	report = {"name": name, "tris": [], "bounds": None, "vertices": []}
	order = None
	for level in range(3):
		detail = Detail(level)
		base = build(detail, None)
		mats = base.mb.materials()
		if order is None:
			order = mats
		else:
			order += [m for m in mats if m not in order]
		colors = bake_vertex_colors(base.mb)
		shapes = {}
		for key, state in (states or {}).items():
			other = build(detail, state)
			shapes[key] = other.mb
		assert base.mb.tris() > 0
		make_object(f"{name}_LOD{level}", base.mb, colors, shapes, uv2, order)
		report["tris"].append(base.mb.tris())
		report["vertices"].append(len(base.mb.P))
		if level == 0:
			report["bounds"] = base.mb.bounds()
			for hull_name, pts in base.hulls.items():
				make_hull(f"{hull_name}-convcolonly", pts)
			for marker_name, (pos, up, forward) in base.markers.items():
				make_marker(marker_name, pos, up, forward)
			report["markers"] = {k: [round(c, 4) for c in v[0]] for k, v in base.markers.items()}
			report["volume"] = base.mb.signed_volume()
	if budget is not None and not (budget[0] <= report["tris"][0] <= budget[1]):
		raise RuntimeError(f"{name}: LOD0 has {report['tris'][0]} triangles, budget {budget}")
	export_glb(os.path.join(out_dir, name, f"{name}.glb"))
	return report
