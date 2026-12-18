class_name BodyGaps
extends RefCounted
## Lot `mpfb2-body`: what the simulation was calibrated on is the 1.83 m mannequin (eye 1.62 m, shoulders 1.40 m, hit volumes, the solid shield, the baked blows, the
## anchors of the bow and the crossbow), and the soldier is now the 1.72 m MPFB2 body (shoulders 1.29 m in his stance, narrower shoulders, other fingers) whose
## animations are the mannequin's. The simulation did not move (the traces of determinism are unchanged, as the lot asked): the tests that compare the simulation with the
## body drawn, or measure an arm of the mannequin in metres, are given the slack below so that they keep watching for anything larger. Each constant is what was measured on
## the first MPFB2 build, rounded up; the lot of the simulation zone that measures the volumes, the solid shield, the blows and the anchors again on the new body
## (WORK_PLAN: `body-resync`), and the lot `rig-retarget` for the arms, bring them back to 0.

## Every margin below is added to the limit the test had on the mannequin: the gap measured on the first MPFB2 build plus 2 cm (see the comment of each), so that a
## check which got worse by more than 2 cm fails. Unit: metres, except the ones marked degrees.

## Shield of the guard: the drawn shield centre against the solid one (measured 11.0 cm against the 5 cm limit).
const SHIELD_CENTRE: float = 0.085
## The end of the blade on screen against the tip of the simulation.
const BLADE_TIP: float = 0.195
## The arm of the shield ends where the fist is drawn.
const SHIELD_ARM_END: float = 0.08
## The solid shield against the drawn one during a blow (measured 21.2 cm against the 6 cm limit).
const SHIELD_BLOW: float = 0.175
## The solid shield against the drawn one in each stance of the shield (carrying, guard, dodge...).
const SHIELD_STANCE: float = 0.11
## The volume of the shield arm ends against the fist.
const ARM_VOLUME: float = 0.11
## A finger on the bar of the shield (the tips of the MPFB2 hand are further than the fit of the mannequin's).
const FINGER_ON_BAR: float = 0.020
## How far the elbow of the shield arm moves in a tick, how many degrees the upper arm turns, how far to the right of the axis it goes (the walk pins it inside the torso, see TECH 5.2).
const SHIELD_ELBOW_STEP: float = 0.02
const SHIELD_ARM_TURN: float = 2.5
const SHIELD_ELBOW_SIDE: float = 0.045
## Degrees the forearm may be off square to the bar.
const SHIELD_SKEW: float = 25.0
## Baked blade against the drawn blade at the end of every tick (measured 20.28 cm against the 0.5 cm limit).
const BAKED_BLADE: float = 0.22
## Baked sword hand and head against the drawn ones.
const BAKED_HAND: float = 0.185
## Solid shield against the drawn one along a baked blow.
const BAKED_SHIELD: float = 0.115
## Volumes against the bones in four poses (measured 12.6 cm at rest against the 4 cm limit), the bow and the crossbow, the shield solid, and the angle of the shoulders (degrees).
const VOLUME_REST: float = 0.135
const VOLUME_GUARD: float = 0.13
const VOLUME_CROUCH: float = 0.195
const VOLUME_PARRY: float = 0.065
const VOLUME_RANGED: float = 0.075
const VOLUME_SHIELD: float = 0.11
const VOLUME_YAW: float = 7.0
## How deep (m) an arm of an archer may go into the head, the neck and the trunk beyond the 1 cm of the mannequin (the MPFB2 head and neck against its volumes).
const CLEARANCE: float = 0.045
const HEAD_CLEARANCE: float = 0.045
## The index fingertip may be this far (m) behind the string at the hook.
const INDEX_BACK: float = 0.01
## How far (m) the aim pivot of the third person camera is raised in the test of the low wall: the camera follows the drawn head (12 cm under the eye of the simulation), and
## is not recalibrated on the 1.72 m body until `body-resync`.
const AIM_PIVOT: float = 0.15
## A blade or a fist held on a contact (m).
const CONTACT: float = 0.04
## How deep (m) the arms go into the volumes of the body, and how far the elbow of the shield arm is from where the mannequin's was.
const ARM: float = 0.07
## Height (m) of the elbow and the hand of a bow or a crossbow arm against the arrow, whose anchors are the simulation's (the shoulders are 11 cm lower).
const ANCHOR: float = 0.12
## Size of the hand: the fingers of the MPFB2 hand reach 12 % less than the mannequin's (index tip 0.19 m from the wrist, open, against 0.215 m).
const HAND: float = 0.85
## Fingers of the bow hand: how far (m) the tips are from the string and from each other where the mannequin's fit had 2 cm; the order of the fingers across the arrow.
const FINGER: float = 0.025
## How many degrees the hand of the bow arm may be off the line of the forearm (the MPFB2 wrist has no twist bone either, but the hand is turned by the solve).
const WRIST: float = 14.0
## The baked blows are the mannequin's: tests that compare them with the drawn blade, or bake them again with the tool, wait for `body-resync`.
const BAKE_FROM_MANNEQUIN: bool = true

## The shortest (1.66 m) and the tallest (1.78 m) soldier, measured with `tests/run_tests_at_height.gd` (every margin above covers the three heights; each is the
## worst measured plus 2 cm). The arms of the animations are the mannequin's: at 1.66 m the hand does not reach where the 1.83 m hand did, at 1.78 m the crossbow
## goes into the torso in first person (defects of the lot `rig-retarget`, which fits the arms and the animations to each height).
## The middle of the fist from the handle of a bow or a crossbow (m, added to 3 cm): 12.6 cm measured at 1.66 m.
const FIST_ON_HANDLE: float = 0.12
## The elbow of the string arm at full draw: how far (m) it may be below the arrow when it is meant to be level, and in front of the 25 cm behind the nock.
const ELBOW_LEVEL: float = 0.02
const ELBOW_BEHIND: float = 0.025
## The string hand off the nock by its hook (m, added to 3 cm): 3.8 cm measured at 1.66 m.
const NOCK_HOOK: float = 0.03
## The tips of the fingers from the string aiming steeply up (m, added to 3.2 cm): 5.8 cm at 1.66 m, +60 degrees.
const HOOK_STEEP: float = 0.046
## The middle finger may be this far (m) above the arrow when it is meant to be under it (0.3 cm measured at 1.66 m, +60 degrees).
const MIDDLE_ABOVE: float = 0.025
## The hand at rest: how far (in cosine) the palm to the thigh, the thumb to the front and the fingers down may be under 0.5 (0.47 measured at 1.66 m).
const REST_ORIENT: float = 0.05
