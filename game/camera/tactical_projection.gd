class_name TacticalProjection
extends RefCounted
## Screen <-> world for a pinhole camera given by its pose, vertical field of view and window size: the same maths as
## Camera3D (project_ray_normal, unproject_position), but with no camera node and no viewport, so a test or a replay can ask
## the same question as the game does. Window coordinates: x to the right, y down, in pixels.


## Direction of the ray through the window point `screen`.
static func ray_direction(pose: Transform3D, fov_degrees: float, size: Vector2, screen: Vector2) -> Vector3:
	var half := tan(deg_to_rad(fov_degrees) * 0.5)
	var aspect := size.x / maxf(size.y, 1.0)
	var ndc := Vector2(screen.x / maxf(size.x, 1.0) * 2.0 - 1.0, 1.0 - screen.y / maxf(size.y, 1.0) * 2.0)
	return (pose.basis * Vector3(ndc.x * half * aspect, ndc.y * half, -1.0)).normalized()


## Window position of a world point, and its depth in front of the camera in z. z <= 0: behind the camera.
static func project(pose: Transform3D, fov_degrees: float, size: Vector2, world: Vector3) -> Vector3:
	var local := pose.affine_inverse() * world
	var depth := -local.z
	if depth <= 1e-4:
		return Vector3(NAN, NAN, depth)
	var half := tan(deg_to_rad(fov_degrees) * 0.5)
	var aspect := size.x / maxf(size.y, 1.0)
	var ndc_x := local.x / depth / (half * aspect)
	var ndc_y := local.y / depth / half
	return Vector3((ndc_x * 0.5 + 0.5) * size.x, (0.5 - ndc_y * 0.5) * size.y, depth)


## Metres on the screen plane that one pixel covers at `depth` metres.
static func metres_per_pixel(fov_degrees: float, size: Vector2, depth: float) -> float:
	return 2.0 * depth * tan(deg_to_rad(fov_degrees) * 0.5) / maxf(size.y, 1.0)
