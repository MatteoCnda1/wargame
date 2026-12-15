class_name TacticalCamera
extends Node3D
## The high camera of the tactical view (docs/TECH.md 5.7). It orbits a point on the ground (`focus`): `yaw` turns it, `pitch`
## tilts it, `distance` zooms it. Presentation only: it reads the terrain and the scenery, never the simulation.
##  - Every speed is a rate times the frame time and the smoothing is exponential in closed form, so the same input gives the
##    same motion at 30 or at 144 frames per second (`step` is exact for a constant input).
##  - The pan speed is proportional to the distance (so to the height): zoomed out, the view crosses the map at the same pace
##    it crosses the screen.
##  - The camera never goes under the ground (read in the terrain's own triangles, `TerrainSurface`) and never through the
##    scenery (a sphere swept from the look point to the camera, against the layers of the settings).

signal pose_changed

@export var settings: TacticalViewSettings
## The terrain the camera stays above. Without one the ground is the plane y = 0.
var terrain: Terrain3D

## The point on the ground the camera looks at. Its height follows the ground.
var focus: Vector3 = Vector3.ZERO
## Rotation about the vertical (radians, 0 = looking towards -Z, positive = to the left).
var yaw: float = 0.0
## Angle of the line of sight below the horizon (radians).
var pitch: float = deg_to_rad(55.0)
## Distance camera - look point, as shown and as asked.
var distance: float = 45.0
var wanted_distance: float = 45.0
var camera: Camera3D

var _pan_velocity: Vector2 = Vector2.ZERO
## Share of the arm that the scenery leaves free (1 = all of it).
var _arm_fraction: float = 1.0
var _pose: Transform3D = Transform3D.IDENTITY
var _bounds: Rect2 = Rect2()


func _ready() -> void:
	top_level = true
	if settings == null:
		settings = TacticalViewSettings.default()
	if camera == null:
		camera = Camera3D.new()
		camera.name = "Camera"
		add_child(camera)
	camera.fov = settings.fov
	camera.near = settings.near_plane
	camera.far = settings.far_plane
	_refresh_bounds()
	_apply_pose()


func set_terrain(new_terrain: Terrain3D) -> void:
	terrain = new_terrain
	_refresh_bounds()


## Puts the camera where `look_at` is seen from `yaw` and `pitch` at `new_distance`, with nothing in motion.
func place(look_at: Vector3, new_yaw: float, new_pitch: float, new_distance: float) -> void:
	var s := _settings()
	yaw = wrapf(new_yaw, -PI, PI)
	pitch = clampf(new_pitch, deg_to_rad(s.pitch_min_degrees), deg_to_rad(s.pitch_max_degrees))
	distance = clampf(new_distance, s.distance_min, s.distance_max)
	wanted_distance = distance
	focus = _keep_in_bounds(look_at)
	var ground := ground_height(focus.x, focus.z)
	if not is_nan(ground):
		focus.y = ground
	_pan_velocity = Vector2.ZERO
	_arm_fraction = 1.0
	_update_pose(0.0)


## Height of the ground under (x, z): the terrain triangle, the plane y = 0 when there is no terrain, NAN over a hole.
func ground_height(x: float, z: float) -> float:
	if terrain == null:
		return 0.0
	return TerrainSurface.height_at(terrain, x, z)


## Where the camera is and how it looks, as of the last `step` (also valid before the node is in a tree).
func pose() -> Transform3D:
	return _pose


## Moves the camera by one frame of input. Exact for any `delta` as long as the input stays the same.
func step(input: TacticalCameraInput, delta: float) -> void:
	var s := _settings()
	delta = maxf(delta, 0.0)
	var old_distance := distance
	_step_angles(input, s, delta)
	_step_zoom(input, s, delta)
	_step_pan(input, s, delta)
	if input.anchor_valid and s.zoom_to_cursor and old_distance > 0.0 and not is_equal_approx(old_distance, distance):
		# Zooming in by a share f moves the look point by f of the way to the point under the cursor: the product of the
		# shares over a zoom is the ratio of the distances, so the result does not depend on how the zoom was cut into frames.
		var share := 1.0 - distance / old_distance
		focus.x += (input.anchor.x - focus.x) * share
		focus.z += (input.anchor.z - focus.z) * share
	focus = _keep_in_bounds(focus)
	_follow_ground(s, delta)
	_update_pose(delta)


## The unit vector (on the ground) the view looks along.
func forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


func right() -> Vector3:
	return Vector3(cos(yaw), 0.0, -sin(yaw))


## A position lifted, if needed, to the clearance above the ground (the transition uses it too, so that the camera does not
## cut through a hill on its way up).
func clear_ground(position: Vector3) -> Vector3:
	var s := _settings()
	var ground := _highest_ground(position.x, position.z, s.clearance_radius)
	if not is_nan(ground) and position.y < ground + s.ground_clearance:
		position.y = ground + s.ground_clearance
	return position


func _settings() -> TacticalViewSettings:
	if settings == null:
		settings = TacticalViewSettings.default()
	return settings


func _step_angles(input: TacticalCameraInput, s: TacticalViewSettings, delta: float) -> void:
	yaw = wrapf(yaw + input.orbit.x + input.rotate * deg_to_rad(s.rotate_key_speed_degrees) * delta, -PI, PI)
	pitch = clampf(pitch + input.orbit.y + input.tilt * deg_to_rad(s.tilt_key_speed_degrees) * delta,
			deg_to_rad(s.pitch_min_degrees), deg_to_rad(s.pitch_max_degrees))


func _step_zoom(input: TacticalCameraInput, s: TacticalViewSettings, delta: float) -> void:
	# Everything is done on the logarithm of the distance: a zoom feels the same near and far, a notch is a jump of the asked
	# distance, the analog zoom a ramp of it, and the shown distance a first-order lag behind it. The lag is solved in closed
	# form, so cutting a second into 30 or 144 frames gives the same distance.
	var low := log(s.distance_min)
	var high := log(s.distance_max)
	var asked_before := clampf(log(wanted_distance) + log(s.wheel_step_factor) * input.zoom_steps * input.zoom_scale, low, high)
	var asked_after := clampf(asked_before - s.analog_zoom_rate * input.zoom_scale * input.zoom_axis * delta, low, high)
	var ramp := (asked_after - asked_before) / delta if delta > 0.0 else 0.0
	var rate := maxf(s.zoom_smoothing_rate, 0.001)
	var decay := exp(-rate * delta)
	var shown := asked_after - ramp / rate + (log(distance) - asked_before + ramp / rate) * decay
	wanted_distance = clampf(exp(asked_after), s.distance_min, s.distance_max)
	distance = clampf(exp(shown), s.distance_min, s.distance_max)


func _step_pan(input: TacticalCameraInput, s: TacticalViewSettings, delta: float) -> void:
	var asked := (input.pan + input.edge_pan).limit_length(1.0)
	var top_speed := s.pan_speed_per_distance * distance * (s.pan_boost if input.boost else 1.0) * input.pan_scale
	var wanted := (forward() * asked.y + right() * asked.x) * top_speed
	var target := Vector2(wanted.x, wanted.z)
	var rate := maxf(s.pan_smoothing_rate, 0.001)
	var decay := exp(-rate * delta)
	# Integral of a velocity that approaches `target` exponentially: exact whatever the frame time.
	var shift := target * delta + (_pan_velocity - target) * ((1.0 - decay) / rate)
	_pan_velocity = target + (_pan_velocity - target) * decay
	focus.x += shift.x
	focus.z += shift.y


func _follow_ground(s: TacticalViewSettings, delta: float) -> void:
	var ground := ground_height(focus.x, focus.z)
	if is_nan(ground):
		return
	focus.y = lerpf(focus.y, ground, 1.0 - exp(-s.follow_ground_rate * delta))


func _refresh_bounds() -> void:
	_bounds = TerrainSurface.bounds(terrain) if terrain != null else Rect2()


func _keep_in_bounds(point: Vector3) -> Vector3:
	if _bounds.size == Vector2.ZERO:
		return point
	var margin := _settings().terrain_margin
	point.x = clampf(point.x, _bounds.position.x + margin, _bounds.end.x - margin)
	point.z = clampf(point.z, _bounds.position.y + margin, _bounds.end.y - margin)
	return point


func _highest_ground(x: float, z: float, radius: float) -> float:
	if terrain == null:
		return 0.0
	return TerrainSurface.highest_around(terrain, x, z, radius)


## Camera position and orientation from the look point and the angles, then the scenery and the ground.
func _update_pose(delta: float) -> void:
	var s := _settings()
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	var arm_start := focus + Vector3.UP * s.scenery_lift
	var arm := focus + offset - arm_start
	var allowed := _free_arm_fraction(arm_start, arm, s)
	if allowed < _arm_fraction:
		_arm_fraction = allowed
	else:
		var grow := s.arm_grow_speed * delta / maxf(arm.length(), 0.001)
		_arm_fraction = minf(allowed, _arm_fraction + grow)
	var position := arm_start + arm * _arm_fraction
	position = clear_ground(position)
	# Aim at the look point from where the camera really is (a lifted or shortened arm changes the angle a little).
	var to_focus := focus - position
	var basis := Basis.looking_at(to_focus, Vector3.UP) if to_focus.length_squared() > 1e-6 else Basis.from_euler(Vector3(-pitch, yaw, 0.0))
	_pose = Transform3D(basis, position)
	_apply_pose()
	pose_changed.emit()


func _apply_pose() -> void:
	if is_inside_tree():
		global_transform = _pose


## Shows the camera somewhere else for a moment (the transition between the unit's camera and this one) without changing
## where it is in its own terms: the next `step` puts it back.
func show_pose(shown: Transform3D, fov_degrees: float) -> void:
	if not is_inside_tree():
		return
	global_transform = shown
	if camera != null:
		camera.fov = fov_degrees


var _probe: SphereShape3D
var _query: PhysicsShapeQueryParameters3D


## The share of `arm` (from `start`) a sphere can sweep before it meets the scenery.
func _free_arm_fraction(start: Vector3, arm: Vector3, s: TacticalViewSettings) -> float:
	if not is_inside_tree() or arm.length_squared() < 1e-6:
		return 1.0
	var space := get_world_3d().direct_space_state
	# The sphere and the query are kept between frames (they are the same every time but for these few values).
	if _probe == null:
		_probe = SphereShape3D.new()
		_query = PhysicsShapeQueryParameters3D.new()
		_query.shape = _probe
		_query.margin = 0.02
	_probe.radius = s.scenery_radius
	var query := _query
	query.transform = Transform3D(Basis.IDENTITY, start)
	query.motion = arm
	query.collision_mask = s.scenery_mask
	query.exclude = [terrain.get_collision().get_rid()] if terrain != null and terrain.get_collision() != null else []
	if not space.collide_shape(query, 1).is_empty():
		return 1.0 # the look point is already inside something (a rock): there is nothing to shorten the arm against
	var fractions := space.cast_motion(query)
	if fractions.size() != 2:
		return 1.0
	return clampf(fractions[0], 0.0, 1.0)
