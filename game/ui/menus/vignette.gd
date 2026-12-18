class_name Vignette
extends Control
## A picture of a place or a mode in the frame of the kit, its name written at the bottom left (the kit leaves the name to the code). The
## pictures are renders of the game (assets/ui/backdrops/vignettes/<id>.jpg); a mode or a map with none shows the dark ground and says
## so in its caption.

const DIR: String = "res://assets/ui/backdrops/vignettes/"
## The shape of the picture (the kit's frame is 1024 x 576).
const ASPECT: float = 16.0 / 9.0

var _picture: TextureRect
var _shade: TextureRect
var _caption: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ground := ColorRect.new()
	ground.color = UiKit.color("panneau")
	ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ground)
	_picture = _layer(TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	add_child(_picture)
	_shade = _layer(TextureRect.STRETCH_SCALE)
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0, 0, 0, 0))
	gradient.set_color(1, Color(UiKit.color("fond"), 0.85))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2(0, 0.55)
	texture.fill_to = Vector2(0, 1)
	texture.width = 4
	texture.height = 64
	_shade.texture = texture
	add_child(_shade)
	var frame := _layer(TextureRect.STRETCH_SCALE)
	frame.texture = UiKit.fixed("screens", "vignette_frame")
	add_child(frame)
	_caption = Label.new()
	_caption.theme = GameTheme.current()
	_caption.theme_type_variation = GameTheme.HUD_LABEL
	_caption.anchor_top = 1.0
	_caption.anchor_bottom = 1.0
	_caption.offset_left = 30.0
	_caption.offset_top = -72.0
	_caption.offset_bottom = -26.0
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_caption)


## A vignette `width` pixels wide (of the 1920 x 1080 reference), 16:9.
static func make(width: float) -> Vignette:
	var vignette := Vignette.new()
	vignette.custom_minimum_size = Vector2(width, width / ASPECT)
	return vignette


## Shows the picture called `picture_id` (null when there is none) and `caption`.
func show_place(picture_id: StringName, caption: String) -> void:
	var path: String = "%s%s.jpg" % [DIR, picture_id]
	_picture.texture = load(path) as Texture2D if picture_id != &"" and ResourceLoader.exists(path) else null
	_caption.text = caption


func has_picture() -> bool:
	return _picture.texture != null


func _layer(stretch: TextureRect.StretchMode) -> TextureRect:
	var rect := TextureRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = stretch
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return rect
