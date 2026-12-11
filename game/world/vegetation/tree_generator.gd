class_name TreeGenerator
extends RefCounted
## Procedural tree: a skeleton of tapered limbs (trunk, branches, twigs) and leaf
## cards, meshed at three levels of detail. Surface 0 is the bark, surface 1 the
## foliage. The same seed always gives the same tree.

## Per LOD: tube sides for trunk / branches / twigs (0 = skipped). The share of
## leaf cards kept per LOD comes from the species.
const LODS: Array[Dictionary] = [
	{"sides": [10, 6, 4]},
	{"sides": [6, 4, 3]},
	{"sides": [5, 3, 0]},
]
const BARK_TILE_V := 1.6
const SPHERICAL_NORMALS := 0.75


class Limb:
	var points := PackedVector3Array()
	var radii := PackedFloat32Array()
	## 0 trunk, 1 branch, 2 twig.
	var level := 0
	var length := 0.0


class Card:
	var center := Vector3.ZERO
	## Half extents of the card along its texture U and V directions.
	var half_u := Vector3.ZERO
	var half_v := Vector3.ZERO
	var region := Rect2()
	## Random rank in 0..1: lower LODs keep the cards with the lowest ranks.
	var rank := 0.0
	var tint := 1.0


var species: TreeSpecies
var height := 0.0
var limbs: Array[Limb] = []
var cards: Array[Card] = []
var crown_center := Vector3.ZERO
var _crown_center := Vector3.ZERO
var _crown_radii := Vector3.ONE
var rng := RandomNumberGenerator.new()
var _noise := FastNoiseLite.new()
## SurfaceTool does not expose its vertex count: tracked per tool.
var _counts: Dictionary[SurfaceTool, int] = {}


func _init(tree_species: TreeSpecies, seed: int) -> void:
	species = tree_species
	rng.seed = seed
	_noise.seed = seed
	_noise.frequency = 0.8


func generate() -> void:
	height = rng.randf_range(species.height_min, species.height_max)
	var trunk := _make_trunk()
	limbs.append(trunk)
	if species.kind == TreeSpecies.Kind.CONIFER:
		_make_conifer_crown(trunk)
	else:
		_make_broadleaf_crown(trunk)
	crown_center = Vector3.ZERO
	for card in cards:
		crown_center += card.center
	if not cards.is_empty():
		crown_center /= cards.size()


## Trunk radius at 1.3 m (breast height), for collision shapes.
func trunk_radius_at_base() -> float:
	return _sample(limbs[0], 1.3 / height).w


## Height of the bare trunk below the lowest branches (collision height).
func bole_height() -> float:
	return height * species.crown_start


func build_mesh(lod: int) -> ArrayMesh:
	var settings := LODS[lod]
	var mesh := ArrayMesh.new()
	var bark := SurfaceTool.new()
	bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	for limb in limbs:
		var sides: int = settings.sides[limb.level]
		if sides < 3:
			continue
		# Lower LODs drop the short branches.
		if lod == 2 and limb.level == 1 and limb.length < height * 0.18:
			continue
		_add_tube(bark, limb, sides)
	bark.generate_tangents()
	bark.commit(mesh)
	mesh.surface_set_material(0, species.bark_material)

	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	var keep := species.lod_leaf_share[lod]
	# Fewer cards, larger, so the crown keeps its volume.
	var scale := 1.0 / sqrt(keep)
	for card in cards:
		if card.rank <= keep:
			_add_card(leaves, card, scale)
	leaves.generate_tangents()
	leaves.commit(mesh)
	mesh.surface_set_material(1, species.leaf_material)
	return mesh


#region Skeleton

func _make_trunk() -> Limb:
	var limb := Limb.new()
	limb.level = 0
	var lean_angle := rng.randf_range(0.0, TAU)
	var lean := deg_to_rad(species.trunk_lean) * rng.randf()
	var lean_dir := Vector3(cos(lean_angle), 0.0, sin(lean_angle))
	var top := 1.0 if species.kind == TreeSpecies.Kind.CONIFER else 0.82
	const SEGMENTS := 12
	for s in SEGMENTS + 1:
		var t := float(s) / SEGMENTS * top
		var p := Vector3.UP * height * t + lean_dir * sin(lean) * height * t * t
		p += Vector3(_noise.get_noise_1d(t * 3.0), 0.0, _noise.get_noise_1d(t * 3.0 + 50.0)) * species.trunk_wiggle * t
		if s == 0:
			p.y = -0.6
		limb.points.append(p)
		var flare := 1.0 + 0.6 * (1.0 - smoothstep(0.0, 0.07, t))
		limb.radii.append(maxf(species.trunk_radius * pow(1.0 - t, 0.8) * flare, 0.03))
	limb.length = height * top
	return limb


func _make_broadleaf_crown(trunk: Limb) -> void:
	_setup_envelope(trunk)
	for i in species.branch_count:
		var t := lerpf(species.crown_start, 0.8, (i + rng.randf_range(0.15, 0.85)) / species.branch_count)
		var rel := inverse_lerp(species.crown_start, 0.8, t)
		var azimuth := i * 2.39996 + rng.randf_range(-0.35, 0.35)
		# Angle from the trunk axis: wide at the bottom of the crown, steeper on top.
		var angle := deg_to_rad(species.branch_angle * lerpf(1.25, 0.55, rel) + rng.randf_range(-8.0, 8.0))
		var base := _sample(trunk, t)
		var origin := Vector3(base.x, base.y, base.z)
		var dir := Vector3(cos(azimuth) * sin(angle), cos(angle), sin(azimuth) * sin(angle))
		var length := _distance_to_envelope(origin, dir) * species.branch_length * rng.randf_range(0.85, 1.05)
		if length < 0.5:
			continue
		var branch := _make_limb(origin, dir, length, base.w * 0.6, 1, 6, species.branch_curve)
		limbs.append(branch)
		_add_twigs(branch, species.twigs_per_branch)
		_add_broadleaf_cards(branch, 0.55, 0.5)
	# The leader ends inside the crown: a fan of twigs closes the top.
	var top := trunk.points[trunk.points.size() - 1]
	for k in 7:
		var dir := _deviate(Vector3.UP, rng.randf_range(0.2, 1.1))
		var length := _distance_to_envelope(top, dir) * rng.randf_range(0.6, 0.9)
		var twig := _make_limb(top, dir, maxf(length, 0.8), 0.06, 2, 3, 0.15)
		limbs.append(twig)
		_add_broadleaf_cards(twig)


## Twigs spread from `branch` toward the crown envelope, so that their leaves
## fill the crown as a shell rather than following the branches.
func _add_twigs(branch: Limb, count: int) -> void:
	var max_length := species.twig_length * height
	for k in count:
		var u := lerpf(0.2, 1.0, (k + rng.randf_range(0.1, 0.9)) / count)
		var at := _sample(branch, u)
		var origin := Vector3(at.x, at.y, at.z)
		var outward := (origin - _crown_center).normalized()
		var twig_dir := (_deviate(_direction(branch, u), deg_to_rad(rng.randf_range(30.0, 70.0))) + outward * 0.6).normalized()
		var length := minf(_distance_to_envelope(origin, twig_dir) * rng.randf_range(0.6, 1.0), max_length)
		if length < 0.4:
			length = rng.randf_range(0.4, 0.8)
		var twig := _make_limb(origin, twig_dir, length, maxf(at.w * 0.55, 0.015), 2, 3, 0.25)
		limbs.append(twig)
		_add_broadleaf_cards(twig)


## Ellipsoid around the upper trunk that the broadleaf branches grow toward.
func _setup_envelope(trunk: Limb) -> void:
	var bottom := species.crown_start * height
	var axis := _sample(trunk, lerpf(species.crown_start, 0.82, 0.5))
	_crown_center = Vector3(axis.x, (bottom + height) * 0.5, axis.z)
	_crown_radii = Vector3(species.crown_width * height, (height - bottom) * 0.5, species.crown_width * height)


## Distance from `origin` (inside the envelope) along `dir` to the envelope.
func _distance_to_envelope(origin: Vector3, dir: Vector3) -> float:
	var o := (origin - _crown_center) / _crown_radii
	var d := dir / _crown_radii
	var a := d.dot(d)
	var b := 2.0 * o.dot(d)
	var c := o.dot(o) - 1.0
	var disc := b * b - 4.0 * a * c
	if disc < 0.0:
		return 0.0
	return maxf((-b + sqrt(disc)) / (2.0 * a), 0.0)


## 0 at the crown center, 1 on the envelope.
func _envelope_depth(p: Vector3) -> float:
	return ((p - _crown_center) / _crown_radii).length()


func _make_conifer_crown(trunk: Limb) -> void:
	var whorls := maxi(species.branch_count / 4, 1)
	for w in whorls:
		var t := lerpf(species.crown_start, 0.97, (w + rng.randf_range(0.2, 0.8)) / whorls)
		var rel := inverse_lerp(species.crown_start, 0.97, t)
		var per_whorl := rng.randi_range(3, 5)
		var offset := rng.randf_range(0.0, TAU)
		for k in per_whorl:
			var azimuth := offset + TAU * k / per_whorl + rng.randf_range(-0.3, 0.3)
			var angle := deg_to_rad(species.branch_angle + rng.randf_range(-6.0, 6.0))
			var length := species.branch_length * height * lerpf(1.0, 0.12, pow(rel, 0.9)) * rng.randf_range(0.85, 1.1)
			var base := _sample(trunk, t)
			var dir := Vector3(cos(azimuth) * sin(angle), cos(angle), sin(azimuth) * sin(angle))
			var branch := _make_limb(Vector3(base.x, base.y, base.z), dir, length, maxf(base.w * 0.35, 0.02), 1, 4, species.branch_curve)
			limbs.append(branch)
			_add_conifer_cards(branch)
	# Leader at the top.
	var tip := trunk.points[trunk.points.size() - 1]
	for k in 3:
		var card := Card.new()
		var a := TAU * k / 3.0
		card.center = tip + Vector3.DOWN * 0.6
		card.half_u = Vector3(cos(a), 0.0, sin(a)) * 0.35
		card.half_v = Vector3.UP * 0.9
		card.region = _pick_region()
		card.rank = rng.randf() * 0.1
		card.tint = rng.randf_range(0.9, 1.05)
		cards.append(card)


func _make_limb(origin: Vector3, dir: Vector3, length: float, radius: float, level: int, segments: int, curve: float) -> Limb:
	var limb := Limb.new()
	limb.level = level
	limb.length = length
	var side := dir.cross(Vector3.UP).normalized() if absf(dir.y) < 0.99 else Vector3.RIGHT
	for s in segments + 1:
		var u := float(s) / segments
		var p := origin + dir * length * u + Vector3.UP * curve * length * u * u
		p += side * _noise.get_noise_2d(u * 2.0, origin.x + origin.z) * length * 0.06 * u
		limb.points.append(p)
		limb.radii.append(maxf(lerpf(radius, radius * 0.12, pow(u, 0.9)), 0.008))
	return limb


func _add_broadleaf_cards(limb: Limb, start: float = 0.25, density_scale: float = 1.0) -> void:
	var count := maxi(int(ceilf(limb.length * species.leaf_density * density_scale)), 1)
	for k in count:
		var u := lerpf(start, 1.0, (k + rng.randf()) / count)
		var at := _sample(limb, u)
		var dir := _direction(limb, u)
		var size := species.leaf_card_size * rng.randf_range(0.8, 1.2)
		var card := Card.new()
		# The cluster texture grows from its bottom edge: point it away from the
		# limb and out of the crown.
		var position := Vector3(at.x, at.y, at.z)
		var outward := (position - _crown_center).normalized()
		var up_dir := (dir * 0.6 + outward * 0.8 + _random_unit() * 0.5).normalized()
		var across := up_dir.cross(_random_unit()).normalized()
		card.half_u = across * size * 0.5
		card.half_v = up_dir * size * 0.5
		card.center = position + card.half_v * 0.8
		card.region = _pick_region()
		card.rank = rng.randf()
		# Leaves deep in the crown and on its underside get less light.
		var depth := _envelope_depth(card.center)
		var below := clampf((_crown_center.y - card.center.y) / _crown_radii.y, 0.0, 1.0)
		card.tint = rng.randf_range(0.85, 1.08) * lerpf(0.55, 1.0, smoothstep(0.3, 0.95, depth)) * lerpf(1.0, 0.8, below)
		cards.append(card)


func _add_conifer_cards(limb: Limb) -> void:
	var count := maxi(int(ceilf(limb.length * species.leaf_density)), 1)
	for k in count:
		var u := lerpf(0.1, 1.0, (k + rng.randf()) / count)
		var at := _sample(limb, u)
		var dir := _direction(limb, u)
		var side := dir.cross(Vector3.UP).normalized()
		var length := species.leaf_card_size * rng.randf_range(0.7, 1.1) * lerpf(1.0, 0.6, u)
		# Two crossed sprays per spot: a flat one and a tilted one.
		for tilt: float in [rng.randf_range(-0.25, 0.25), rng.randf_range(0.8, 1.2)]:
			var card := Card.new()
			card.half_u = dir * length * 0.5
			card.half_v = (side * cos(tilt) + Vector3.UP * sin(tilt)).normalized() * length * 0.28
			card.center = Vector3(at.x, at.y, at.z) + dir * length * 0.3
			card.region = _pick_region()
			card.rank = rng.randf()
			card.tint = rng.randf_range(0.85, 1.08)
			cards.append(card)


## Position (xyz) and radius (w) along a limb, u in 0..1.
func _sample(limb: Limb, u: float) -> Vector4:
	var f := clampf(u, 0.0, 1.0) * (limb.points.size() - 1)
	var i := mini(int(f), limb.points.size() - 2)
	var t := f - i
	var p := limb.points[i].lerp(limb.points[i + 1], t)
	return Vector4(p.x, p.y, p.z, lerpf(limb.radii[i], limb.radii[i + 1], t))


func _direction(limb: Limb, u: float) -> Vector3:
	var f := clampf(u, 0.0, 1.0) * (limb.points.size() - 1)
	var i := mini(int(f), limb.points.size() - 2)
	return (limb.points[i + 1] - limb.points[i]).normalized()


## Rotates `dir` by `angle` around a random axis perpendicular to it.
func _deviate(dir: Vector3, angle: float) -> Vector3:
	var axis := dir.cross(_random_unit()).normalized()
	if axis.is_zero_approx():
		axis = dir.cross(Vector3.RIGHT).normalized()
	return dir.rotated(axis, angle).normalized()


func _random_unit() -> Vector3:
	return Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized()


func _pick_region() -> Rect2:
	return species.leaf_regions[rng.randi_range(0, species.leaf_regions.size() - 1)]

#endregion


#region Meshing

func _add_tube(st: SurfaceTool, limb: Limb, sides: int) -> void:
	var count := limb.points.size()
	var base := _vertex_count(st)
	var along := 0.0
	var normal_ref := Vector3.ZERO
	var around := maxf(roundf(TAU * limb.radii[0] / 0.9), 1.0)
	for j in count:
		var tangent := (limb.points[mini(j + 1, count - 1)] - limb.points[maxi(j - 1, 0)]).normalized()
		if j == 0:
			normal_ref = tangent.cross(Vector3.RIGHT if absf(tangent.x) < 0.9 else Vector3.FORWARD).normalized()
		else:
			along += limb.points[j].distance_to(limb.points[j - 1])
			# Parallel transport keeps the rings from twisting.
			normal_ref = (normal_ref - tangent * normal_ref.dot(tangent)).normalized()
		var binormal := tangent.cross(normal_ref)
		for s in sides + 1:
			var phi := TAU * s / sides
			var radial := normal_ref * cos(phi) + binormal * sin(phi)
			st.set_normal(radial)
			st.set_uv(Vector2(around * s / sides, along / BARK_TILE_V))
			st.add_vertex(limb.points[j] + radial * limb.radii[j])
	for j in count - 1:
		for s in sides:
			var a := base + j * (sides + 1) + s
			var b := a + 1
			var c := a + sides + 1
			var d := c + 1
			st.add_index(a); st.add_index(c); st.add_index(b)
			st.add_index(b); st.add_index(c); st.add_index(d)
	_counts[st] = base + count * (sides + 1)


func _add_card(st: SurfaceTool, card: Card, scale: float) -> void:
	var base := _vertex_count(st)
	var u := card.half_u * scale
	var v := card.half_v * scale
	var center := card.center + card.half_v * (scale - 1.0) * 0.5
	var flat_normal := u.cross(v).normalized()
	var corners: Array[Vector3] = [center - u - v, center + u - v, center + u + v, center - u + v]
	var uvs: Array[Vector2] = [
		Vector2(card.region.position.x, card.region.end.y),
		Vector2(card.region.end.x, card.region.end.y),
		Vector2(card.region.end.x, card.region.position.y),
		Vector2(card.region.position.x, card.region.position.y)]
	for k in 4:
		var p := corners[k]
		var spherical := (p - crown_center + Vector3.UP * height * 0.1).normalized()
		if flat_normal.dot(spherical) < 0.0:
			flat_normal = -flat_normal
		st.set_normal(flat_normal.lerp(spherical, SPHERICAL_NORMALS).normalized())
		st.set_color(Color(card.tint, card.tint, card.tint))
		st.set_uv(uvs[k])
		st.add_vertex(p)
	st.add_index(base); st.add_index(base + 2); st.add_index(base + 1)
	st.add_index(base); st.add_index(base + 3); st.add_index(base + 2)
	_counts[st] = base + 4


func _vertex_count(st: SurfaceTool) -> int:
	return _counts.get(st, 0)

#endregion
