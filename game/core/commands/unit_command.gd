class_name UnitCommand
extends RefCounted
## What a controller wants a unit to do during one physics tick.
## A plain data object: it is what will travel over the network in phase 10.
## `move` is in the look frame: x = right, y = forward, length <= 1.
## Held inputs (`run`, `sprint`, `crouch`, `block`) are states; `jump`, `attack_pressed`,
## `attack_released` and `dodge` are one-tick pulses.

## Number of fields of the flat form (`to_array()` / `from_array()`) and their types, in order.
const FIELD_COUNT: int = 19
## The largest whole number a float holds exactly (2^53).
const MAX_EXACT_INT: float = 9007199254740992.0
const _FIELD_TYPES: Array[int] = [TYPE_INT, TYPE_INT, TYPE_FLOAT, TYPE_FLOAT, TYPE_FLOAT, TYPE_FLOAT, TYPE_BOOL, TYPE_BOOL,
		TYPE_BOOL, TYPE_BOOL, TYPE_BOOL, TYPE_BOOL, TYPE_BOOL, TYPE_BOOL, TYPE_FLOAT, TYPE_FLOAT, TYPE_BOOL, TYPE_INT, TYPE_INT]

var tick: int = 0
var unit_id: int = 0
var move: Vector2 = Vector2.ZERO
var look_yaw: float = 0.0
var look_pitch: float = 0.0
## True = run gait (default pace). False = walk.
var run: bool = true
var sprint: bool = false
var crouch: bool = false
var jump: bool = false
var attack_pressed: bool = false
var attack_released: bool = false
var block: bool = false
var dodge: bool = false
## Dodge direction in the look frame (x = right, y = forward). Snapped to 4 directions by the unit.
var dodge_direction: Vector2 = Vector2.ZERO
## One-tick pulse: pick up what lies within reach (projectiles stuck in the ground, in a shield, in a corpse).
var interact: bool = false
## Weapon to bring out: -1 = none asked, else a `Unit.WeaponSlot`. Absolute, so that a replay does not depend on
## what the unit held (the player's controller turns "next weapon" into a slot).
var select_weapon: int = -1
## What the fighter does in a bind (docs/TECH.md 5.13): 0 nothing, 1 force, 2 disengage, 3 break (`Bind.Choice`). Only read while the unit is bound.
var bind_choice: int = 0


## Clamps and cleans the values, so a buggy controller cannot inject NaN or huge vectors.
func sanitize() -> void:
	if not is_finite(move.x) or not is_finite(move.y):
		move = Vector2.ZERO
	move = move.limit_length(1.0)
	if not is_finite(look_yaw):
		look_yaw = 0.0
	if not is_finite(look_pitch):
		look_pitch = 0.0
	look_pitch = clampf(look_pitch, -PI * 0.5, PI * 0.5)
	if not is_finite(dodge_direction.x) or not is_finite(dodge_direction.y):
		dodge_direction = Vector2.ZERO
	select_weapon = clampi(select_weapon, -1, 2)
	bind_choice = clampi(bind_choice, 0, 3)


func duplicate_command() -> UnitCommand:
	var copy := UnitCommand.new()
	copy.tick = tick
	copy.unit_id = unit_id
	copy.move = move
	copy.look_yaw = look_yaw
	copy.look_pitch = look_pitch
	copy.run = run
	copy.sprint = sprint
	copy.crouch = crouch
	copy.jump = jump
	copy.attack_pressed = attack_pressed
	copy.attack_released = attack_released
	copy.block = block
	copy.dodge = dodge
	copy.dodge_direction = dodge_direction
	copy.interact = interact
	copy.select_weapon = select_weapon
	copy.bind_choice = bind_choice
	return copy


## Flat representation, for logs, replays and (later) the wire.
func to_array() -> Array:
	return [tick, unit_id, move.x, move.y, look_yaw, look_pitch, run, sprint, crouch, jump,
		attack_pressed, attack_released, block, dodge, dodge_direction.x, dodge_direction.y, interact, select_weapon, bind_choice]


## A float that is a whole number an int holds without loss (2^53 at most: beyond that a float no longer
## counts every integer, and converting 1e300 to an int is undefined).
static func _is_whole_number(value: float) -> bool:
	return is_finite(value) and absf(value) <= MAX_EXACT_INT and floorf(value) == value


## The command a `to_array()` came from (the same fields, in the same order). Null when `data` is not
## such an array: wrong size or wrong types, as a damaged replay or a hostile packet would send.
static func from_array(data: Array) -> UnitCommand:
	if data.size() != FIELD_COUNT:
		return null
	for index: int in FIELD_COUNT:
		var expected: int = _FIELD_TYPES[index]
		var found: int = typeof(data[index])
		if found == expected:
			continue
		# JSON has one number type: Godot reads every number back as a float, and a 1.0 may be written 1.
		var number_ok: bool = (expected == TYPE_FLOAT and found == TYPE_INT) \
				or (expected == TYPE_INT and found == TYPE_FLOAT and _is_whole_number(data[index]))
		if not number_ok:
			return null
	var cmd := UnitCommand.new()
	cmd.tick = int(data[0])
	cmd.unit_id = int(data[1])
	cmd.move = Vector2(data[2], data[3])
	cmd.look_yaw = data[4]
	cmd.look_pitch = data[5]
	cmd.run = data[6]
	cmd.sprint = data[7]
	cmd.crouch = data[8]
	cmd.jump = data[9]
	cmd.attack_pressed = data[10]
	cmd.attack_released = data[11]
	cmd.block = data[12]
	cmd.dodge = data[13]
	cmd.dodge_direction = Vector2(data[14], data[15])
	cmd.interact = data[16]
	cmd.select_weapon = int(data[17])
	cmd.bind_choice = int(data[18])
	cmd.sanitize()
	return cmd
