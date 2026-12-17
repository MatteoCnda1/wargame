class_name GameTheme
extends RefCounted
## The one Theme of the game's interface (game/ui/theme/game_theme.tres, written by tools/build_ui_theme.gd) and the
## names of its type variations, so that screens never write them as loose strings.

const PATH: String = "res://game/ui/theme/game_theme.tres"

const TITLE_LABEL: StringName = &"TitleLabel"
const HEADING_LABEL: StringName = &"HeadingLabel"
const DIM_LABEL: StringName = &"DimLabel"
const HUD_LABEL: StringName = &"HudLabel"
const HINT_LABEL: StringName = &"HintLabel"
const VICTORY_LABEL: StringName = &"VictoryLabel"
const DEFEAT_LABEL: StringName = &"DefeatLabel"
const PRIMARY_BUTTON: StringName = &"PrimaryButton"
const UNAVAILABLE_BUTTON: StringName = &"UnavailableButton"
const SELECTOR_BUTTON: StringName = &"SelectorButton"
## A selector row that offers something not made yet (greyed, like `UNAVAILABLE_BUTTON`).
const UNAVAILABLE_SELECTOR: StringName = &"UnavailableSelector"
const PANEL: StringName = &"MenuPanel"
const HUD_PANEL: StringName = &"HudPanel"
const MESSAGE_PANEL: StringName = &"MessagePanel"
const SCRIM_PANEL: StringName = &"ScrimPanel"
const HEALTH_BAR: StringName = &"HealthBar"
const STAMINA_BAR: StringName = &"StaminaBar"
const LOADING_BAR: StringName = &"LoadingBar"

static var _shared: Theme


static func current() -> Theme:
	if _shared == null:
		_shared = load(PATH) as Theme
	return _shared
