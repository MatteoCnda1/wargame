extends SceneTree
## Writes the one Theme of the interface (game/ui/theme/game_theme.tres) from the kit of the developer (assets/ui/, docs/TECH.md 5.14):
## its colours (palette.json), its two fonts (Texturina for titles and buttons, EB Garamond for texts and figures, SIL OFL, see
## assets/LICENSES.md) and the pictures cut in nine slices for the buttons, panels, bars and messages. Run it again after changing
## a margin or a size here; the result is the file the game loads.
##   godot --headless --path . --script res://tools/build_ui_theme.gd
## The look follows the kit: blackened iron, oxblood leather, patinated brass, and an ember glow for what has the focus (a player with
## a gamepad must always see where he is: no other state has it).

const OUT: String = "res://game/ui/theme/game_theme.tres"
const FONT_TITLE: String = "res://assets/fonts/Texturina-Bold.ttf"
const FONT_TEXT: String = "res://assets/fonts/EBGaramond-Regular.ttf"
const FONT_MEDIUM: String = "res://assets/fonts/EBGaramond-Medium.ttf"
const FONT_SEMIBOLD: String = "res://assets/fonts/EBGaramond-SemiBold.ttf"
const FONT_BOLD: String = "res://assets/fonts/EBGaramond-Bold.ttf"

const BASE_SIZE: int = 32
const SMALL_SIZE: int = 28
## The buttons are in capitals, with letters spaced by 0.14 em (kit, notes of integration).
const BUTTON_SIZE: int = 30
const BUTTON_SPACING: float = 0.14

var _text: Color
var _dim: Color
var _accent: Color
var _focus: Color
var _off: Color
var _victory: Color
var _defeat: Color
var _ground: Color
var _panel: Color


func _initialize() -> void:
	_text = UiKit.color("texte")
	_dim = UiKit.color("texte_grise")
	_accent = UiKit.color("accent")
	_focus = UiKit.color("focus")
	_off = UiKit.color("texte_indisponible")
	_victory = UiKit.color("victoire")
	_defeat = UiKit.color("defaite")
	_ground = UiKit.color("fond")
	_panel = UiKit.color("panneau")
	var theme := Theme.new()
	theme.default_font = load(FONT_TEXT) as Font
	theme.default_font_size = BASE_SIZE
	_labels(theme)
	_buttons(theme)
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


## Texturina with the letters spaced by `spacing` em of `size`.
func _title_font(size: int, spacing: float) -> FontVariation:
	var variation := FontVariation.new()
	variation.base_font = load(FONT_TITLE) as Font
	variation.spacing_glyph = int(round(spacing * size))
	return variation


func _labels(theme: Theme) -> void:
	theme.set_color("font_color", "Label", _text)
	theme.set_font_size("font_size", "Label", BASE_SIZE)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.6))
	theme.set_constant("shadow_offset_x", "Label", 1)
	theme.set_constant("shadow_offset_y", "Label", 2)
	theme.set_color("default_color", "RichTextLabel", _text)
	theme.set_font_size("normal_font_size", "RichTextLabel", BASE_SIZE)
	theme.set_font("bold_font", "RichTextLabel", load(FONT_BOLD) as Font)
	_label_variation(theme, "TitleLabel", _title_font(84, 0.06), 84, _accent)
	_label_variation(theme, "HeadingLabel", _title_font(46, 0.05), 46, _accent)
	_label_variation(theme, "VictoryLabel", _title_font(96, 0.06), 96, _victory)
	_label_variation(theme, "DefeatLabel", _title_font(96, 0.06), 96, _defeat)
	_label_variation(theme, "DimLabel", null, SMALL_SIZE, _dim)
	_label_variation(theme, "HudLabel", load(FONT_SEMIBOLD) as Font, BASE_SIZE, _text)
	# The reminder of the keys at the foot of the HUD: the parchment of the texts, outlined (it is read over grass).
	_label_variation(theme, "HintLabel", null, 28, _text)
	theme.set_color("font_outline_color", "HintLabel", Color(_ground, 0.9))
	theme.set_constant("outline_size", "HintLabel", 6)
	# The text of the HUD is read over the battle: a dark outline keeps it legible on grass, sky and steel.
	theme.set_color("font_outline_color", "HudLabel", Color(_ground, 0.9))
	theme.set_constant("outline_size", "HudLabel", 5)


func _label_variation(theme: Theme, variation: String, font: Font, size: int, color: Color) -> void:
	theme.set_type_variation(variation, "Label")
	if font != null:
		theme.set_font("font", variation, font)
	theme.set_font_size("font_size", variation, size)
	theme.set_color("font_color", variation, color)


## A picture cut in nine slices as a style box. `margins` are the slices (left, top, right, bottom) in pixels of the 1x picture, `content`
## the room kept free inside (what the control may not draw over).
func _nine(folder: String, picture: String, margins: Vector4, content: Vector4) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = UiKit.nine(folder, picture)
	box.texture_margin_left = margins.x
	box.texture_margin_top = margins.y
	box.texture_margin_right = margins.z
	box.texture_margin_bottom = margins.w
	box.content_margin_left = content.x
	box.content_margin_top = content.y
	box.content_margin_right = content.z
	box.content_margin_bottom = content.w
	return box


func _plate(folder: String, picture: String) -> StyleBoxTexture:
	var m := Vector4(UiKit.BUTTON_MARGIN_X, UiKit.BUTTON_MARGIN_Y, UiKit.BUTTON_MARGIN_X, UiKit.BUTTON_MARGIN_Y)
	return _nine(folder, picture, m, Vector4(54, 12, 54, 14))


func _buttons(theme: Theme) -> void:
	var button_font := _title_font(BUTTON_SIZE, BUTTON_SPACING)
	var value_font := load(FONT_SEMIBOLD) as Font
	# The ordinary button: blackened iron. Hover is the same as the focus (the mouse over a button gives it the focus).
	_button_type(theme, "Button", _plates("button"), button_font, BUTTON_SIZE, _text, UiKit.color("braise_claire"), _off)
	# The main action of a screen: oxblood leather with a brass edge.
	theme.set_type_variation("PrimaryButton", "Button")
	_button_type(theme, "PrimaryButton", _plates("button_primary"), button_font, BUTTON_SIZE, Color("f6eedb"), Color("fff3d6"), _off)
	# A choice that cannot be taken yet: dim and flat, but it keeps the focus (the player reads what it waits for).
	theme.set_type_variation("UnavailableButton", "Button")
	var dim := _plates("button")
	for state: String in ["normal", "pressed", "disabled"]:
		dim[state] = "button_unavailable"
	_button_type(theme, "UnavailableButton", dim, button_font, BUTTON_SIZE, _off, Color("b4b6ba"), _off)
	# A row of the setup screen: the value in the same plate, in the text font, mixed case; the arrows are drawn by the selector. The
	# row that offers something not made yet (a rule, a map) is dim like the unavailable buttons.
	theme.set_type_variation("SelectorButton", "Button")
	_button_type(theme, "SelectorButton", _plates("button"), value_font, BASE_SIZE, _text, UiKit.color("braise_claire"), _off)
	theme.set_type_variation("UnavailableSelector", "Button")
	_button_type(theme, "UnavailableSelector", dim, value_font, BASE_SIZE, _off, Color("b4b6ba"), _off)
	for type: String in ["SelectorButton", "UnavailableSelector"]:
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			var box := theme.get_stylebox(state, type) as StyleBoxTexture
			box.content_margin_left = 92
			box.content_margin_right = 92
			box.content_margin_top = 12
			box.content_margin_bottom = 14


func _plates(family: String) -> Dictionary:
	return {
		"normal": family + "_normal", "hover": family + "_focus", "pressed": family + "_pressed", "hover_pressed": family + "_pressed",
		"focus": family + "_focus", "disabled": family + "_unavailable",
	}


func _button_type(theme: Theme, type: String, pictures: Dictionary, font: Font, size: int, color: Color, color_focus: Color, color_off: Color) -> void:
	for state: String in pictures:
		theme.set_stylebox(state, type, _plate("frames", str(pictures[state])))
	theme.set_color("font_color", type, color)
	theme.set_color("font_hover_color", type, color_focus)
	theme.set_color("font_focus_color", type, color_focus)
	theme.set_color("font_pressed_color", type, color_focus)
	theme.set_color("font_hover_pressed_color", type, color_focus)
	theme.set_color("font_disabled_color", type, color_off)
	theme.set_color("font_outline_color", type, Color(0, 0, 0, 0.6))
	theme.set_constant("outline_size", type, 0)
	theme.set_font("font", type, font)
	theme.set_font_size("font_size", type, size)
	theme.set_constant("h_separation", type, 14)


func _panels(theme: Theme) -> void:
	var big := UiKit.PANEL_MENU_MARGIN
	var menu := _nine("frames", "panel_menu", Vector4(big, big, big, big), Vector4(52, 44, 52, 44))
	theme.set_stylebox("panel", "PanelContainer", menu)
	theme.set_type_variation("MenuPanel", "PanelContainer")
	theme.set_stylebox("panel", "MenuPanel", menu)
	var small := UiKit.PANEL_HUD_MARGIN
	theme.set_type_variation("HudPanel", "PanelContainer")
	theme.set_stylebox("panel", "HudPanel", _nine("frames", "panel_hud", Vector4(small, small, small, small), Vector4(22, 12, 22, 12)))
	# The message of the HUD sits on its own picture.
	theme.set_type_variation("MessagePanel", "PanelContainer")
	theme.set_stylebox("panel", "MessagePanel", _nine("hud", "message_back", Vector4(UiKit.MESSAGE_MARGIN_X, UiKit.MESSAGE_MARGIN_Y, UiKit.MESSAGE_MARGIN_X, UiKit.MESSAGE_MARGIN_Y), Vector4(40, 14, 40, 14)))
	var scrim := StyleBoxFlat.new()
	scrim.bg_color = Color(_ground, 0.8)
	theme.set_type_variation("ScrimPanel", "Panel")
	theme.set_stylebox("panel", "ScrimPanel", scrim)
	var flat := StyleBoxFlat.new()
	flat.bg_color = _panel
	theme.set_stylebox("panel", "Panel", flat)


## A bar: the bed (nine slices stretched in width), the fill cropped to the part of the picture that may be lit, the frame over them.
func _bars(theme: Theme) -> void:
	_bar_type(theme, "HealthBar", "bar_health", "bar_health_low", "bar_frame", "bar_frame_low")
	_bar_type(theme, "StaminaBar", "bar_stamina", "", "bar_frame", "")
	theme.set_type_variation("LoadingBar", "ProgressBar")
	var back := _nine("frames", "loading_back", Vector4(40, 0, 40, 0), Vector4(UiKit.LOADING_USEFUL.x, 0, 1024 - UiKit.LOADING_USEFUL.y, 0))
	theme.set_stylebox("background", "LoadingBar", back)
	theme.set_stylebox("fill", "LoadingBar", _fill("frames", "loading_fill", UiKit.LOADING_USEFUL, 1024))
	theme.set_font_size("font_size", "ProgressBar", SMALL_SIZE)


func _bar_type(theme: Theme, type: String, fill: String, fill_low: String, frame: String, frame_low: String) -> void:
	theme.set_type_variation(type, "ProgressBar")
	var margin := UiKit.BAR_MARGIN
	var useful := UiKit.BAR_USEFUL
	theme.set_stylebox("background", type, _nine("hud", "bar_back", Vector4(margin, 0, margin, 0), Vector4(useful.x, 0, 512 - useful.y, 0)))
	theme.set_stylebox("fill", type, _fill("hud", fill, useful, 512))
	if fill_low != "":
		theme.set_stylebox("fill_low", type, _fill("hud", fill_low, useful, 512))
	var frame_box := _nine("hud", frame, Vector4(margin, 0, margin, 0), Vector4.ZERO)
	theme.set_stylebox("frame", type, frame_box)
	if frame_low != "":
		theme.set_stylebox("frame_low", type, _nine("hud", frame_low, Vector4(margin, 0, margin, 0), Vector4.ZERO))


## The fill: only the useful part of the picture, stretched to the length that is lit (the ends of the picture are empty frame room).
func _fill(folder: String, picture: String, useful: Vector2i, full_width: int) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = UiKit.nine(folder, picture)
	box.region_rect = Rect2(useful.x, 0, useful.y - useful.x, box.texture.get_height())
	return box


func _misc(theme: Theme) -> void:
	var rule := StyleBoxTexture.new()
	rule.texture = UiKit.nine("frames", "rule")
	rule.content_margin_top = 8
	rule.content_margin_bottom = 8
	theme.set_stylebox("separator", "HSeparator", rule)
	theme.set_constant("separation", "HSeparator", 24)
	theme.set_constant("separation", "VBoxContainer", 14)
	theme.set_constant("separation", "HBoxContainer", 16)
	theme.set_constant("h_separation", "GridContainer", 36)
	theme.set_constant("v_separation", "GridContainer", 12)
