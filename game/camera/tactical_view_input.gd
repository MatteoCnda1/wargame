class_name TacticalViewInput
extends TacticalCameraInput
## One frame of everything the player asks of the tactical view: the camera's part (`TacticalCameraInput`) plus the cursor and
## the click. Read from the devices by `TacticalView`, or written by a test or a replay.

## The right stick as the InputMap reports it (x right, y down); the cursor's. Zero while the orbit button turns the view.
var cursor_stick: Vector2 = Vector2.ZERO
## The mouse, in window pixels, and whether it moved since the last frame.
var mouse_position: Vector2 = Vector2.ZERO
var mouse_moved: bool = false
## A click (the left mouse button or A) happened this frame, at the cursor.
var click: bool = false
