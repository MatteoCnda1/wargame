class_name TacticalCursor
extends RefCounted
## The cursor of the tactical view, in window pixels: the mouse's own with the keyboard and mouse, a virtual one pushed by the
## right stick with a gamepad (docs/TECH.md 5.8). The stick goes through the same dead zone and response curve as the other
## sticks (`StickProfile`, values in tactical_view.tres), its speed is a player preference (window heights per second), and an
## optional magnet pulls it lightly towards the units it passes over. Everything is a speed times the frame time: the cursor
## crosses the window in the same time at 30 or at 144 frames per second.

var position: Vector2 = Vector2.ZERO
var viewport_size: Vector2 = Vector2(1920.0, 1080.0)
## The unit under the magnet during the last `push` (an index into the targets given, -1 = none): for the highlight and tests.
var magnet_index: int = -1


func set_viewport_size(size: Vector2) -> void:
	viewport_size = Vector2(maxf(size.x, 1.0), maxf(size.y, 1.0))
	position = _inside(position)


## The mouse moved: the cursor is where it is.
func place(window_position: Vector2) -> void:
	position = _inside(window_position)


func centre() -> void:
	position = viewport_size * 0.5


## Pushes the cursor with the right stick for one frame. `raw` is the stick as the InputMap reports it (x right, y down), `speed`
## the window heights per second at full tilt, `targets` the window positions of what the magnet may pull towards.
func push(raw: Vector2, delta: float, settings: TacticalViewSettings, speed: float, magnet: bool, targets: PackedVector2Array) -> void:
	magnet_index = -1
	var shaped := settings.get_cursor_stick().shape(raw)
	var tilt := shaped.length()
	if tilt <= 0.0:
		return
	var top_speed := speed * viewport_size.y
	var motion_scale := 1.0
	var pull := Vector2.ZERO
	if magnet and not targets.is_empty() and settings.magnet_radius_px > 0.0:
		var nearest := -1
		var nearest_distance := settings.magnet_radius_px
		for i: int in targets.size():
			var distance := position.distance_to(targets[i])
			if distance < nearest_distance:
				nearest_distance = distance
				nearest = i
		if nearest >= 0:
			magnet_index = nearest
			var closeness := 1.0 - nearest_distance / settings.magnet_radius_px
			motion_scale = lerpf(1.0, settings.magnet_slowdown, closeness)
			# A light pull, below the speed of the stick even when it points away: the cursor can always leave.
			var pull_speed := settings.magnet_pull * top_speed * closeness * tilt
			pull = (targets[nearest] - position).limit_length(pull_speed * delta)
	position = _inside(position + shaped * top_speed * motion_scale * delta + pull)


## Share of a pan asked by the cursor against the edges of the window: x right, y forward (the top edge pushes forward).
func edge_pan(margin: float) -> Vector2:
	if margin <= 0.0:
		return Vector2.ZERO
	var pan := Vector2.ZERO
	if position.x < margin:
		pan.x = -(1.0 - position.x / margin)
	elif position.x > viewport_size.x - margin:
		pan.x = (position.x - (viewport_size.x - margin)) / margin
	if position.y < margin:
		pan.y = 1.0 - position.y / margin
	elif position.y > viewport_size.y - margin:
		pan.y = -((position.y - (viewport_size.y - margin)) / margin)
	return pan.limit_length(1.0)


func _inside(point: Vector2) -> Vector2:
	return Vector2(clampf(point.x, 0.0, viewport_size.x), clampf(point.y, 0.0, viewport_size.y))
