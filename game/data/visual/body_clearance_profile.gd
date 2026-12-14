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
## How many times the hand may be pushed out of the body when no bend of the elbow is clear, and the farthest it may go (m).
@export_range(0, 8) var solver_pushes: int = 6
@export_range(0.0, 0.2) var solver_hand_push: float = 0.04
## The farthest (degrees) the elbow may be turned round the line shoulder-hand to clear the body: beyond, it would jump to the other
## side of the body (the hand is pushed out instead).
@export_range(10.0, 180.0) var solver_max_turn_degrees: float = 60.0
## How fast the elbow may turn round the line shoulder-hand (degrees per second), so that it does not jump between two frames.
@export_range(60.0, 3600.0) var solver_elbow_degrees_per_second: float = 900.0
