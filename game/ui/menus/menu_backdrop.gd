class_name MenuBackdrop
extends Control
## The picture behind the menus: a render of the game itself (assets/ui/backdrops/, made by tests/ui/backdrop_render.gd) under the
## developer's veil (the kit's `veil_*`, a soft darkening that keeps the text readable), one per kind of screen: the title, the other menus,
## the loading. A kind with no picture yet shows the plain dark ground of the palette under its veil.

enum Kind { TITLE, MENUS, LOADING }

const DIR: String = "res://assets/ui/backdrops/"
const NAMES: Array[String] = ["title", "menus", "loading"]
const VEILS: Array[String] = ["veil_title", "veil_menus", "veil_loading"]

var kind: Kind = Kind.TITLE
var _picture: TextureRect
var _veil: TextureRect


func _init() -> void:
	name = "Backdrop"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP # no click goes through to what is behind the menus
	var base := ColorRect.new()
	base.color = UiKit.color("fond")
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)
	_picture = _full_rect_texture(TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	add_child(_picture)
	_veil = _full_rect_texture(TextureRect.STRETCH_SCALE)
	add_child(_veil)
	show_kind(Kind.TITLE)


func show_kind(new_kind: Kind) -> void:
	kind = new_kind
	var path: String = "%s%s.jpg" % [DIR, NAMES[kind]]
	_picture.texture = load(path) as Texture2D if ResourceLoader.exists(path) else null
	_veil.texture = UiKit.nine("screens", VEILS[kind])


func has_picture() -> bool:
	return _picture.texture != null


func _full_rect_texture(stretch: TextureRect.StretchMode) -> TextureRect:
	var rect := TextureRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = stretch
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect
