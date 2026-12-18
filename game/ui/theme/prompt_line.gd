class_name PromptLine
extends HBoxContainer
## One line of prompts, "[icon] [icon] choose   ·   [icon] confirm": icons of keys and buttons followed by what they do. The line follows the
## last device the player used (`InputDevices`, the keyboard and the mouse or the gamepad) and is rebuilt when it changes. Presentation only.
##
## A prompt is a Dictionary: `keyboard` and `gamepad` (the icon names to show for each device, see PromptIcons) and `text`. A prompt with no
## icons for the device is left out. Build one with `prompt()`.

const GAP: int = 8 # between an icon and its text
const SEPARATION: int = 28 # between two prompts

var _prompts: Array[Dictionary] = []
var _device: int = InputDeviceService.Device.KEYBOARD_MOUSE
var _label_variation: StringName = GameTheme.DIM_LABEL
var _icon_side: float = PromptIcons.ICON_SIDE
var _devices: InputDeviceService


static func prompt(keyboard: PackedStringArray, gamepad: PackedStringArray, text: String) -> Dictionary:
	return {"keyboard": keyboard, "gamepad": gamepad, "text": text}


## `label_variation`: the theme variation of the texts; `icon_side`: the size of the icons in the interface's pixels.
func setup(prompts: Array[Dictionary], label_variation: StringName = GameTheme.DIM_LABEL, icon_side: float = PromptIcons.ICON_SIDE) -> void:
	_prompts = prompts
	_label_variation = label_variation
	_icon_side = icon_side
	_rebuild()


func _init() -> void:
	theme = GameTheme.current()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", SEPARATION)
	alignment = BoxContainer.ALIGNMENT_CENTER


## Joins the service each time the line enters the tree (a line taken out and put back, or moved, keeps following), and takes the device in use.
func _enter_tree() -> void:
	_devices = get_tree().root.get_node_or_null("InputDevices") as InputDeviceService
	if _devices == null:
		return
	if not _devices.device_changed.is_connected(_on_device_changed):
		_devices.device_changed.connect(_on_device_changed)
	if _devices.last_device != _device:
		_device = _devices.last_device
		_rebuild()


func _ready() -> void:
	_rebuild()


func _exit_tree() -> void:
	if _devices != null and is_instance_valid(_devices) and _devices.device_changed.is_connected(_on_device_changed):
		_devices.device_changed.disconnect(_on_device_changed)


func _on_device_changed(device: int) -> void:
	show_device(device)


## Shows the prompts of a device (tests, and the device service).
func show_device(device: int) -> void:
	if device == _device:
		return
	_device = device
	_rebuild()


func device() -> int:
	return _device


## The icon names on the line now, in order, with the texts between brackets: ["keyboard/arrows", "mouse/move", "[choisir]", ...]. What the tests read.
func describe() -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in _entries():
		for icon_name: String in entry["icons"]:
			out.append(icon_name)
		out.append("[%s]" % entry["text"])
	return out


## The same line as a plain text ("Échap : retour"), for what reads the screen without seeing it.
func plain_text() -> String:
	var parts := PackedStringArray()
	for entry: Dictionary in _entries():
		parts.append(String(entry["text"]))
	return "   ·   ".join(parts)


func _entries() -> Array[Dictionary]:
	var key := "gamepad" if _device == InputDeviceService.Device.GAMEPAD else "keyboard"
	var out: Array[Dictionary] = []
	for entry: Dictionary in _prompts:
		var icons: PackedStringArray = entry[key]
		if not icons.is_empty():
			out.append({"icons": icons, "text": entry["text"]})
	return out


func _rebuild() -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	for entry: Dictionary in _entries():
		var one := HBoxContainer.new()
		one.mouse_filter = Control.MOUSE_FILTER_IGNORE
		one.add_theme_constant_override("separation", GAP)
		for icon_name: String in entry["icons"]:
			var texture := PromptIcons.icon(icon_name)
			if texture == null:
				continue
			var rect := TextureRect.new()
			rect.texture = texture
			rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			rect.custom_minimum_size = Vector2(_icon_side, _icon_side)
			rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			one.add_child(rect)
		var label := Label.new()
		label.theme_type_variation = _label_variation
		label.text = entry["text"]
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		one.add_child(label)
		add_child(one)
