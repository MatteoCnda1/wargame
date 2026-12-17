class_name MenuSettings
extends Resource
## How the menus and the flow of a match are laid out and paced. The shipped values are in game/data/ui/menu_settings.tres.

const DEFAULT_PATH: String = "res://game/data/ui/menu_settings.tres"

static var _shared: MenuSettings

@export_group("Screen")
## The menus are drawn for this size and scaled to the window (stretch mode `canvas_items`, aspect `expand`: a wider or a
## taller window shows more room, never less).
@export var reference_size: Vector2i = Vector2i(1920, 1080)
## Space kept free around the content, as a part of the screen's width and height (television safe area).
@export_range(0.0, 0.2) var safe_margin: float = 0.05
@export_group("Loading")
## The loading screen stays at least this long (seconds of real time), so that it is not a flash.
@export var loading_min_seconds: float = 0.8
## Soldiers made per frame while the armies are set up (the bar of the loading screen moves between frames).
@export var spawn_batch: int = 6
## Physics frames waited after the map is in, so that the terrain has its collision before the first tick.
@export var map_settle_frames: int = 10
@export_group("Match")
## Seconds of simulation between the end of the match and its end screen (the last blow has time to be seen).
@export var end_delay_seconds: float = 2.0
## Seconds between the fall of the player's soldier and the moment he takes another one.
@export var takeover_delay_seconds: float = 1.6
## Seconds a short message of the HUD stays.
@export var message_seconds: float = 3.0
## The end screen ignores every key, button and click for this long when it opens (real seconds): the player is still
## fighting, and a blow, a jump or a dodge must not choose "Revanche" or leave for the title.
@export var end_input_delay_seconds: float = 0.8
@export_group("Navigation")
## The mouse over a button gives it the focus (the focus is then always where the pointer is).
@export var hover_grabs_focus: bool = true


static func current() -> MenuSettings:
	if _shared == null:
		_shared = load(DEFAULT_PATH) as MenuSettings
	return _shared
