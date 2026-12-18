class_name UiKit
extends RefCounted
## The pictures and the colours of the interface kit of the developer (assets/ui/, imported by tools/import_ui_kit.py), and the one place
## that knows where they are. Two sizes exist: `1x/` for the pieces cut in nine slices (their margins are in pixels of the 1920 x 1080
## reference of `MenuSettings`) and `2x/` for the pieces drawn at a fixed size, shown at half their pixels so that they stay sharp
## on a 4K screen. The colours are those of assets/ui/palette.json.

const ROOT: String = "res://assets/ui/"

## Margins of the nine slices, in pixels of the 1x pictures (assets/ui/nine_slice_margins.json).
const PANEL_MENU_MARGIN: int = 64
const PANEL_HUD_MARGIN: int = 24
const BUTTON_MARGIN_X: int = 40
const BUTTON_MARGIN_Y: int = 30
const BAR_MARGIN: int = 24
## The part of a bar picture a fill may use, in pixels of the 512 x 32 picture of the HUD bars and the 1024 x 32 loading bar.
const BAR_USEFUL: Vector2i = Vector2i(22, 490)
const LOADING_USEFUL: Vector2i = Vector2i(40, 984)
const MESSAGE_MARGIN_X: int = 24
const MESSAGE_MARGIN_Y: int = 16

static var _palette: Dictionary = {}


## A picture cut in nine slices (1x folder).
static func nine(folder: String, picture: String) -> Texture2D:
	return load("%s1x/%s/%s.png" % [ROOT, folder, picture]) as Texture2D


## A picture drawn at a fixed size (2x folder): its size on screen is `fixed_size`.
static func fixed(folder: String, picture: String) -> Texture2D:
	return load("%s2x/%s/%s.png" % [ROOT, folder, picture]) as Texture2D


static func fixed_size(texture: Texture2D) -> Vector2:
	return texture.get_size() * 0.5


## The shield of each army by `army_id`, in the order of the colours of the soldiers (`ArmyPalette`: blue, red, green, yellow, then white,
## for which the kit has no shield: its fifth is purple).
const CRESTS: Array[String] = ["blue", "red", "green", "yellow", "purple"]


## The shield of an army (the next armies start again).
static func crest(army_id: int) -> Texture2D:
	return fixed("crests", CRESTS[posmod(army_id, CRESTS.size())])


## The medallion of the Favor tiers (0 = none lit, 8 = all).
static func favor_tier(tier: int) -> Texture2D:
	return fixed("hud", "favor_tier_%d" % clampi(tier, 0, 8))


## A colour of the palette (`palette.json`): "texte", "accent", "victoire", "defaite", "focus", ... or a material under "materiaux".
static func color(key: String) -> Color:
	if _palette.is_empty():
		var file := FileAccess.open(ROOT + "palette.json", FileAccess.READ)
		_palette = JSON.parse_string(file.get_as_text()) as Dictionary if file != null else {}
	if _palette.has(key):
		return Color(str(_palette[key]))
	var materials := _palette.get("materiaux", {}) as Dictionary
	if materials.has(key):
		return Color(str(materials[key]))
	push_error("UiKit: no colour '%s' in the palette" % key)
	return Color.MAGENTA


## A TextureRect that shows a 2x picture at its half size.
static func picture(texture: Texture2D, scale: float = 1.0) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS # the 2x pictures are imported with mipmaps
	rect.custom_minimum_size = fixed_size(texture) * scale
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect
