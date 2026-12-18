extends TestSuite
## The interface kit of the developer (assets/ui/, docs/TECH.md 5.13): every picture the code names is there, the nine slices of the theme
## match the margins of the kit, the reticle has no mark of the drop of the arrow (GDD 14: no aim help), the shields follow the colours of
## the armies, and the bars of the HUD turn to their low picture.


func test_every_picture_the_code_names_exists() -> bool:
	var wanted: Array = []
	for picture: String in ["button_normal", "button_focus", "button_pressed", "button_unavailable", "button_primary_normal", "button_primary_focus",
			"button_primary_pressed", "button_primary_unavailable", "loading_back", "loading_fill", "rule", "panel_menu", "panel_hud"]:
		wanted.append(["frames", picture, true])
	for picture: String in ["arrow_left_normal", "arrow_left_focus", "arrow_right_normal", "arrow_right_focus"]:
		wanted.append(["frames", picture, false])
	for picture: String in ["bar_frame", "bar_frame_low", "bar_back", "bar_health", "bar_health_low", "bar_stamina", "message_back"]:
		wanted.append(["hud", picture, true])
	for picture: String in ["favor", "time", "reticle", "reticle_blocked", "bind_force", "bind_hold", "bind_disengage", "bind_break"]:
		wanted.append(["hud", picture, false])
	for tier: int in 9:
		wanted.append(["hud", "favor_tier_%d" % tier, false])
	for picture: String in ["banner_victory", "banner_defeat", "banner_draw", "survivors", "deaths", "killed", "kills", "favor", "duration"]:
		wanted.append(["end", picture, false])
	for picture: String in ["logo_large", "logo_small"]:
		wanted.append(["identity", picture, false])
	for picture: String in UiKit.CRESTS:
		wanted.append(["crests", picture, false])
	for picture: String in ["veil_title", "veil_menus", "veil_loading"]:
		wanted.append(["screens", picture, true])
	wanted.append(["screens", "vignette_frame", false])
	wanted.append(["misc", "cursor", true])
	wanted.append(["misc", "game_icon", true])
	for entry: Array in wanted:
		var texture: Texture2D = UiKit.nine(entry[0], entry[1]) if bool(entry[2]) else UiKit.fixed(entry[0], entry[1])
		check(texture != null, "%s/%s is in the game" % [entry[0], entry[1]])
	return true


func test_the_theme_follows_the_kit() -> bool:
	var theme := GameTheme.current()
	check(theme != null, "the theme loads")
	var margins := JSON.parse_string(FileAccess.get_file_as_string(UiKit.ROOT + "nine_slice_margins.json")) as Dictionary
	var button := theme.get_stylebox("normal", "Button") as StyleBoxTexture
	var kit_button := margins["cadres/bouton_normal.png"] as Array
	check(button != null and button.texture_margin_left == float(kit_button[0]) and button.texture_margin_top == float(kit_button[1]), "the buttons are cut where the kit says (%s)" % [kit_button])
	var panel := theme.get_stylebox("panel", "MenuPanel") as StyleBoxTexture
	check(panel != null and panel.texture_margin_left == float((margins["cadres/panneau_menu_256.png"] as Array)[0]), "the menu panel too")
	var hud := theme.get_stylebox("panel", "HudPanel") as StyleBoxTexture
	check(hud != null and hud.texture_margin_left == float((margins["cadres/panneau_hud_128.png"] as Array)[0]), "and the HUD panel")
	check(UiKit.BUTTON_MARGIN_X == int((margins["cadres/bouton_normal.png"] as Array)[0]) and UiKit.BAR_MARGIN == int((margins["hud/barre_cadre.png"] as Array)[0]), "the constants of UiKit are the kit's")
	for variation: StringName in [GameTheme.PRIMARY_BUTTON, GameTheme.UNAVAILABLE_BUTTON, GameTheme.SELECTOR_BUTTON, GameTheme.UNAVAILABLE_SELECTOR]:
		check(theme.has_stylebox("focus", variation) and theme.has_stylebox("normal", variation), "'%s' has its plates" % variation)
	for variation: StringName in [GameTheme.TITLE_LABEL, GameTheme.HEADING_LABEL, GameTheme.DIM_LABEL, GameTheme.HUD_LABEL, GameTheme.HINT_LABEL]:
		check(theme.has_font("font", variation) or variation == GameTheme.DIM_LABEL or variation == GameTheme.HINT_LABEL, "'%s' has a font" % variation)
	var title := theme.get_font("font", "Button") as FontVariation
	check(title != null and (title.base_font.resource_path.ends_with("Texturina-Bold.ttf")), "the buttons are in Texturina")
	check(theme.default_font.resource_path.ends_with("EBGaramond-Regular.ttf"), "the text is in EB Garamond")
	check(theme.get_color("font_disabled_color", "Button") == UiKit.color("texte_indisponible"), "an unavailable text has the grey of the palette")
	check(theme.get_color("font_color", "Label") == UiKit.color("texte"), "the text colour is the palette's")
	return true


## The developer's decision (17/12/2026): no mark of the drop of the arrow under the centre of the reticle.
func test_the_reticle_has_no_drop_marks() -> bool:
	var image := UiKit.fixed("hud", "reticle").get_image()
	check_eq(image.get_size(), Vector2i(256, 256), "the picture is the 2x of the kit")
	var below: int = 0
	var around: int = 0
	for y: int in image.get_height():
		for x: int in image.get_width():
			if image.get_pixel(x, y).a > 0.02:
				if y > 150:
					below += 1
				elif y >= 40:
					around += 1
	check_eq(below, 0, "nothing is drawn under the centre")
	check(around > 600, "the arms and the dot are still there (%d pixels)" % around)
	var blocked := UiKit.fixed("hud", "reticle_blocked").get_image()
	check(blocked.get_size() == image.get_size(), "the blocked reticle has the same size")
	return true


func test_a_shield_for_each_army_by_the_colour_of_its_soldiers() -> bool:
	var palette := load("res://game/data/visual/army_palette.tres") as ArmyPalette
	for army_id: int in 4: # the fifth army has white soldiers, the kit's fifth shield is purple (noted in TECH)
		var shield_hue := _dominant_hue(UiKit.crest(army_id).get_image())
		var soldiers_hue: float = palette.color_for(army_id).h
		var gap: float = absf(shield_hue - soldiers_hue)
		gap = minf(gap, 1.0 - gap)
		check(gap < 0.15, "army %d: its shield is of the colour of its soldiers (hue gap %.2f)" % [army_id, gap])
	check_eq(UiKit.crest(5), UiKit.crest(0), "the shields start again after the fifth")
	return true


## The hue most of the shield has, each pixel weighted by how coloured and bright it is (white stars and black chevrons count for nothing).
func _dominant_hue(image: Image) -> float:
	var x_sum: float = 0.0
	var y_sum: float = 0.0
	for y: int in range(0, image.get_height(), 3):
		for x: int in range(0, image.get_width(), 3):
			var pixel := image.get_pixel(x, y)
			var weight: float = pixel.a * pixel.s * pixel.v
			x_sum += cos(pixel.h * TAU) * weight
			y_sum += sin(pixel.h * TAU) * weight
	return fposmod(atan2(y_sum, x_sum) / TAU, 1.0)


func test_the_bars_of_the_hud_turn_low_and_the_fill_follows_the_value() -> bool:
	var holder := Control.new()
	holder.theme = GameTheme.current()
	tree.root.add_child(holder)
	var bar := KitBar.new()
	bar.theme_type_variation = GameTheme.HEALTH_BAR
	bar.low_ratio = 0.3
	bar.custom_minimum_size = MatchHud.BAR_SIZE
	bar.max_value = 100.0
	holder.add_child(bar)
	await tree.process_frame
	bar.value = 100.0
	check(not bar.is_low(), "a full bar is normal")
	check(not bar.has_theme_stylebox_override(&"fill"), "with the normal fill")
	bar.value = 20.0
	check(bar.is_low(), "under 30 % it is low")
	var low_fill := bar.get_theme_stylebox(&"fill") as StyleBoxTexture
	check(low_fill != null and low_fill.texture.resource_path.ends_with("bar_health_low.png"), "with the red fill of the kit")
	bar.value = 80.0
	check(not bar.is_low() and not bar.has_theme_stylebox_override(&"fill"), "and back to normal when it recovers")
	var stamina := KitBar.new()
	stamina.theme_type_variation = GameTheme.STAMINA_BAR
	stamina.max_value = 100.0
	holder.add_child(stamina)
	stamina.value = 5.0
	check(not stamina.is_low(), "a bar with no low picture (stamina) never turns")
	# The frame panel over the bar: the kit's riveted frame on the bars of the HUD, nothing on the loading bar (which has none). A Panel with no style of
	# its own draws the flat default one over the whole bar: the bed and the fill of the loading screen were hidden by it.
	check(bar.get_child(0).get_theme_stylebox(&"panel") is StyleBoxTexture, "the bars of the HUD have the frame of the kit")
	var loading := KitBar.new()
	loading.theme_type_variation = GameTheme.LOADING_BAR
	loading.max_value = 1.0
	loading.custom_minimum_size = Vector2(0, 32)
	holder.add_child(loading)
	loading.value = 0.5
	await tree.process_frame
	check(loading.get_child(0).get_theme_stylebox(&"panel") is StyleBoxEmpty, "the loading bar has no frame over it: its bed and fill show")
	check((loading.get_theme_stylebox(&"fill") as StyleBoxTexture).texture.resource_path.ends_with("loading_fill.png"), "with the fill of the kit")
	holder.free()
	return true


func test_the_game_has_its_name_and_the_old_user_folder() -> bool:
	check_eq(str(ProjectSettings.get_setting("application/config/name")), "Castle Reconquest", "the game is called Castle Reconquest")
	check(OS.get_user_data_dir().ends_with("app_userdata/Wargame"), "and the preferences are still in the folder of before the rename (%s)" % OS.get_user_data_dir())
	check_eq(str(ProjectSettings.get_setting("application/config/icon")), "res://assets/ui/1x/misc/game_icon.png", "with the kit's icon")
	return true
