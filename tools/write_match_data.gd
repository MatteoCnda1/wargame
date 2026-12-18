extends SceneTree
## Writes the shipped match data (game/data/match/): the modes, the maps, the army templates and the difficulties
## the menus list, and the catalog that holds them (docs/TECH.md 5.14). It is how the files were made; once they
## exist they are edited by hand like any other `.tres`, and running this again overwrites them.
##   godot --headless --path . --script res://tools/write_match_data.gd

const ROOT: String = "res://game/data/match"
const ARMOR_DIR: String = "res://game/data/combat/"
const SWORD := 0
const BOW := 1
const CROSSBOW := 2


func _initialize() -> void:
	for dir: String in ["", "/modes", "/maps", "/armies", "/difficulties", "/end_rules"]:
		DirAccess.make_dir_recursive_absolute(ROOT + dir)
	var catalog := MatchCatalog.new()
	catalog.modes = _modes()
	catalog.maps = _maps()
	catalog.army_templates = _armies()
	catalog.difficulties = _difficulties()
	catalog.end_rules = _end_rules()
	catalog.formation = FormationData.new()
	_save(catalog.formation, ROOT + "/formation.tres")
	catalog.army_names = PackedStringArray(["Bleus", "Rouges", "Verts", "Jaunes", "Blancs"])
	catalog.default_difficulty_id = &"normal"
	catalog.tips = _tips()
	catalog.debug_scenes = PackedStringArray([
		"Bac à sable (rendu, physique, effets)", "res://tests/sandbox/sandbox.tscn",
		"Duel de test sur sol plat", "res://tests/duel/duel_greybox.tscn",
		"Carte battle_01 (vue libre)", "res://tests/map_view/battle_01_view.tscn",
		"Vue tactique sur battle_01", "res://tests/duel/tactical_view_demo.tscn",
	])
	_save(catalog, ROOT + "/match_catalog.tres")
	print("match data written under ", ROOT)
	quit(0)


func _save(resource: Resource, path: String) -> void:
	var error := ResourceSaver.save(resource, path)
	if error != OK:
		push_error("cannot write %s (error %d)" % [path, error])
		quit(1)
		return
	resource.take_over_path(path)


func _ids(values: Array[String]) -> Array[StringName]:
	var result: Array[StringName] = []
	for value: String in values:
		result.append(StringName(value))
	return result


# --- Modes ----------------------------------------------------------------------------------------------------

func _modes() -> Array[ModeData]:
	var battle := ModeData.new()
	battle.id = &"battle"
	battle.display_name = "Bataille rangée"
	battle.description = "Deux armées s'affrontent jusqu'à ce qu'il n'en reste qu'une. Vous êtes le capitaine de la vôtre : vous vous battez au milieu de vos soldats, et si vous tombez, vous reprenez l'un d'eux."
	battle.available = true
	battle.min_armies = 2
	battle.max_armies = 2
	battle.player_template_ids = _ids(["balanced", "archers", "heavy"])
	battle.enemy_template_ids = _ids(["balanced", "archers", "heavy"])
	battle.army_sizes = PackedInt32Array([6, 12, 25, 50, 75])
	battle.default_army_size = 25
	battle.map_ids = _ids(["battle_01", "training_ground", "generated"])
	battle.durations_seconds = PackedInt32Array([0, 600, 1200, 1800])
	battle.default_duration_seconds = 0
	battle.end_rule_ids = _ids(["survivors", "charge_exhaustion"])
	var training := ModeData.new()
	training.id = &"training_duel"
	training.display_name = "Entraînement"
	training.description = "Un duel contre un adversaire de votre choix, ou contre un mannequin immobile, sur un sol plat. Pour apprendre les coups, la garde, l'arc et l'arbalète."
	training.available = true
	training.min_armies = 2
	training.max_armies = 2
	training.player_template_ids = _ids(["solo_sword", "solo_bow", "solo_crossbow"])
	training.enemy_template_ids = _ids(["dummy", "solo_sword_gambeson", "solo_sword_mail", "solo_sword_plate", "solo_bow", "solo_crossbow"])
	training.army_sizes = PackedInt32Array([1])
	training.default_army_size = 1
	training.map_ids = _ids(["training_ground"])
	training.durations_seconds = PackedInt32Array([0, 180, 300])
	training.default_duration_seconds = 0
	training.takeover_on_death = false
	var all: Array[ModeData] = [battle, training,
		_coming("arena", "Arène", "Un duel 1 contre 1 dans l'arène d'environ 80 × 50 m, deux manches gagnantes.", "Attend la carte de l'arène (lot « arena »)."),
		_coming("hunger_games", "Hunger Games", "Trois à cinq escouades sur 2 × 2 km : zone qui se resserre, butin, sponsors. Le dernier en vie gagne.", "Attend le générateur de cartes, les escouades, l'IA des soldats et les coffres de sponsors."),
		_coming("tournament", "Tournoi", "Un tableau à élimination qui enchaîne duels, mêlées par équipes et batailles.", "Attend l'arène et la bataille (lot « tournament »)."),
		_coming("siege", "Siège", "Faire tomber le roi adverse : assaut d'un château ou duel de deux cités fortifiées.", "Attend les fortifications, les engins et l'IA de siège (phase 8b)."),
	]
	for mode: ModeData in all:
		_save(mode, "%s/modes/%s.tres" % [ROOT, mode.id])
	return all


func _coming(id: String, title: String, text: String, why: String) -> ModeData:
	var mode := ModeData.new()
	mode.id = StringName(id)
	mode.display_name = title
	mode.description = text
	mode.available = false
	mode.coming_soon = why
	return mode


# --- Maps -----------------------------------------------------------------------------------------------------

func _maps() -> Array[MapData]:
	var valley := MapData.new()
	valley.id = &"battle_01"
	valley.display_name = "Vallée du gué"
	valley.description = "La carte de 1 × 1 km : plaine centrale, rivière et gué, collines, forêts et grottes. Les armées se font face au centre de la plaine."
	valley.available = true
	valley.scene_path = "res://maps/battle_01/battle_01.tscn"
	valley.field_centre = Vector2(-20.0, 80.0)
	valley.axis_degrees = 0.0
	valley.start_distance = 44.0
	valley.spacing = Vector2(2.0, 2.2)
	var plain := MapData.new()
	plain.id = &"training_ground"
	plain.display_name = "Plaine d'essai"
	plain.description = "Un grand sol plat, sans relief ni arbres : rien ne gêne le regard, et la carte se charge d'un coup. Pour s'entraîner et pour les petites parties."
	plain.available = true
	plain.scene_path = "res://maps/training_ground/training_ground.tscn"
	plain.field_centre = Vector2.ZERO
	plain.start_distance = 36.0
	plain.spacing = Vector2(2.0, 2.2)
	plain.flat_ground_y = 0.0
	var generated := MapData.new()
	generated.id = &"generated"
	generated.display_name = "Carte générée"
	generated.description = "Un relief, une rivière et des forêts tirés de la graine de la partie : la même graine redonne la même carte."
	generated.available = false
	generated.coming_soon = "Attend le générateur de cartes (lot « map-generator »)."
	generated.generated = true
	generated.flat_ground_y = NAN
	for map: MapData in [valley, plain, generated]:
		_save(map, "%s/maps/%s.tres" % [ROOT, map.id])
	return [valley, plain, generated]


# --- Armies ---------------------------------------------------------------------------------------------------

func _role(id: String, title: String, weight: int, slot: int, armor_file: String, controller: String = "ai") -> ArmyRole:
	var role := ArmyRole.new()
	role.id = StringName(id)
	role.display_name = title
	role.weight = weight
	role.weapon_slot = slot
	if armor_file != "":
		role.armor = load(ARMOR_DIR + armor_file) as ArmorData
	role.controller_kind = controller
	return role


func _template(id: String, title: String, text: String, roles: Array[ArmyRole], commander: ArmyRole) -> ArmyTemplate:
	var template := ArmyTemplate.new()
	template.id = StringName(id)
	template.display_name = title
	template.description = text
	template.roles = roles
	template.commander = commander
	_save(template, "%s/armies/%s.tres" % [ROOT, id])
	return template


func _armies() -> Array[ArmyTemplate]:
	var captain := _role("captain", "Capitaine", 1, SWORD, "mail.tres")
	var heavy_captain := _role("captain", "Capitaine", 1, SWORD, "plate_partial.tres")
	var swordsman := _role("swordsman", "Épéiste", 5, SWORD, "gambeson.tres")
	var archer := _role("archer", "Archer", 2, BOW, "gambeson.tres")
	var crossbowman := _role("crossbowman", "Arbalétrier", 1, CROSSBOW, "gambeson.tres")
	var balanced := _template("balanced", "Armée équilibrée", "Surtout des épéistes au gambison, quelques archers et un arbalétrier pour dix. Le choix par défaut.",
		[swordsman, archer, crossbowman] as Array[ArmyRole], captain)
	var archers := _template("archers", "Compagnie d'archers", "Beaucoup d'archers et d'arbalétriers : ils usent l'ennemi de loin, mais fuient mal la mêlée.",
		[_role("archer", "Archer", 6, BOW, "gambeson.tres"), _role("crossbowman", "Arbalétrier", 2, CROSSBOW, "gambeson.tres"), _role("swordsman", "Épéiste", 2, SWORD, "gambeson.tres")] as Array[ArmyRole], captain)
	var infantry := _template("heavy", "Infanterie lourde", "Des épéistes en plates et en mailles : très protégés, plus lents et plus vite fatigués. Un arbalétrier pour dix.",
		[_role("plate", "Homme d'armes", 6, SWORD, "plate_partial.tres"), _role("mail", "Épéiste en mailles", 3, SWORD, "mail.tres"), _role("crossbowman", "Arbalétrier", 1, CROSSBOW, "gambeson.tres")] as Array[ArmyRole], heavy_captain)
	var list: Array[ArmyTemplate] = [balanced, archers, infantry]
	list.append(_solo("solo_sword", "Épéiste", "Épée et écu, gambison.", "Épéiste", SWORD, "gambeson.tres"))
	list.append(_solo("solo_bow", "Archer", "Arc long, gambison.", "Archer", BOW, "gambeson.tres"))
	list.append(_solo("solo_crossbow", "Arbalétrier", "Arbalète, gambison.", "Arbalétrier", CROSSBOW, "gambeson.tres"))
	list.append(_solo("solo_sword_gambeson", "Épéiste en gambison", "Peu protégé : il tombe vite, mais frappe comme les autres.", "Épéiste", SWORD, "gambeson.tres"))
	list.append(_solo("solo_sword_mail", "Épéiste en mailles", "Résiste bien au tranchant.", "Épéiste", SWORD, "mail.tres"))
	list.append(_solo("solo_sword_plate", "Épéiste en plates", "Très protégé, sauf contre l'estoc.", "Épéiste", SWORD, "plate_full.tres"))
	list.append(_solo("dummy", "Mannequin d'entraînement", "Il ne bouge pas et ne se défend pas : pour essayer les coups.", "Mannequin", SWORD, "", "dummy"))
	return list


func _solo(id: String, title: String, text: String, role_title: String, slot: int, armor_file: String, controller: String = "ai") -> ArmyTemplate:
	var roles: Array[ArmyRole] = []
	return _template(id, title, text, roles, _role("lone_" + id, role_title, 1, slot, armor_file, controller))


# --- End of time ----------------------------------------------------------------------------------------------

func _end_rules() -> Array[EndRuleData]:
	var survivors := EndRuleData.new()
	survivors.id = &"survivors"
	survivors.display_name = "Survivants"
	survivors.description = "Quand le temps est écoulé, l'armée qui a le plus de soldats debout gagne ; à égalité, c'est un match nul."
	survivors.available = true
	var charge := EndRuleData.new()
	charge.id = &"charge_exhaustion"
	charge.display_name = "Charge et épuisement"
	charge.description = "Quand le temps est écoulé, les deux armées chargent et l'endurance ne revient plus : le combat se termine par l'épuisement."
	charge.coming_soon = "Attend le lot « sudden-death »."
	var all: Array[EndRuleData] = [survivors, charge]
	for rule: EndRuleData in all:
		_save(rule, "%s/end_rules/%s.tres" % [ROOT, rule.id])
	return all


# --- Difficulties ---------------------------------------------------------------------------------------------

func _difficulties() -> Array[DifficultyData]:
	var result: Array[DifficultyData] = []
	var names := {"easy": "Facile", "normal": "Normale", "hard": "Difficile"}
	var notes := {
		"easy": "Les soldats réagissent lentement, parent peu et tirent large.",
		"normal": "Des soldats qui parent, esquivent et tirent correctement.",
		"hard": "Des soldats qui lisent vos coups, parent bien et tirent juste.",
	}
	for key: String in ["easy", "normal", "hard"]:
		var data := DifficultyData.new()
		data.id = StringName(key)
		data.display_name = names[key]
		data.description = notes[key]
		data.duel_ai = load("res://game/data/ai/duel_ai_%s.tres" % key) as DuelAIDifficulty
		data.ranged_ai = load("res://game/data/ai/ranged_ai_%s.tres" % key) as RangedAIDifficulty
		_save(data, "%s/difficulties/%s.tres" % [ROOT, key])
		result.append(data)
	return result


func _tips() -> PackedStringArray:
	return PackedStringArray([
		"Un bouclier levé arrête les flèches ; baissé, il ne protège plus la tête.",
		"Maintenir l'attaque prépare un coup lourd : plus dur à parer, mais plus lent.",
		"Courir, esquiver et parer usent l'endurance. À zéro, vous êtes à découvert.",
		"À l'arc, viser avec le bouton de garde divise le tremblement par trois.",
		"Tenir la corde tendue fatigue : lâchez avant que l'endurance ne s'épuise.",
		"Si votre soldat tombe, vous reprenez l'un de ceux qui vous restent.",
		"La vue tactique (Tab, ou Affichage à la manette) montre le champ de bataille d'en haut.",
		"Les flèches plantées dans le sol ou dans un mort se ramassent avec la touche d'interaction.",
		"Frapper un allié coûte de la Faveur du public.",
		"Une armure lourde protège mieux, mais ralentit et fatigue plus vite.",
	])
