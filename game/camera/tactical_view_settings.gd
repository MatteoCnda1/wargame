class_name TacticalViewSettings
extends Resource
## Balance of the tactical view (docs/TECH.md 5.7): the high camera, the cursor, the picking and the markers.
## Every number is here, in game/data/camera/tactical_view.tres. What differs from one player to the next (cursor speed,
## edge scrolling, magnet...) is in PlayerPreferences, not here.

const DEFAULT_PATH: String = "res://game/data/camera/tactical_view.tres"

static var _default: TacticalViewSettings

@export_group("Zoom")
## Distance from the camera to the point it looks at, on the ground (metres). Speeds are proportional to it.
@export var start_distance: float = 45.0
@export var distance_min: float = 8.0
@export var distance_max: float = 220.0
## One notch of the mouse wheel multiplies the wanted distance by this (below 1 = closer); the opposite notch divides.
@export_range(0.5, 0.99, 0.01) var wheel_step_factor: float = 0.86
## Analog zoom (triggers, PageUp / PageDown): the wanted distance changes by this factor per second at full travel (e-folds).
@export var analog_zoom_rate: float = 1.3
## How fast the distance catches up with the wanted one (per second, exponential: the same at any frame rate).
@export var zoom_smoothing_rate: float = 12.0
## The zoom also slides the view towards the ground point under the cursor, so that the point stays under it.
@export var zoom_to_cursor: bool = true

@export_group("Angles")
## Angle of the line of sight below the horizon: 90 is straight down.
@export_range(5.0, 89.0) var pitch_min_degrees: float = 10.0
@export_range(5.0, 89.0) var pitch_max_degrees: float = 85.0
@export_range(5.0, 89.0) var start_pitch_degrees: float = 55.0
## Keys (rotate left / right, tilt): degrees per second at full press.
@export var rotate_key_speed_degrees: float = 90.0
@export var tilt_key_speed_degrees: float = 50.0

@export_group("Pan")
## Metres per second at full input for each metre of distance: the faster you are zoomed out the faster the view moves.
@export var pan_speed_per_distance: float = 0.9
## Speed multiplier while `sprint` is held.
@export var pan_boost: float = 2.4
## How fast the pan speed catches up with the input (per second, exponential).
@export var pan_smoothing_rate: float = 12.0
## How fast the point looked at follows the height of the ground under it (per second): the view glides over a hill.
@export var follow_ground_rate: float = 9.0
## The look point stays within the terrain, this far from its edge (metres).
@export var terrain_margin: float = 2.0

@export_group("Edge scrolling")
## Distance from the edge of the window where the view starts to move (pixels); full speed at the edge.
@export var edge_margin_px: float = 14.0
## Share of the key pan speed an edge gives.
@export_range(0.1, 1.0) var edge_speed_scale: float = 0.85

@export_group("Ground and scenery")
## The camera stays at least this high above the ground under it (metres).
@export var ground_clearance: float = 1.8
## The ground is read also around the camera, on a circle of this radius, so that a ridge next to it does not cut the picture.
@export var clearance_radius: float = 2.2
## The arm from the look point to the camera is swept with a sphere of this radius against the scenery.
@export var scenery_radius: float = 0.45
## The layers the camera cannot go through (1 world, 2 vegetation): the terrain itself is handled by the ground clearance.
@export_flags_3d_physics var scenery_mask: int = 3
## The look point is lifted this much for the sweep, so that the sweep does not start inside a rock on the ground.
@export var scenery_lift: float = 1.0
## How fast the arm grows back after a hit (metres per second); it shortens at once.
@export var arm_grow_speed: float = 28.0

@export_group("Transition")
@export var transition_seconds: float = 0.75
## Field of view of the tactical camera (degrees).
@export var fov: float = 55.0
@export var near_plane: float = 0.3
@export var far_plane: float = 4000.0

@export_group("Cursor")
## Right stick as a cursor: dead zone, outer saturation and response curve, like the other sticks (StickProfile).
@export var cursor_stick: StickProfile
## Magnet on the units (gamepad only, and only when the player has it on): radius around a unit's screen position (pixels).
@export var magnet_radius_px: float = 34.0
## While the stick is pushed, the cursor is pulled towards the unit with this share of the cursor's top speed (at the unit).
@export_range(0.0, 1.0) var magnet_pull: float = 0.22
## The stick moves the cursor at this share of its speed right on a unit (1 at the edge of the radius): the cursor lingers.
@export_range(0.1, 1.0) var magnet_slowdown: float = 0.6

@export_group("Picking")
## A unit is under the cursor when the cursor is within this many pixels of the segment from its feet to its head.
@export var pick_radius_px: float = 16.0
@export var unit_height: float = 1.8
## Steepest slope of the terrain the ray march assumes (battle_01: 5.7).
@export var terrain_slope_limit: float = 6.5
@export var ray_max_distance: float = 2500.0
## Longest jump of the far part of the ray march (metres).
@export var march_max_step: float = 25.0
## A unit behind a hill or a wall cannot be picked.
@export var pick_needs_sight: bool = true
## Layers that hide a unit from the cursor (1 world, 2 vegetation); the terrain is tested on its heights.
@export_flags_3d_physics var sight_mask: int = 3

@export_group("Markers")
## Size of a unit marker on the screen (pixels) while it stays between the two world sizes below (metres).
@export var marker_size_px: float = 18.0
@export var marker_min_world: float = 0.15
@export var marker_max_world: float = 5.0
## The marker floats this high above the unit's feet (metres).
@export var marker_height: float = 2.35
@export var player_marker_scale: float = 1.35
@export var hover_marker_scale: float = 1.5
@export var dead_marker_enabled: bool = false
## The shape of the marker of each army (by army id, wrapping round), so that the armies are told apart without the colour (colour
## blindness): 0 triangle pointing down, 1 diamond, 2 circle, 3 square, 4 cross. Five armies at most have five shapes.
@export var army_marker_shapes: PackedInt32Array = PackedInt32Array([0, 2, 3, 1, 4])
## The rings on the ground have a dark outline of this width (metres), to read on any ground (yellow grass, bare earth, snow).
@export var ring_outline_width: float = 0.07
@export var ring_outline_color: Color = Color(0.03, 0.03, 0.04)
## Designated point: ring radius on the ground (metres), height of the pin above it, the colour.
@export var point_ring_radius: float = 1.4
@export var point_pin_height: float = 3.2
@export var point_color: Color = Color(1.0, 0.86, 0.25)
## Highlight ring under the unit the cursor is on.
@export var hover_ring_radius: float = 0.85
@export var hover_color: Color = Color(1.0, 1.0, 1.0)
@export var designated_unit_color: Color = Color(1.0, 0.86, 0.25)

@export_group("Slow motion")
## Slow motion is only for a game with a single human player (GDD 14): the multi-player game never slows down.
@export var slow_motion_solo_only: bool = true


## The marker shape of an army.
func marker_shape_for(army_id: int) -> int:
	if army_marker_shapes.is_empty():
		return 0
	return army_marker_shapes[posmod(army_id, army_marker_shapes.size())]


## The shared default resource (loaded once).
static func default() -> TacticalViewSettings:
	if _default == null:
		_default = load(DEFAULT_PATH) as TacticalViewSettings
		if _default == null:
			push_warning("TacticalViewSettings: %s missing, using built-in values" % DEFAULT_PATH)
			_default = TacticalViewSettings.new()
	return _default


func get_cursor_stick() -> StickProfile:
	if cursor_stick == null:
		cursor_stick = StickProfile.new()
		cursor_stick.inner_deadzone = 0.12
		cursor_stick.response_exponent = 1.8
	return cursor_stick
