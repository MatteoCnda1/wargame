class_name FormationData
extends Resource
## How an army is laid out on the field at the start (game/data/match/formation.tres, read by `MatchPlan`): a block of
## swordsmen with the commander in the middle of the front rank, and the shooters on the two wings.

## Width over depth of the block of swordsmen: a battle line is wider than deep.
@export var block_aspect: float = 1.6
## The gap between the block and each wing, in steps (the map's `spacing.x`).
@export var wing_gap: float = 2.0
## Most shooters in one row of a wing. Wide enough for a whole wing to stand in ONE row: a shooter aims a flat line at the
## nearest enemy, and any soldier of his own army standing in front of him on that line takes the shot (TECH 5.13).
@export var wing_max_columns: int = 40
## Shift of every other row of a wing, in steps, when a wing needs more than one row (it never does within the modes' sizes).
@export var wing_row_stagger: float = 0.5
## Order in which the roles are dealt out by `ArmyRole.weapon_slot` (sword, bow, crossbow = 0, 1, 2): the first is placed
## first, so the wings alternate crossbowmen and archers.
@export var role_order: PackedInt32Array = PackedInt32Array([0, 2, 1])
