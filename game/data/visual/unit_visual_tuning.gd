class_name UnitVisualTuning
extends Resource
## Presentation tuning for UnitVisual: blend times, animation speeds, reactions, ragdoll, hit zones.
## Lives in a .tres (game/data/visual/unit_visual_tuning.tres); nothing here is gameplay.
## Durations are in seconds unless the name says ticks (the simulation runs at 60 ticks/s).

@export_group("Blending")
## Default cross-fade between two animation states, in seconds.
@export var xfade_default: float = 0.12
## Per destination state overrides (state name of the animation tree -> seconds). The states of the
## tree are Locomotion, Crouch, Sprint, Block, Air, Attack, Dodge, Hit, Stunned, Death, ShieldBash.
@export var xfade_overrides: Dictionary = {}
## Cross-fade between two clips inside one state of several clips (Air, Attack, Dodge, Hit), seconds.
@export var pick_xfade_overrides: Dictionary = {}

@export_group("Locomotion")
## Ground speed (m/s) that each clip covers at 1x, measured on the planted feet (tools/measure_clip_speeds.gd), to keep them from sliding.
@export var walk_clip_speed: float = 1.05
@export var run_clip_speed: float = 5.2
@export var sprint_clip_speed: float = 8.0
@export var crouch_clip_speed: float = 0.55
## Speeds of the two rings of the locomotion blend space and of the crouch space (m/s). A bound
## unit overrides them with its own UnitStats (walk, run, crouch speed): these are the fallback.
@export var walk_ring_speed: float = 1.7
@export var run_ring_speed: float = 4.2
@export var crouch_ring_speed: float = 1.6
@export var min_time_scale: float = 0.6
@export var max_time_scale: float = 1.6
## The crouch clip is slow: the unit's crouch speed needs a faster playback.
@export var crouch_max_time_scale: float = 3.0
## Below this horizontal speed (m/s) the unit counts as standing still.
@export var idle_speed_threshold: float = 0.15

@export_group("Strafe twist")
## How much of the movement angle (against the look direction) turns the pelvis, 0..1.
@export var twist_factor: float = 0.55
@export var twist_max_degrees: float = 50.0
## Smoothing of the twist, in seconds.
@export var twist_smoothing: float = 0.10
## Share of the twist that the three spine bones take back (so the torso keeps facing the target).
@export var twist_spine_counter: float = 1.0
## Smoothing of the body lean while dodging, in seconds.
@export var pivot_smoothing: float = 0.04

@export_group("Air and landing")
## Time the JumpStart clip plays before the fall loop takes over.
@export var jump_start_time: float = 0.35
## Minimum landing animation time; moving cancels the rest after this.
@export var land_min_time: float = 0.25
@export var land_hard_speed: float = 6.0
## Landing lasts this much longer after a fall faster than `land_hard_speed`.
@export var land_hard_factor: float = 1.8
## Moving faster than this (m/s) cancels the landing animation.
@export var land_cancel_speed: float = 1.5

@export_group("Reactions")
## Time a hit reaction stays on screen before locomotion can resume.
@export var hit_reaction_time: float = 0.35
## Hits arriving while the unit is in these combat states are not drawn as a flinch.
@export var hit_ignored_states: PackedStringArray = ["WINDUP", "ACTIVE", "DODGING", "DEAD", "STAGGERED", "BLOCKING", "BLOCK_IMPACT"]
## BLOCK_IMPACT: the shield jerks back this far (m), tilts by this much (degrees), the body recoils.
@export var block_shake_distance: float = 0.07
@export var block_shake_degrees: float = 9.0
@export var block_recoil_distance: float = 0.04
## Dodge: the body leans into the step by this much (degrees).
@export var dodge_lean_degrees: float = 14.0
## Sideways dodge: the pelvis turns this far (degrees) towards the step.
@export var dodge_twist_degrees: float = 70.0

@export_group("Death and ragdoll")
## False: no ragdoll at all, the death clip is all there is (a low-end setting). When true, the death
## variant (game/data/visual/death_profile.tres) says when the body is handed to physics.
@export var death_ragdoll_enabled: bool = true
## Strength (N·s) of the push along the fatal blow. A death without a blow (`kill()` with no
## info) gets no push: the body just collapses.
@export var ragdoll_impulse: float = 40.0
## The push keeps at least this horizontal share, so a vertical chop does not drive the body into the ground.
@export var ragdoll_min_horizontal: float = 0.6
## Cap of the speed (m/s) and of the spin (rad/s) a body takes over from the death clip when physics starts.
@export var death_inherit_max_speed: float = 7.0
@export var death_inherit_max_spin: float = 14.0
## The push of a lethal blow on the bone that was hit never changes its speed by more than this (m/s) nor
## spins it faster than `death_impact_max_spin` (rad/s): a light forearm or a foot hit by a heavy blow
## would otherwise be flung. What the cap holds back is shared by the whole body.
@export var death_impact_max_speed: float = 6.0
@export var death_impact_max_spin: float = 20.0
## A ragdoll started without a death variant (`start_ragdoll()` called by hand): share of the impulse applied
## at shoulder height (topples the torso the way the blow went) and its height (m).
@export var ragdoll_chest_push_share: float = 0.2
@export var ragdoll_chest_push_height: float = 0.18
## Simulated ragdolls at most (TECH §2.2). Further deaths play their death clip to the end instead.
@export var max_active_ragdolls: int = 20
## A ragdoll slower than `ragdoll_rest_speed` (m/s) for this long is frozen where it lies...
@export var ragdoll_freeze_after: float = 6.0
@export var ragdoll_rest_speed: float = 0.15
## The rest speed of a ragdoll is checked every this many ticks (it is the costly part of watching it).
@export var ragdoll_rest_check_ticks: int = 6
## ...and any ragdoll is frozen after this long.
@export var ragdoll_max_time: float = 14.0
## Extra time after the death clip ends before the corpse stops being evaluated.
@export var death_clip_hold: float = 0.3

@export_group("Animation level of detail")
## Level 1 (beyond about 40 m, TECH §3): the pose advances every N ticks (staggered by unit id).
@export var lod_manual_interval_ticks: int = 4

@export_group("Hit zones and blade")
## Zones are only kept up to date while a unit that is winding up or swinging is close: closer than
## the reach of its weapon (grip + blade + `hit_zone_arm_reach`) plus `hit_zone_alert_margin` (m),
## which covers the steps it takes during the swing. `hit_zone_default_reach` for a unit with no weapon.
@export var hit_zone_arm_reach: float = 0.7
@export var hit_zone_alert_margin: float = 1.8
@export var hit_zone_default_reach: float = 2.0
## The most (m) an attacker may walk in one round for the grid of UnitThreats to see it where it is
## (any_near looks in the cells around the unit): a margin on the cell size, never on the answer.
@export var hit_zone_threat_drift: float = 1.0
## Ticks the zones stay on after the last close threat (a swing may still be in flight).
@export var hit_zone_hold_ticks: int = 20
@export var hit_zones: Array[HitZoneData] = []

@export_group("Sockets")
## Eye position relative to the Head bone at rest, in model space (+Z is forward in the glTF).
@export var eye_offset: Vector3 = Vector3(0.0, 0.085, 0.09)
## The `head` socket (eyes of the first person camera) never goes farther than this from the axis
## of the unit's capsule, horizontally (m): the camera must not go through a wall the capsule stands
## against. The Head bone and the head hit zone are not limited.
@export var eye_max_offset: float = 0.30
## Grip in the hand (the socket origin is the pommel; the grip centre sits 0.1 m along the blade): offset from the Hand bone and rotation (Euler degrees) in bone space.
@export var weapon_offset: Vector3 = Vector3(-0.1, 0.08, 0.03)
@export var weapon_rotation_degrees: Vector3 = Vector3(0.0, 0.0, -90.0)
## Shield on the outside of the left forearm: offset along the bone and rotation.
@export var shield_offset: Vector3 = Vector3(-0.075, 0.13, 0.0)
@export var shield_rotation_degrees: Vector3 = Vector3(0.0, -90.0, 0.0)
## Where the `Grip` marker of the ROUND shield is in the frame of its face (x right, y up, z out of the face): the shield the baked blows and the
## stance were measured with, so that the face of the round shield is where the grey disc was and ShieldData.hold_offset is the difference of the
## grips for another shield (a test recomputes it from the markers of the two models).
@export var shield_hold_point: Vector3 = Vector3(0.0, 0.02, -0.0333)
## First person: the FirstPersonView places the shield by its centre, tuned for a shield of this half height (the grey disc of 0.66 m). A taller shield
## (the pointed one) is lowered by the difference, a smaller one raised: the upper edge stays where the view put it, just under the eyes, whatever
## the shield (the roadmap asks for the rim under the eyes; the guard of the simulation, 9 cm above the eyes, is another matter, see docs/TECH.md 5.2).
@export var first_person_reference_half_height: float = 0.33
## The modelled sword is held by its `Grip` marker, which sits this far along the blade from the pommel in the hand (the grey sword had its grip centre
## at 0.1 m): the model moves along the blade so that its grip is where the grey one was, and the hand does not move.
@export var weapon_hold_along: float = 0.1
## First person: the Head bone is scaled down to this (the arms and the weapon stay).
@export var first_person_head_scale: float = 0.001

@export_group("Slung shield while aiming")
## Third person, aiming a bow or a crossbow over the shoulder: the shield slung on the back of the unit the camera
## follows would hide the lower left quarter of the screen. It is drawn dithered (hashed alpha, no blending: no sorting
## problem, a see-through shadow) with this opacity, 1 = opaque. It only concerns the unit of the camera; the other units, the
## shield on the forearm and the first person are not touched. Here and not in UnitCameraSettings: it is how a shield is
## drawn (UnitVisual), the camera only says that the view is aiming. Presentation only: the shield still stops arrows.
@export_range(0.0, 1.0, 0.01) var aimed_slung_shield_opacity: float = 0.35
## Seconds the shield takes to go from opaque to `aimed_slung_shield_opacity` when the aim starts, and back when it ends (0 = at once).
@export_range(0.0, 1.0, 0.01) var slung_shield_fade_seconds: float = 0.15

@export_group("Shield carried, sword held")
## The shield arm: the elbow turns about the line shoulder-wrist by this much a second at most (degrees).
@export var elbow_turn_degrees_per_second: float = 540.0
## The shield drawn as carried (at the carry pose of the solid) rises in this long (s) once the soldier only carries it, and falls in this long when he uses it.
@export var carry_rise_seconds: float = 0.25
@export var carry_fall_seconds: float = 0.0334
## What the stride adds to the carried shield: the trunk moves it by this much (m) and this much (degrees) at most from the mean pose of the trunk,
## averaged over `carry_mean_seconds`.
@export var carry_follow_metres: float = 0.04
@export var carry_follow_degrees: float = 5.0
@export var carry_mean_seconds: float = 0.3
## The follow of the trunk is held back while the solid moves (crouching, standing up: it moves by its own stance): above `carry_follow_still_metres` a tick it goes in `carry_follow_fall_seconds` and comes back in `carry_follow_rise_seconds` once it is still.
@export var carry_follow_still_metres: float = 0.01
@export var carry_follow_fall_seconds: float = 0.05
@export var carry_follow_rise_seconds: float = 0.3
## The blade that stopped: the hand gives by this much (m) while the clip goes on (after the first frame), the first frame brings the blade back by this
## much at most, a unit that does not solve the arm moves the sword by `blade_shift_far` at most, and the hand is held for this long (s) at most.
@export var blade_shift_max: float = 0.25
@export var blade_shift_first: float = 0.6
@export var blade_shift_far: float = 0.04
@export var blade_hold_max_seconds: float = 1.2
## The hand is held through the ACTIVE ticks of the blow that landed and, easing out, through its RECOVERY; it is let go over this long (s) when something else happens.
@export var blade_release_seconds: float = 0.1
## The share of the RECOVERY (0 to 1) through which the hand is held whole before it eases back onto the animation (the animation has the blade past the surface until about 40 % of a heavy blow's RECOVERY).
@export_range(0.0, 0.95) var blade_hold_ease_start: float = 0.4
## How long (s) the shield arm keeps the body clearance pass after a dodge, a jump, a crouch, a blow or a stagger (landing and standing up).
@export var shield_clearance_seconds: float = 0.5
## The share of the arm's length (0 to 1) the fist may be from the shoulder: a handle farther than that is brought towards the shoulder.
@export_range(0.5, 1.0) var shield_reach_share: float = 0.97
## After a change of animation level the shield drawn goes to its other pose (the arm solved or not) by this much (m) a tick at most, for this many ticks.
@export var lod_shield_travel_per_tick: float = 0.06
## A soldier who moves faster than this (m/s) when he strikes has the shield drawn kept to the speed of its solid (`ShieldStance.move_per_tick`); slower, it is not limited (the baked blows).
@export var blow_travel_min_speed: float = 0.5
@export var lod_shield_travel_ticks: int = 40

@export_group("Proximity fade")
## What comes nearer than `min` to the camera disappears (dithered up to `max`, opaque beyond): the lens
## never ends up inside a body (ProximityFade). A `max` of 0 switches the fade off.
## The bodies of the others: nothing is drawn within 0.25 m of the camera.
@export var fade_min_distance: float = 0.25
@export var fade_max_distance: float = 0.6
## The body of the player in first person (the arms of the animation during a blow: shoulders and upper
## arms right behind the camera). The arms the view holds (sword, shield) stay beyond `max`.
@export var own_body_fade_min_distance: float = 0.32
@export var own_body_fade_max_distance: float = 0.5
## The sword and the shield of the player in first person.
@export var own_gear_fade_min_distance: float = 0.12
@export var own_gear_fade_max_distance: float = 0.25
## First person: the shield is drawn over the world, like the weapon of a first person shooter. At contact
## the opponent's head, shoulder or blade reaches the plane of the shield (0.37 m from the eyes when it is
## raised): without this the shield is cut by them and they show through its face.
@export var own_shield_overdraw: bool = true
## Draw order of the overdrawn shield (boss, face, rim in that order, one more each): above everything else.
@export var own_shield_render_priority: int = 100
## The overdrawn shield ignores the lights. The player sees its back, which the sun and the shadow of the
## player's own body light or leave dark depending on where he looks: the disc went from brown to almost
## black from one second to the next. Unshaded, its tint is the same in every direction.
@export var own_shield_unshaded: bool = false
## Multiplies the colour of the unshaded shield (an unshaded surface does not get the ambient and sun light
## that made the lit one lighter).
@export_range(0.5, 3.0, 0.05) var own_shield_brightness: float = 1.4
## The overdrawn shield, when it is lit (not unshaded): how much each part glows with its own colour, so that
## the back of the shield (planks, straps, grip) is never black whichever way the sun and the shadow of the
## player's body fall, and still has its relief from the light. 0 = lit only by the scene.
@export_range(0.0, 1.5, 0.05) var own_shield_fill: float = 0.45
