class_name PlantGenerator
extends RefCounted
## Procedural low plants in geometry: a reed or cattail clump, a meadow flower
## clump. Ribbons for blades and leaves, a fan of triangles for a flower, a short
## cylinder for a cattail, all coloured by vertex color and moved by wind_plant.gdshader.
## One surface; the same seed always gives the same clump. The pivot is the middle
## of the base, on the ground.

class Stem:
	var points := PackedVector3Array()
	var height := 0.0
	## 0..1, how far this stem is toward the end of the colour ramp.
	var tone := 0.0
	var has_head := false
	## Rank 0..1: lower LODs keep the stems with the lowest ranks.
	var rank := 0.0
	var tilt := Vector3.UP


var style: PlantStyle
var stems: Array[Stem] = []
var rng := RandomNumberGenerator.new()


func _init(plant_style: PlantStyle, seed: int) -> void:
	style = plant_style
	rng.seed = seed


func generate() -> void:
	var count := rng.randi_range(style.stems_min, style.stems_max)
	for k in count:
		var stem := Stem.new()
		var azimuth := rng.randf_range(0.0, TAU)
		var root_distance := style.radius * sqrt(rng.randf()) * 0.6
		var root := Vector3(cos(azimuth), 0.0, sin(azimuth)) * root_distance
		var out := Vector3(cos(azimuth + rng.randf_range(-0.5, 0.5)), 0.0, sin(azimuth + rng.randf_range(-0.5, 0.5)))
		stem.height = rng.randf_range(style.height_min, style.height_max)
		var lean := deg_to_rad(rng.randf_range(style.lean_min, style.lean_max))
		# Tall stems arch over: the tip leans further than the middle.
		var segments := 6
		for s in segments + 1:
			var t := float(s) / segments
			var curve := t * t
			var p := root + Vector3.UP * stem.height * t + out * tan(lean) * stem.height * curve * 0.5
			p.y -= tan(lean) * stem.height * curve * curve * 0.12
			stem.points.append(p)
		stem.tone = rng.randf()
		stem.rank = float(k) / maxf(count - 1, 1)
		stem.has_head = rng.randf() < style.head_share
		stem.tilt = (stem.points[segments] - stem.points[segments - 1]).normalized()
		stems.append(stem)
	# The heads of the lowest ranks are kept by every LOD: shuffle the ranks.
	for stem in stems:
		stem.rank = rng.randf()


func height() -> float:
	var top := 0.0
	for stem in stems:
		top = maxf(top, stem.points[stem.points.size() - 1].y)
	return top


func build_mesh(lod: int) -> ArrayMesh:
	var keep := style.lod_stem_share[lod]
	var widen := 1.0 / sqrt(keep)
	var segments := style.lod_segments[lod]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for stem in stems:
		if stem.rank > keep:
			continue
		var ribbon_color := _stem_colors(stem)
		if style.kind == PlantStyle.Kind.FLOWER:
			_add_ribbon(st, stem, segments, style.blade_width * widen, ribbon_color[0], ribbon_color[1], false)
			_add_leaves(st, stem, lod, widen)
			_add_flower_head(st, stem, lod, widen)
		else:
			_add_ribbon(st, stem, segments, style.blade_width * widen, ribbon_color[0], ribbon_color[1], true)
			if stem.has_head:
				if style.cattail:
					_add_cattail(st, stem, lod)
				else:
					_add_plume(st, stem, lod, widen)
	st.generate_tangents()
	var mesh := st.commit()
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, style.material)
	return mesh


## Colours at the base and at the tip of a stem.
func _stem_colors(stem: Stem) -> Array[Color]:
	var shift := (stem.tone - 0.5) * style.color_variation
	var base := style.base_color.lerp(style.tip_color, clampf(0.15 + shift, 0.0, 1.0))
	var tip := style.base_color.lerp(style.tip_color, clampf(0.75 + shift, 0.0, 1.0))
	if style.kind == PlantStyle.Kind.FLOWER:
		# Flower stems stay green up to the head.
		tip = style.base_color.lerp(style.tip_color, clampf(0.35 + shift, 0.0, 1.0))
	return [base, tip]


## A tapered ribbon along the stem, `segments` quads, facing a random side.
func _add_ribbon(st: SurfaceTool, stem: Stem, segments: int, width: float, base_color: Color, tip_color: Color, taper: bool) -> void:
	var count := stem.points.size()
	var face := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)).normalized()
	var rows: Array[PackedVector3Array] = []
	var colors: Array[Color] = []
	for s in segments + 1:
		var t := float(s) / segments
		var f := t * (count - 1)
		var i := mini(int(f), count - 2)
		var p := stem.points[i].lerp(stem.points[i + 1], f - i)
		var tangent := (stem.points[mini(i + 1, count - 1)] - stem.points[i]).normalized()
		var across := tangent.cross(face).normalized()
		var half := width * 0.5 * (1.0 - (t * style.tip_taper if taper else t * 0.2))
		rows.append(PackedVector3Array([p - across * half, p + across * half]))
		colors.append(base_color.lerp(tip_color, t))
	for s in segments:
		var normal := (rows[s][1] - rows[s][0]).cross(rows[s + 1][0] - rows[s][0]).normalized()
		normal = normal.lerp(Vector3.UP, 0.5).normalized()
		_quad(st, normal, PackedVector3Array([rows[s][0], rows[s][1], rows[s + 1][1], rows[s + 1][0]]), PackedColorArray([colors[s], colors[s], colors[s + 1], colors[s + 1]]))


## Pairs of leaves low on a flower stem, lying outward.
func _add_leaves(st: SurfaceTool, stem: Stem, lod: int, widen: float) -> void:
	if lod >= 2:
		return
	var color := style.base_color.lerp(style.tip_color, 0.1)
	for k in style.leaves_per_stem:
		var at := stem.points[1].lerp(stem.points[2], rng.randf())
		var azimuth := rng.randf_range(0.0, TAU)
		var out := Vector3(cos(azimuth), 0.25, sin(azimuth)).normalized()
		var side := out.cross(Vector3.UP).normalized()
		var length := style.leaf_length * rng.randf_range(0.8, 1.2)
		var tip := at + out * length
		var half := style.leaf_width * 0.5 * widen
		var mid := at + out * length * 0.5 + Vector3.UP * length * 0.12
		var normal := side.cross(out).normalized()
		_quad(st, normal, PackedVector3Array([at - side * half * 0.2, at + side * half * 0.2, mid + side * half, mid - side * half]), PackedColorArray([color, color, color.lightened(0.1), color.lightened(0.1)]))
		_tri(st, normal, PackedVector3Array([mid - side * half, mid + side * half, tip]), PackedColorArray([color.lightened(0.1), color.lightened(0.1), color.lightened(0.2)]))


## A reed plume: a feathery tuft of pale thin triangles at the top.
func _add_plume(st: SurfaceTool, stem: Stem, lod: int, widen: float) -> void:
	var top := stem.points[stem.points.size() - 1]
	var dir := stem.tilt
	var side := dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.FORWARD).normalized()
	var length := style.head_length * rng.randf_range(0.8, 1.2)
	var half := style.head_radius * widen
	var back := top - dir * length * 0.2
	var tip := top + dir * length
	var normal := side.cross(dir).normalized()
	var pale := style.head_color
	_tri(st, normal, PackedVector3Array([back - side * half, back + side * half, tip]), PackedColorArray([pale.darkened(0.2), pale.darkened(0.2), pale]))
	if lod == 0:
		var side2 := dir.cross(side).normalized()
		_tri(st, side2, PackedVector3Array([back - side2 * half, back + side2 * half, tip]), PackedColorArray([pale.darkened(0.2), pale.darkened(0.2), pale]))


## A cattail: a brown cylinder at the top of a bare stalk.
func _add_cattail(st: SurfaceTool, stem: Stem, lod: int) -> void:
	var top := stem.points[stem.points.size() - 1]
	var dir := stem.tilt
	var length := style.head_length * rng.randf_range(0.85, 1.15)
	var sides := 6 if lod == 0 else 4
	var radius := style.head_radius
	var up := dir
	var ref := Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD
	var u := up.cross(ref).normalized()
	var v := up.cross(u).normalized()
	var bottom := top - dir * length * 0.4
	var upper := top + dir * length * 0.6
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var r0 := u * cos(a0) + v * sin(a0)
		var r1 := u * cos(a1) + v * sin(a1)
		var normal := (r0 + r1).normalized()
		var color := style.head_color * rng.randf_range(0.9, 1.1)
		color.a = 1.0
		_quad(st, normal, PackedVector3Array([bottom + r0 * radius, bottom + r1 * radius, upper + r1 * radius * 0.85, upper + r0 * radius * 0.85]), PackedColorArray([color, color, color.lightened(0.05), color.lightened(0.05)]))
	# A thin spike above the cylinder.
	var spike_tip := upper + dir * length * 0.35
	var spike_color := style.head_color.lightened(0.15)
	_tri(st, u, PackedVector3Array([upper - v * radius * 0.2, upper + v * radius * 0.2, spike_tip]), PackedColorArray([spike_color, spike_color, spike_color]))


## A flower: a fan of petals around a centre, facing up and out.
func _add_flower_head(st: SurfaceTool, stem: Stem, lod: int, widen: float) -> void:
	var top := stem.points[stem.points.size() - 1]
	var axis := (stem.tilt * 0.6 + Vector3.UP * 0.8).normalized()
	var ref := Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.FORWARD
	var u := axis.cross(ref).normalized()
	var v := axis.cross(u).normalized()
	var count := style.petals if lod == 0 else maxi(style.petals / 2, 4)
	var length := style.petal_length * widen
	var width := style.petal_width * widen
	var center_r := style.center_radius * widen
	var petal := style.petal_color
	var tint := rng.randf_range(0.9, 1.08)
	petal = Color(petal.r * tint, petal.g * tint, petal.b * tint)
	for k in count:
		var angle := TAU * k / count + rng.randf_range(-0.1, 0.1)
		var out := (u * cos(angle) + v * sin(angle))
		var side := axis.cross(out).normalized()
		var base := top + out * center_r
		var far := top + out * (center_r + length) - axis * length * 0.12
		var mid := top + out * (center_r + length * 0.6)
		var normal := axis
		_quad(st, normal, PackedVector3Array([base - side * width * 0.2, base + side * width * 0.2, mid + side * width * 0.5, mid - side * width * 0.5]), PackedColorArray([petal.darkened(0.1), petal.darkened(0.1), petal, petal]))
		_tri(st, normal, PackedVector3Array([mid - side * width * 0.5, mid + side * width * 0.5, far]), PackedColorArray([petal, petal, petal.lightened(0.05)]))
	# The centre: a small fan facing up.
	var fan := 6 if lod == 0 else 4
	var lift := axis * center_r * 0.3
	for k in fan:
		var a0 := TAU * k / fan
		var a1 := TAU * (k + 1) / fan
		var c := style.center_color
		_tri(st, axis, PackedVector3Array([top + lift, top + (u * cos(a0) + v * sin(a0)) * center_r, top + (u * cos(a1) + v * sin(a1)) * center_r]), PackedColorArray([c.lightened(0.1), c, c]))


func _quad(st: SurfaceTool, normal: Vector3, p: PackedVector3Array, c: PackedColorArray) -> void:
	for k: int in [0, 1, 2, 0, 2, 3]:
		st.set_normal(normal)
		st.set_color(c[k])
		st.set_uv(Vector2(0.0, p[k].y))
		st.add_vertex(p[k])


func _tri(st: SurfaceTool, normal: Vector3, p: PackedVector3Array, c: PackedColorArray) -> void:
	for k in 3:
		st.set_normal(normal)
		st.set_color(c[k])
		st.set_uv(Vector2(0.0, p[k].y))
		st.add_vertex(p[k])
