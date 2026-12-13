class_name FirstPersonView
extends Resource
## What the player sees of their own arms in first person: where the shield and the sword sit in
## front of the camera at rest and in parry. Presentation only (nothing here is gameplay). Positions
## are in the view frame: x to the right, y up, -z forward, in metres from the eyes; angles are Euler
## degrees. The size of the shield comes from its ShieldData (width, height): a bigger shield covers
## more of the screen. The field of view is `first_person_fov` of game/data/camera/unit_camera.tres.
## The default instance is game/data/visual/first_person_view.tres.

@export_group("Shield")
## Centre of the shield at rest: low and to the left, the arm half hidden by the border of the screen.
@export var shield_rest_position: Vector3 = Vector3(-0.40, -0.36, -0.62)
## Tilt of the face at rest (pitch, yaw, roll). 0 = the face looks straight ahead.
@export var shield_rest_tilt_degrees: Vector3 = Vector3(-8.0, 22.0, 6.0)
## Centre of the shield in parry: raised a little to the left, its upper edge just under the eyes, so
## the head and the weapon of the opponent stay visible over the rim (first_person_view_high.tres raises
## it in front of the face instead).
@export var shield_parry_position: Vector3 = Vector3(-0.12, -0.37, -0.45)
@export var shield_parry_tilt_degrees: Vector3 = Vector3(-4.0, 8.0, 0.0)
## Where the fist that holds the shield grip sits relative to the shield centre (view frame, +Z towards the
## player): behind the face and at its lower rim, so that the shield hides the fist and only the
## forearm comes in from the bottom of the screen.
@export var shield_hand_offset: Vector3 = Vector3(0.0, -0.28, -0.15)
## Seconds to raise the shield to the parry, and to lower it back.
@export var parry_raise_seconds: float = 0.10
@export var parry_lower_seconds: float = 0.18

@export_group("Sword")
## The pommel of the sword at rest, in front of the right hand, low on the right of the screen.
@export var sword_rest_position: Vector3 = Vector3(0.34, -0.34, -0.40)
## Tilt of the blade at rest: pitch (negative = the tip leans forward), yaw, roll.
@export var sword_rest_tilt_degrees: Vector3 = Vector3(-62.0, 0.0, -20.0)
## While the shield is up the sword hand goes to this place instead (pommel, tilt).
@export var sword_parry_position: Vector3 = Vector3(0.34, -0.38, -0.36)
@export var sword_parry_tilt_degrees: Vector3 = Vector3(-50.0, 0.0, -10.0)

@export_group("Arms")
## Seconds to hand an arm over from the animation to the first person pose and back.
@export var blend_in_seconds: float = 0.12
@export var blend_out_seconds: float = 0.06
## Elbows hang this way (view frame, x is mirrored for the left arm): outwards, down, a little back.
@export var elbow_hint: Vector3 = Vector3(0.6, -1.0, 0.3)
## Share of the shoulder swing that the collar bone takes (0..1), and its limit in degrees.
@export var collar_share: float = 0.6
@export var collar_max_degrees: float = 35.0
