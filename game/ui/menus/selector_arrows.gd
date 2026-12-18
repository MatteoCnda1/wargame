class_name SelectorArrows
extends RefCounted
## The two round arrows of the kit drawn at the ends of a selector row (the value in its plate between them). They are pictures that
## ignore the mouse: the row itself takes the clicks (left quarter = back, anywhere else = forward). They light up with the focus.

const SIZE: float = 52.0
const INSET: float = 22.0


static func attach(row: Button) -> void:
	var left := _arrow("arrow_left", false)
	var right := _arrow("arrow_right", true)
	row.add_child(left)
	row.add_child(right)
	var refresh := func() -> void:
		left.texture = UiKit.fixed("frames", "arrow_left_focus" if row.has_focus() else "arrow_left_normal")
		right.texture = UiKit.fixed("frames", "arrow_right_focus" if row.has_focus() else "arrow_right_normal")
	row.focus_entered.connect(refresh)
	row.focus_exited.connect(refresh)


static func _arrow(picture: String, at_right: bool) -> TextureRect:
	var arrow := TextureRect.new()
	arrow.texture = UiKit.fixed("frames", picture + "_normal")
	arrow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	arrow.stretch_mode = TextureRect.STRETCH_SCALE
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arrow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var side: float = 1.0 if at_right else 0.0
	arrow.anchor_left = side
	arrow.anchor_right = side
	arrow.anchor_top = 0.5
	arrow.anchor_bottom = 0.5
	var x: float = -INSET - SIZE if at_right else INSET
	arrow.offset_left = x
	arrow.offset_right = x + SIZE
	arrow.offset_top = -SIZE * 0.5
	arrow.offset_bottom = SIZE * 0.5
	return arrow
