class_name ScreenCover
extends RefCounted
## Projection helpers: how much of the screen a flat shape covers through a camera. Normalized screen
## coordinates are -1..1 (x right, y up). The camera's `fov` is the vertical field of view (keep
## height); `aspect` is width / height of the screen.

var aspect: float = 16.0 / 9.0


func _init(screen_aspect: float = 16.0 / 9.0) -> void:
	aspect = screen_aspect


## Fraction (0..1) of the screen covered by the closed polygon of world points `polygon`.
func fraction(polygon: Array[Vector3], camera: Camera3D) -> float:
	return _area(_clip_to_screen(project(polygon, camera))) / 4.0


## World points to normalized screen coordinates (-1..1). Points behind the near plane are clipped
## away first when they form a polygon.
func project(points: Array[Vector3], camera: Camera3D) -> Array[Vector2]:
	var inverse: Transform3D = camera.global_transform.affine_inverse()
	var view: Array[Vector3] = []
	for point: Vector3 in points:
		view.append(inverse * point)
	if view.size() > 2:
		view = _clip_near(view, camera.near)
	var vertical: float = tan(deg_to_rad(camera.fov) * 0.5)
	var screen: Array[Vector2] = []
	for point: Vector3 in view:
		if point.z >= -0.0001:
			continue
		screen.append(Vector2(point.x / (-point.z) / (vertical * aspect), point.y / (-point.z) / vertical))
	return screen


func _clip_near(polygon: Array[Vector3], near: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i: int in polygon.size():
		var a: Vector3 = polygon[i]
		var b: Vector3 = polygon[(i + 1) % polygon.size()]
		var a_in: bool = a.z <= -near
		var b_in: bool = b.z <= -near
		if a_in:
			out.append(a)
		if a_in != b_in:
			out.append(a.lerp(b, (-near - a.z) / (b.z - a.z)))
	return out


## Sutherland-Hodgman against the square -1..1.
func _clip_to_screen(polygon: Array[Vector2]) -> Array[Vector2]:
	var out: Array[Vector2] = polygon
	for edge: int in 4:
		var input: Array[Vector2] = out
		out = []
		for i: int in input.size():
			var a: Vector2 = input[i]
			var b: Vector2 = input[(i + 1) % input.size()]
			var a_in: bool = _inside(a, edge)
			var b_in: bool = _inside(b, edge)
			if a_in:
				out.append(a)
			if a_in != b_in:
				out.append(_cross(a, b, edge))
		if out.is_empty():
			break
	return out


func _inside(p: Vector2, edge: int) -> bool:
	match edge:
		0: return p.x >= -1.0
		1: return p.x <= 1.0
		2: return p.y >= -1.0
	return p.y <= 1.0


func _cross(a: Vector2, b: Vector2, edge: int) -> Vector2:
	var limit: float = -1.0 if edge == 0 or edge == 2 else 1.0
	if edge < 2:
		return Vector2(limit, a.y + (b.y - a.y) * (limit - a.x) / (b.x - a.x))
	return Vector2(a.x + (b.x - a.x) * (limit - a.y) / (b.y - a.y), limit)


func _area(polygon: Array[Vector2]) -> float:
	var total: float = 0.0
	for i: int in polygon.size():
		var a: Vector2 = polygon[i]
		var b: Vector2 = polygon[(i + 1) % polygon.size()]
		total += a.x * b.y - b.x * a.y
	return absf(total) * 0.5
