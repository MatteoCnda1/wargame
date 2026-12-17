class_name EndRuleData
extends Resource
## What decides a match whose time is up, as the settings screen lists it (docs/TECH.md 5.13). The shipped ones are the
## `.tres` files of game/data/match/end_rules/. A rule that is not made yet stays in the list with `available` off: the
## screen shows it greyed, with its `coming_soon` line, and a setup that names it is refused.

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var available: bool = false
## Why it cannot be chosen yet, and what it waits for.
@export var coming_soon: String = ""
