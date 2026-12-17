class_name BodyGaps
extends RefCounted
## Lot `mpfb2-body`: what the simulation was calibrated on is the 1.83 m mannequin (eye 1.62 m, shoulders 1.40 m, hit volumes, the solid shield, the baked blows, the
## anchors of the bow and the crossbow), and the soldier is now the 1.72 m MPFB2 body (shoulders 1.29 m in his stance, narrower shoulders, other fingers) whose
## animations are the mannequin's. The simulation did not move (the traces of determinism are unchanged, as the lot asked): the tests that compare the simulation with the
## body drawn, or measure an arm of the mannequin in metres, are given the slack below so that they keep watching for anything larger. Each constant is what was measured on
## the first MPFB2 build, rounded up; the lot of the simulation zone that measures the volumes, the solid shield, the blows and the anchors again on the new body
## (WORK_PLAN: `body-resync`), and the lot `rig-retarget` for the arms, bring them back to 0.

## Distance (m) between a thing of the simulation (a volume, the solid shield, a baked blade) and the same thing drawn.
const SIM: float = 0.20
## The same, for a blade or a fist held on a contact (m).
const CONTACT: float = 0.04
## How deep (m) the arms go into the volumes of the body, and how far the elbow of the shield arm is from where the mannequin's was.
const ARM: float = 0.07
## Angle (degrees) between the shoulders of the volumes and the drawn ones, and the elbow's turn per tick.
const ANGLE: float = 9.0
## Height (m) of the elbow and the hand of a bow or a crossbow arm against the arrow, whose anchors are the simulation's (the shoulders are 11 cm lower).
const ANCHOR: float = 0.12
## Size of the hand: the fingers of the MPFB2 hand reach 12 % less than the mannequin's (index tip 0.19 m from the wrist, open, against 0.215 m).
const HAND: float = 0.88
## Fingers of the bow hand: how far (m) the tips are from the string and from each other where the mannequin's fit had 2 cm; the order of the fingers across the arrow.
const FINGER: float = 0.025
## How many degrees the hand of the bow arm may be off the line of the forearm (the MPFB2 wrist has no twist bone either, but the hand is turned by the solve).
const WRIST: float = 10.0
## The baked blows are the mannequin's: tests that compare them with the drawn blade, or bake them again with the tool, wait for `body-resync`.
const BAKE_FROM_MANNEQUIN: bool = true
