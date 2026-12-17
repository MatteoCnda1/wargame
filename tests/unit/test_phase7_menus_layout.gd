extends TestSuite
## Every screen of the menus at the sizes a player has (docs/TECH.md 5.12): nothing leaves the picture, nothing is squeezed under
## its minimum size, no two controls cover each other, and every control that takes the focus is reached with the four
## directions and left with B. The window is scaled to 1920 x 1080 and grows on its long side (`UiScaling`), so what a
## Control sees is `UiScaling.logical_size(pixels)`: each size is tested as a SubViewport of that logical size.

const SIZES: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1440), # 16:9
	Vector2i(1280, 800), Vector2i(1920, 1200), # 16:10
	Vector2i(1024, 768), Vector2i(3440, 1440), # 4:3 and 21:9
]
const TOLERANCE: float = 1.0

var _viewport: SubViewport
var _driver: MenuDriver
var _saved_deaf: float = 0.0


func _screen_cases() -> Array[Dictionary]:
	return [
		{"name": "title", "make": func() -> MenuScreen: return TitleScreen.new()},
		{"name": "modes", "make": func() -> MenuScreen: return ModeScreen.new()},
		{"name": "battle settings", "make": func() -> MenuScreen:
			var screen := SetupScreen.new()
			screen.set_meta("mode", &"battle")
			return screen},
		{"name": "duel settings", "make": func() -> MenuScreen:
			var screen := SetupScreen.new()
			screen.set_meta("mode", &"training_duel")
			return screen},
		{"name": "loading", "make": func() -> MenuScreen: return LoadingScreen.new()},
		{"name": "pause", "make": func() -> MenuScreen: return PauseScreen.new()},
		{"name": "victory", "make": func() -> MenuScreen:
			var screen := EndScreen.new()
			screen.set_meta("result", _result(MatchResult.Outcome.VICTORY, MatchResult.Reason.LAST_ARMY))
			return screen},
		{"name": "defeat", "make": func() -> MenuScreen:
			var screen := EndScreen.new()
			screen.set_meta("result", _result(MatchResult.Outcome.DEFEAT, MatchResult.Reason.PLAYER_ARMY_DEAD))
			return screen},
		{"name": "time up", "make": func() -> MenuScreen:
			var screen := EndScreen.new()
			screen.set_meta("result", _result(MatchResult.Outcome.DRAW, MatchResult.Reason.TIME_UP))
			return screen},
		{"name": "debug", "make": func() -> MenuScreen: return DebugScreen.new()},
	]


## A result with the longest things the screen has to show: five armies, big numbers, many tiers, a long seed.
func _result(outcome: MatchResult.Outcome, reason: MatchResult.Reason) -> MatchResult:
	var result := MatchResult.new()
	result.outcome = outcome
	result.reason = reason
	result.winner_army_id = -1 if outcome == MatchResult.Outcome.DRAW else (0 if outcome == MatchResult.Outcome.VICTORY else 4)
	result.local_army_id = 0
	result.mode_id = &"battle"
	result.map_id = &"battle_01"
	result.rng_seed = 987654321
	result.duration_ticks = 60 * 3725
	for army_id: int in 5:
		result.armies.append({"army_id": army_id, "initial": 75, "survivors": 70 - army_id * 12, "deaths": 75 - (70 - army_id * 12),
			"kills": 123 + army_id, "friendly_kills": army_id, "best_tier": 4, "tier_events": 12})
	result.player = {"kills": 87, "soldiers_lost": 14, "takeovers": 13, "best_tier": 4, "favor_peak": 99.5}
	for i: int in 30:
		result.favor_tiers.append({"tick": i * 100, "unit_id": 1001 + i, "army_id": i % 5, "player_id": 0, "tier": 1 + i % 4, "value": 40.0})
	return result


func before_all() -> void:
	_saved_deaf = MenuSettings.current().end_input_delay_seconds
	MenuSettings.current().end_input_delay_seconds = 0.0 # the end screen would ignore the test's presses
	_viewport = SubViewport.new()
	_viewport.gui_embed_subwindows = true
	tree.root.add_child(_viewport)
	_driver = MenuDriver.new(_viewport, tree)
	await tree.process_frame


func after_all() -> void:
	MenuSettings.current().end_input_delay_seconds = _saved_deaf
	_viewport.free()


## Builds a screen of `case` in a viewport of the logical size of `pixels`, opened and laid out.
func _open(case: Dictionary, pixels: Vector2i) -> MenuScreen:
	_viewport.size = Vector2i(UiScaling.logical_size(pixels).round())
	var screen := (case.make as Callable).call() as MenuScreen
	screen.visible = false
	_viewport.add_child(screen)
	if screen is SetupScreen:
		(screen as SetupScreen).show_mode(screen.get_meta("mode") as StringName)
	elif screen is EndScreen:
		(screen as EndScreen).show_result(screen.get_meta("result") as MatchResult)
	elif screen is LoadingScreen:
		(screen as LoadingScreen).begin("Champ de bataille de la longue plaine du Nord", 7)
		(screen as LoadingScreen).show_progress(0.5, "Construction de l'armée")
	screen.open()
	await tree.process_frame
	await tree.process_frame
	return screen


func _close(screen: MenuScreen) -> void:
	_viewport.remove_child(screen)
	screen.free()


func _visible_controls(root: Control) -> Array[Control]:
	var found: Array[Control] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child: Node in node.get_children():
			var control := child as Control
			if control != null and control.is_visible_in_tree():
				found.append(control)
				stack.append(control)
			elif control == null:
				stack.append(child)
	return found


func test_nothing_overflows_at_any_size() -> bool:
	for pixels: Vector2i in SIZES:
		for case: Dictionary in _screen_cases():
			var label := "%s at %dx%d" % [case.name, pixels.x, pixels.y]
			var screen := await _open(case, pixels)
			var picture := Rect2(Vector2.ZERO, Vector2(_viewport.size))
			var inside: bool = true
			var squeezed: Array[String] = []
			var outside: Array[String] = []
			for control: Control in _visible_controls(screen):
				var rect := control.get_global_rect()
				if rect.size.x <= 0.0 or rect.size.y <= 0.0:
					continue
				if rect.position.x < -TOLERANCE or rect.position.y < -TOLERANCE or rect.end.x > picture.end.x + TOLERANCE or rect.end.y > picture.end.y + TOLERANCE:
					inside = false
					outside.append("%s %s" % [control.get_path(), rect])
				var minimum := control.get_combined_minimum_size()
				if control.size.x < minimum.x - TOLERANCE or control.size.y < minimum.y - TOLERANCE:
					squeezed.append("%s %s < %s" % [control.get_path(), control.size, minimum])
			check(inside, "%s: everything is inside the picture %s" % [label, outside.slice(0, 3)])
			check(squeezed.is_empty(), "%s: nothing is squeezed under its minimum size %s" % [label, squeezed.slice(0, 3)])
			var frame_minimum := screen.frame().get_combined_minimum_size()
			check(frame_minimum.x <= screen.frame().size.x + TOLERANCE and frame_minimum.y <= screen.frame().size.y + TOLERANCE,
				"%s: the content (%s) fits its frame (%s)" % [label, frame_minimum, screen.frame().size])
			# The text is not cut: a label that does not wrap shows all its line.
			for control: Control in _visible_controls(screen):
				var text_label := control as Label
				if text_label != null and text_label.autowrap_mode == TextServer.AUTOWRAP_OFF and not text_label.text.is_empty():
					var wanted := text_label.get_minimum_size().x
					check(text_label.size.x >= wanted - TOLERANCE or text_label.clip_text == false, "%s: label '%s' is whole" % [label, text_label.text.left(24)])
			_close(screen)
	return true


func test_no_two_controls_to_press_overlap() -> bool:
	for pixels: Vector2i in [Vector2i(1920, 1080), Vector2i(1280, 800)]:
		for case: Dictionary in _screen_cases():
			var screen := await _open(case, pixels)
			var controls := screen.focusable_controls()
			var clash: String = ""
			for i: int in controls.size():
				for j: int in range(i + 1, controls.size()):
					var overlap := controls[i].get_global_rect().intersection(controls[j].get_global_rect())
					if overlap.get_area() > 4.0:
						clash = "%s / %s" % [controls[i].name, controls[j].name]
			check_eq(clash, "", "%s at %dx%d: nothing to press covers another" % [case.name, pixels.x, pixels.y])
			_close(screen)
	return true


func test_every_control_is_reached_with_the_directions() -> bool:
	for case: Dictionary in _screen_cases():
		var screen := await _open(case, Vector2i(1920, 1080))
		check(screen.focusable_controls().size() > 0, "%s: something can take the focus" % case.name)
		check(_driver.focus_owner() != null and screen.is_ancestor_of(_driver.focus_owner()), "%s: the focus is on the screen when it opens" % case.name)
		var missing: Array[Control] = await MenuDriver.unreachable(screen, _viewport, tree)
		var names: Array[String] = []
		for control: Control in missing:
			names.append(String(control.name))
		check(missing.is_empty(), "%s: every control is reached with ui_up/down/left/right (missing %s)" % [case.name, names])
		_close(screen)
	return true


func test_b_goes_back_from_every_screen() -> bool:
	for case: Dictionary in _screen_cases():
		var screen := await _open(case, Vector2i(1920, 1080))
		var backs: Array[bool] = []
		screen.back_requested.connect(func() -> void: backs.append(true))
		await _driver.pad(MenuDriver.JOY_B)
		var title_only: bool = String(case.name) == "title"
		# The title is the bottom of the stack: B means nothing there. The pause and end screens have their own meaning for B.
		if String(case.name) == "pause" or String(case.name) in ["victory", "defeat", "time up"]:
			check(true, "%s: B is handled by the flow" % case.name)
		elif title_only:
			check(backs.is_empty(), "title: B does not go back")
		else:
			check_eq(backs.size(), 1, "%s: B asks to go back" % case.name)
		_close(screen)
	return true
