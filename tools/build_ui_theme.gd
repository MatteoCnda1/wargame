extends SceneTree
## Writes the one Theme of the interface (game/ui/theme/game_theme.tres): colours, the two fonts (Cinzel for titles, Alegreya
## Sans for text, both under the SIL Open Font License, see assets/LICENSES.md), and the styles of every control the menus
## and the HUD use. Run it again after changing a colour or a size here; the result is the file the game loads.
##   godot --headless --path . --script res://tools/build_ui_theme.gd
## Sober and medieval: dark warm ground, parchment text, aged gold for what is chosen, a muted red for danger. The focus
## is a thick gold frame no other state has, so that a player with a gamepad always sees where he is.

const OUT: String = "res://game/ui/theme/game_theme.tres"
const FONT_TITLE: String = "res://assets/fonts/Cinzel-Variable.ttf"
const FONT_TEXT: String = "res://assets/fonts/AlegreyaSans-Regular.ttf"
const FONT_MEDIUM: String = "res://assets/fonts/AlegreyaSans-Medium.ttf"
const FONT_BOLD: String = "res://assets/fonts/AlegreyaSans-Bold.ttf"

const INK := Color("120f0c")
const PANEL := Color(0.105, 0.092, 0.078, 0.94)
const PANEL_EDGE := Color("54452c")
const BUTTON := Color("221d16")
const BUTTON_HOVER := Color("30291e")
const BUTTON_PRESSED := Color("17130e")
const TEXT := Color("e8dec6")
const TEXT_BRIGHT := Color("fff6dc")
const TEXT_DIM := Color("b3a583")
const TEXT_OFF := Color("7d7358")
const GOLD := Color("e0ab45")
const GOLD_DEEP := Color("8c6a28")
const RED := Color("a63a2e")
const RED_SOFT := Color("d9594a")

const BASE_SIZE: int = 30
const SMALL_SIZE: int = 26


func _initialize() -> void:
	var theme := Theme.new()
	var title := _title_font(700.0)
	var heading := _title_font(600.0)
	var text := load(FONT_TEXT) as Font
	var medium := load(FONT_MEDIUM) as Font
	var bold := load(FONT_BOLD) as Font
	theme.default_font = text
	theme.default_font_size = BASE_SIZE

	_labels(theme, title, heading, bold)
	_buttons(theme, medium)
	_panels(theme)
	_bars(theme)
	_misc(theme)

	var error := ResourceSaver.save(theme, OUT)
	if error != OK:
		push_error("cannot write %s (error %d)" % [OUT, error])
		quit(1)
		return
	print("theme written: ", OUT)
	quit(0)


func _title_font(weight: float) -> Font:
	var variation := FontVariation.new()
	variation.base_font = load(FONT_TITLE) as Font
	variation.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	return variation


func _box(color: Color, border: Color = Color.TRANSPARENT, border_width: int = 0, radius: int = 4, margin: Vector2 = Vector2(24, 12)) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.content_margin_left = margin.x
	box.content_margin_right = margin.x
	box.content_margin_top = margin.y
	box.content_margin_bottom = margin.y
	return box


func _labels(theme: Theme, title: Font, heading: Font, bold: Font) -> void:
	theme.set_color("font_color", "Label", TEXT)
	theme.set_font_size("font_size", "Label", BASE_SIZE)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.55))
	theme.set_constant("shadow_offset_x", "Label", 1)
	theme.set_constant("shadow_offset_y", "Label", 2)
	theme.set_color("font_color", "RichTextLabel", TEXT)
	theme.set_font_size("normal_font_size", "RichTextLabel", BASE_SIZE)
	theme.set_font("bold_font", "RichTextLabel", bold)
	_label_variation(theme, "TitleLabel", title, 124, GOLD)
	_label_variation(theme, "HeadingLabel", heading, 46, TEXT_BRIGHT)
	_label_variation(theme, "VictoryLabel", title, 112, GOLD)
	_label_variation(theme, "DefeatLabel", title, 112, RED_SOFT)
	_label_variation(theme, "DimLabel", null, SMALL_SIZE, TEXT_DIM)
	_label_variation(theme, "HudLabel", bold, BASE_SIZE, TEXT_BRIGHT)


func _label_variation(theme: Theme, name: String, font: Font, size: int, color: Color) -> void:
	theme.set_type_variation(name, "Label")
	if font != null:
		theme.set_font("font", name, font)
	theme.set_font_size("font_size", name, size)
	theme.set_color("font_color", name, color)


func _buttons(theme: Theme, medium: Font) -> void:
	_button_styles(theme, "Button", BUTTON, BUTTON_HOVER, BUTTON_PRESSED, PANEL_EDGE, TEXT, TEXT_BRIGHT, medium)
	theme.set_stylebox("disabled", "Button", _box(Color("17140f"), Color("2d261a"), 2))
	theme.set_color("font_disabled_color", "Button", TEXT_OFF)
	# The main action of a screen: warmer, with a gold edge.
	theme.set_type_variation("PrimaryButton", "Button")
	_button_styles(theme, "PrimaryButton", Color("3b2814"), Color("4a3319"), Color("2a1c0e"), GOLD_DEEP, TEXT_BRIGHT, Color.WHITE, medium)
	# A choice that cannot be taken yet: dim and flat, but it keeps the focus (the player reads what it waits for).
	theme.set_type_variation("UnavailableButton", "Button")
	_button_styles(theme, "UnavailableButton", Color("17140f"), Color("1d1912"), Color("17140f"), Color("2d261a"), TEXT_OFF, TEXT_DIM, medium)
	# A row of the setup screen: a left and a right arrow around the value.
	theme.set_type_variation("SelectorButton", "Button")
	_button_styles(theme, "SelectorButton", BUTTON, BUTTON_HOVER, BUTTON_PRESSED, PANEL_EDGE, TEXT, TEXT_BRIGHT, medium)
	theme.set_stylebox("focus", "Button", _focus())
	for variation: String in ["PrimaryButton", "UnavailableButton", "SelectorButton"]:
		theme.set_stylebox("focus", variation, _focus())


func _button_styles(theme: Theme, type: String, normal: Color, hover: Color, pressed: Color, edge: Color, text: Color, text_hover: Color, font: Font) -> void:
	theme.set_stylebox("normal", type, _box(normal, edge, 2))
	theme.set_stylebox("hover", type, _box(hover, edge.lightened(0.25), 2))
	theme.set_stylebox("pressed", type, _box(pressed, GOLD, 2))
	theme.set_stylebox("hover_pressed", type, _box(pressed, GOLD, 2))
	theme.set_color("font_color", type, text)
	theme.set_color("font_hover_color", type, text_hover)
	theme.set_color("font_pressed_color", type, text_hover)
	theme.set_color("font_hover_pressed_color", type, text_hover)
	theme.set_color("font_focus_color", type, text_hover)
	theme.set_font("font", type, font)
	theme.set_font_size("font_size", type, BASE_SIZE)
	theme.set_constant("h_separation", type, 14)


## The focus frame: a gold line (4 px) drawn outside the button, on a transparent ground. No other state has it.
func _focus() -> StyleBoxFlat:
	var box := _box(Color.TRANSPARENT, GOLD, 4, 6)
	box.expand_margin_left = 4
	box.expand_margin_right = 4
	box.expand_margin_top = 4
	box.expand_margin_bottom = 4
	box.draw_center = false
	return box


func _panels(theme: Theme) -> void:
	theme.set_stylebox("panel", "PanelContainer", _box(PANEL, PANEL_EDGE, 2, 8, Vector2(32, 26)))
	theme.set_stylebox("panel", "Panel", _box(PANEL, PANEL_EDGE, 2, 8))
	theme.set_type_variation("MenuPanel", "PanelContainer")
	theme.set_stylebox("panel", "MenuPanel", _box(PANEL, PANEL_EDGE, 2, 8, Vector2(32, 26)))
	theme.set_type_variation("HudPanel", "PanelContainer")
	theme.set_stylebox("panel", "HudPanel", _box(Color(0.05, 0.04, 0.035, 0.55), Color(0.33, 0.27, 0.17, 0.7), 1, 6, Vector2(16, 10)))
	theme.set_type_variation("ScrimPanel", "Panel")
	theme.set_stylebox("panel", "ScrimPanel", _box(Color(0.03, 0.025, 0.02, 0.8), Color.TRANSPARENT, 0, 0))


func _bars(theme: Theme) -> void:
	theme.set_stylebox("background", "ProgressBar", _box(Color("0b0907"), PANEL_EDGE, 1, 3, Vector2.ZERO))
	theme.set_stylebox("fill", "ProgressBar", _box(GOLD, Color.TRANSPARENT, 0, 3, Vector2.ZERO))
	theme.set_font_size("font_size", "ProgressBar", SMALL_SIZE)
	theme.set_type_variation("HealthBar", "ProgressBar")
	theme.set_stylebox("fill", "HealthBar", _box(RED, Color.TRANSPARENT, 0, 3, Vector2.ZERO))
	theme.set_type_variation("StaminaBar", "ProgressBar")
	theme.set_stylebox("fill", "StaminaBar", _box(Color("c9a43c"), Color.TRANSPARENT, 0, 3, Vector2.ZERO))
	theme.set_type_variation("LoadingBar", "ProgressBar")
	theme.set_stylebox("fill", "LoadingBar", _box(GOLD, Color.TRANSPARENT, 0, 3, Vector2.ZERO))


func _misc(theme: Theme) -> void:
	theme.set_stylebox("separator", "HSeparator", _box(PANEL_EDGE, Color.TRANSPARENT, 0, 0, Vector2.ZERO))
	theme.set_constant("separation", "HSeparator", 18)
	theme.set_constant("separation", "VBoxContainer", 14)
	theme.set_constant("separation", "HBoxContainer", 16)
	theme.set_constant("h_separation", "GridContainer", 36)
	theme.set_constant("v_separation", "GridContainer", 12)
