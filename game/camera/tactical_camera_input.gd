class_name TacticalCameraInput
extends RefCounted
## What the player asks of the tactical camera during one frame, whatever the device it comes from (keys, mouse, edge of the
## window, sticks, triggers). A plain data object: `TacticalCamera.step` turns it into motion, so the camera can be driven by
## a test or a replay with no Input at all (docs/TECH.md 5.8).

## Move the look point: x right, y forward, in the frame of the view. Keys and the left stick; length at most 1.
var pan: Vector2 = Vector2.ZERO
## The same from the edges of the window (or of the screen for the virtual cursor).
var edge_pan: Vector2 = Vector2.ZERO
## A faster pan (the `tactical_boost` button, held).
var boost: bool = false
## Turn the view: -1 to 1, a share of the key speed (positive = to the left, like a unit's yaw).
var rotate: float = 0.0
## Tilt the view: -1 to 1 (positive = towards the straight-down view).
var tilt: float = 0.0
## Analog zoom: -1 to 1 (positive = closer): triggers, PageUp and PageDown.
var zoom_axis: float = 0.0
## Mouse wheel notches this frame (positive = closer).
var zoom_steps: float = 0.0
## Turn and tilt by a given angle this frame (middle mouse drag, right stick with the orbit button): x = yaw, y = pitch, radians.
var orbit: Vector2 = Vector2.ZERO
## The ground point under the cursor, for the zoom that keeps it under the cursor.
var anchor_valid: bool = false
var anchor: Vector3 = Vector3.ZERO
## Player preferences: multipliers of the pan speed and of the zoom speed (wheel and analog).
var pan_scale: float = 1.0
var zoom_scale: float = 1.0
