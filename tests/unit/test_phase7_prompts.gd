extends TestSuite
## The key and button prompts and the cursor of the interface (docs/TECH.md 5.14, GDD 14): every icon the game shows is there in both sizes and
## tinted to the kit, a line of prompts follows the last device used, the menus and the HUD show them instead of key names written in words, and the
## cursor of the kit has its active point on the tip and grows with the window.

var _flow: GameFlow
var _own_devices: InputDeviceService


func after_all() -> void:
	if _flow != null and is_instance_valid(_flow):
		tree.paused = false
		tree.root.remove_child(_flow)
		_flow.free()
		await tree.process_frame
	_flow = null
	var shared := tree.root.get_node_or_null("InputDevices") as InputDeviceService
	if shared != null:
		shared.clock_msec_override = -1
		shared.last_device = InputDeviceService.Device.KEYBOARD_MOUSE
	if _own_devices != null and is_instance_valid(_own_devices):
		tree.root.remove_child(_own_devices)
		_own_devices.free()
		_own_devices = null


func _devices() -> InputDeviceService:
	var existing := tree.root.get_node_or_null("InputDevices") as InputDeviceService
	if existing != null:
		return existing
	_own_devices = InputDeviceService.new()
	_own_devices.name = "InputDevices"
	tree.root.add_child(_own_devices)
	return _own_devices


func test_every_icon_exists_in_both_sizes_and_is_tinted_to_the_kit() -> bool:
	check_eq(PromptIcons.all_names().size(), 12, "twelve icons: six for the keyboard and the mouse, six for the pad")
	var parchment := Color(UiKit.color("texte"))
	for icon_name: String in PromptIcons.all_names():
		var big := PromptIcons.icon(icon_name)
		check(big != null, "%s is in the game (2x)" % icon_name)
		var small := load("res://assets/ui/prompts/1x/%s.png" % icon_name) as Texture2D
		check(small != null, "%s is in the game (1x)" % icon_name)
		if big == null or small == null:
			continue
		check_eq(big.get_width(), small.get_width() * 2, "%s: the 2x file is twice the 1x file" % icon_name)
		var image := big.get_image()
		if image.is_compressed():
			image.decompress()
		var brightest: float = 0.0
		var opaque: int = 0
		var ember: int = 0
		for y: int in image.get_height():
			for x: int in image.get_width():
				var pixel := image.get_pixel(x, y)
				if pixel.a < 0.9:
					continue
				opaque += 1
				brightest = maxf(brightest, maxf(pixel.r, maxf(pixel.g, pixel.b)))
				if pixel.r > pixel.g + 0.2 and pixel.r > pixel.b + 0.2:
					ember += 1
		check(opaque > 500, "%s has a shape" % icon_name)
		check(brightest <= maxf(parchment.r, maxf(parchment.g, parchment.b)) + 0.03, "%s is not the white of the original: it is the parchment of the kit" % icon_name)
		if icon_name == "mouse/left":
			check(ember > 20, "the left button of the mouse is an ember, not a red")
		else:
			check_eq(ember, 0, "%s has no red" % icon_name)
	check(PromptIcons.icon("keyboard/nope") == null, "an icon that is not there is refused with a null")
	return true


func test_a_line_follows_the_last_device() -> bool:
	var devices := _devices()
	devices.last_device = InputDeviceService.Device.KEYBOARD_MOUSE
	var line := PromptLine.new()
	line.setup([
		PromptLine.prompt(["keyboard/arrows", "mouse/move"], ["gamepad/dpad", "gamepad/stick_left"], "choisir"),
		PromptLine.prompt(["keyboard/escape"], ["gamepad/b"], "retour"),
		PromptLine.prompt(["keyboard/tab"], [], "clavier seulement"),
	])
	tree.root.add_child(line)
	await tree.process_frame
	check_eq(line.describe(), PackedStringArray(["keyboard/arrows", "mouse/move", "[choisir]", "keyboard/escape", "[retour]", "keyboard/tab", "[clavier seulement]"]), "the keyboard and the mouse")
	_note(devices, _pad_button())
	await tree.process_frame
	check_eq(line.device(), InputDeviceService.Device.GAMEPAD, "a pad button switches the line to the pad")
	check_eq(line.describe(), PackedStringArray(["gamepad/dpad", "gamepad/stick_left", "[choisir]", "gamepad/b", "[retour]"]), "the pad's icons, and no prompt the pad has no icon for")
	check_eq(line.plain_text(), "choisir   ·   retour", "the same line as text")
	check_eq(_texture_rects(line), 3, "three icons are on the screen")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_DOWN
	_note(devices, key)
	await tree.process_frame
	check_eq(line.device(), InputDeviceService.Device.KEYBOARD_MOUSE, "a key switches it back")
	check_eq(_texture_rects(line), 4, "four icons are on the screen (the keyboard-only prompt is back)")
	# Taken out of the tree and put back (or moved), the line goes on following the device.
	tree.root.remove_child(line)
	_note(devices, _pad_button())
	tree.root.add_child(line)
	await tree.process_frame
	check_eq(line.device(), InputDeviceService.Device.GAMEPAD, "put back after a switch, it shows the pad at once")
	_note(devices, key)
	await tree.process_frame
	check_eq(line.device(), InputDeviceService.Device.KEYBOARD_MOUSE, "and follows the next switch")
	tree.root.remove_child(line)
	line.free()
	return true


## The service ignores a switch that follows another one too closely (a flicker); other suites leave its clock anywhere, so the test forgets
## the last switch each time.
func _note(devices: InputDeviceService, event: InputEvent) -> void:
	devices.clock_msec_override = 1000000
	devices._last_switch_msec = -1000000000
	devices.note_event(event)


func _pad_button() -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.pressed = true
	event.button_index = JOY_BUTTON_A
	return event


func _texture_rects(node: Node) -> int:
	var count: int = 0
	for child: Node in node.get_children():
		if child.is_queued_for_deletion():
			continue
		if child is TextureRect:
			count += 1
		count += _texture_rects(child)
	return count


func test_the_menus_and_the_hud_show_prompts() -> bool:
	var devices := _devices()
	devices.last_device = InputDeviceService.Device.KEYBOARD_MOUSE
	_flow = GameFlow.new()
	_flow.real_exit = false
	_flow.loading_min_override = 0.0
	tree.root.add_child(_flow)
	await tree.process_frame
	var footer := _flow._footer as PromptLine
	check(footer != null, "the footer of the menus is a line of prompts")
	check_eq(footer.describe(), PackedStringArray(["keyboard/arrows", "mouse/move", "[choisir]", "keyboard/enter", "mouse/left", "[valider]"]), "on the title screen: arrows and mouse, Enter and click, and no way back announced (Escape and B do nothing there)")
	_flow.title_screen.play_button.pressed.emit()
	await tree.process_frame
	await tree.process_frame
	check_eq(footer.describe(), PackedStringArray(["keyboard/arrows", "mouse/move", "[choisir]", "keyboard/enter", "mouse/left", "[valider]", "keyboard/escape", "[retour]"]), "on a menu: Escape goes back")
	_note(devices, _pad_button())
	await tree.process_frame
	check_eq(footer.describe(), PackedStringArray(["gamepad/dpad", "gamepad/stick_left", "[choisir]", "gamepad/a", "[valider]", "gamepad/b", "[retour]"]), "the pad's cross and stick, A and B")
	var loading := _flow._footer_prompts(GameFlow.State.LOADING)
	check_eq(loading.size(), 3, "the loading screen has three prompts")
	check_eq(loading[2]["text"], "annuler", "the last one cancels the reading (Escape and B do that there)")
	# The mode screen says what A does on a mode that can be played, and nothing of it on one that cannot.
	var modes := _flow.mode_screen
	modes.buttons[&"battle"].grab_focus()
	await tree.process_frame
	check(modes._accept_line.visible and not modes._status.visible, "a mode that can be played shows « [A] régler la partie »")
	check_eq(modes._accept_line.describe(), PackedStringArray(["gamepad/a", "[régler la partie]"]), "with the A button")
	for mode: ModeData in _flow.catalog.modes:
		if not mode.available:
			modes.buttons[mode.id].grab_focus()
			await tree.process_frame
			check(modes._status.visible and not modes._accept_line.visible, "a mode to come shows its text")
			break
	# The match: the hint of the HUD.
	var setup := MatchCatalog.current().default_setup(&"battle", 12)
	setup.map_id = &"training_ground"
	setup.local_player_id = 1
	setup.armies[0].player_id = 1
	for entry: ArmySetup in setup.armies:
		entry.size = 4
	_flow.execute(MatchCommand.start(1, setup))
	check(await wait_until(func() -> bool: return _flow.state == GameFlow.State.PLAYING, 30.0), "the match starts")
	var hint := _flow.session.hud._hint as PromptLine
	check_eq(hint.describe(), PackedStringArray(["gamepad/menu", "[pause]", "gamepad/view", "[vue tactique]"]), "the HUD shows the Menu and View buttons on the pad")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_TAB
	_note(devices, key)
	await tree.process_frame
	check_eq(hint.describe(), PackedStringArray(["keyboard/escape", "[pause]", "keyboard/tab", "[vue tactique]"]), "and Escape and Tab on the keyboard")
	check(not hint.plain_text().contains("Échap"), "no key written in words any more")
	return true


func test_the_cursor_of_the_kit() -> bool:
	var source := load(GameMouse.CURSOR_PATH) as Texture2D
	check(source != null and source.get_width() == 128, "the 2x cursor of the kit is in the game")
	var image := source.get_image()
	if image.is_compressed():
		image.decompress()
	# The arrow starts at its tip: the active point of the kit (4, 4 in 64 px) sits on a pixel of the arrow, and nothing of it is up and left of it.
	var tip := GameMouse.CURSOR_HOTSPOT_2X
	check(image.get_pixelv(Vector2i(tip) + Vector2i(4, 4)).a > 0.5, "the active point is on the arrow")
	var above: int = 0
	for y: int in int(tip.y) - 6:
		for x: int in image.get_width():
			above += 1 if image.get_pixel(x, y).a > 0.5 else 0
	check_eq(above, 0, "nothing of the arrow is above its tip")
	GameMouse.apply_cursor(1080.0)
	check_eq(GameMouse.cursor_side, 40, "40 px on a 1080 p window")
	check_eq(GameMouse.cursor_hotspot, Vector2i(3, 3), "the active point follows the size (2.5 px, rounded)")
	GameMouse.apply_cursor(2160.0)
	check_eq(GameMouse.cursor_side, 80, "80 px on a 4K window: it is drawn in screen pixels")
	check_eq(GameMouse.cursor_hotspot, Vector2i(5, 5), "the point with it")
	GameMouse.apply_cursor(360.0)
	check_eq(GameMouse.cursor_side, 30, "never under 30 px on a small window")
	GameMouse.apply_cursor(1080.0)
	GameMouse.clear_cursor()
	check_eq(GameMouse.cursor_side, 0, "the kit's cursor is given back (the scenes of the debug menu are not dressed by it)")
	return true
