class_name RiverMeshBuilder
extends RefCounted
## Flat water ribbon following a river at its water level.
## UV.x is the distance across the river and UV.y the distance along it, in meters,
## so the water shader can scroll its normals in the direction of the flow.

## Extra width on each side, hidden under the banks.
const MARGIN := 4.0


static func build(river: MapRiver, field: PathField) -> ArrayMesh:
	var half_w := river.width * 0.5 + MARGIN
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var count := field.curve.size()
	for k in count:
		var p := field.curve[k]
		var a := p
		var b := p
		if count > 1:
			var prev := field.curve[maxi(k - 1, 0)]
			var next := field.curve[mini(k + 1, count - 1)]
			var dir := (next - prev).normalized()
			var right := Vector2(-dir.y, dir.x)
			a = p - right * half_w
			b = p + right * half_w
		st.set_uv(Vector2(-half_w, field.cumulative[k]))
		st.add_vertex(Vector3(a.x, river.water_level, a.y))
		st.set_uv(Vector2(half_w, field.cumulative[k]))
		st.add_vertex(Vector3(b.x, river.water_level, b.y))
	for k in count - 1:
		var i := k * 2
		st.add_index(i)
		st.add_index(i + 2)
		st.add_index(i + 1)
		st.add_index(i + 1)
		st.add_index(i + 2)
		st.add_index(i + 3)
	st.generate_tangents()
	return st.commit()
