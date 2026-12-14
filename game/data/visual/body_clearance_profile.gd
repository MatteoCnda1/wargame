class_name BodyClearanceProfile
extends Resource
## Simple volumes of the mannequin on screen, drawn from its bones, that its own arms must stay out of: a sphere for the head, a
## capsule for the neck, a capsule for the trunk, and for each arm two segments (shoulder-elbow, elbow-wrist) and a sphere for the
## fist. Presentation only: used by the test of the poses (`BodyClearance.worst`) and by the arm solve of the poses of the
## ranged weapons; never by the simulation. Every field is written in the .tres. Metres.

@export_group("Body")
## The head sphere: centre this far along the head bone (up) and this far forward of it, with this radius.
@export var head_up: float = 0.13
@export var head_forward: float = 0.0
@export var head_radius: float = 0.12
## The neck: a capsule from the neck bone to the head bone.
@export var neck_radius: float = 0.06
## The trunk: a capsule from the chest bone to this far above the upper chest bone (along it), this wide round its axis.
@export var torso_top_above_upper_chest: float = 0.10
@export var torso_radius: float = 0.10

@export_group("Arms")
@export var upper_arm_radius: float = 0.045
@export var forearm_radius: float = 0.04
## The first part of the upper arm (from the shoulder) is inside the shoulder mass: not measured.
@export var upper_arm_skip: float = 0.10
## The fist: a sphere this far along the hand bone (towards the fingers), this wide.
@export var fist_along: float = 0.03
@export var fist_radius: float = 0.045

@export_group("Arm solve")
## The arm solve turns the elbow round the line shoulder-hand until the arm is no deeper than this in the body (m), trying
## `solver_steps` bends round the circle (nearest to the hint first).
@export var solver_tolerance: float = 0.004
@export_range(4, 72) var solver_steps: int = 36
