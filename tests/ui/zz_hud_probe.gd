extends Node
func _ready() -> void:
	var flow := GameFlow.new()
	flow.real_exit = false
	add_child(flow)
	await get_tree().process_frame
	var setup := MatchCatalog.current().default_setup(&"battle", 4242)
	setup.map_id = &"battle_01"
	for e in setup.armies:
		e.size = 6
	flow.execute(MatchCommand.start(1, setup))
	while flow.state != GameFlow.State.PLAYING:
		await get_tree().process_frame
	for i in 60:
		await get_tree().process_frame
	var u: Unit = flow.session.local_unit
	var hud = flow.session.hud
	print("PROBE unit ", u.health.value, "/", u.health.max_value, " bar ", hud._health.value, "/", hud._health.max_value, " ratio ", hud._health.ratio, " theme var ", hud._health.theme_type_variation, " visible ", hud._health.is_visible_in_tree(), " theme ", hud._health.get_theme_stylebox("fill"))
	print("PROBE dead ", u.is_dead, " state ", u.combat.state, " pos ", u.global_position, " id ", u.unit_id, " army ", u.army_id, " alive ", flow.session.rules.alive_by_army(), " tick ", flow.session.rules.elapsed_ticks)
	for s in flow.session.soldiers:
		print("PROBE s ", s.unit_id, " hp ", s.health.value, " y ", s.global_position.y, " dead ", s.is_dead)
	get_viewport().get_texture().get_image().save_png("/tmp/claude-1000/probe/hud.png")
	get_tree().quit()
