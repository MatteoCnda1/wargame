extends DemoStage
## The Favor of the crowd, live: a hero and one ally (duel AIs, army 0) face waves of enemies in different gear (army 1),
## each wave made of fresh fighters. The debug overlay lists the hero's Favor, tier, dishonour and latest gains and
## losses (reason, value); every change is also printed ("FAVOR ..."). If the hero falls it stands again after a pause,
## with its Favor.
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/favor_demo.tscn <dir> 1500 30

const ARMOR_NONE := ""
const GAMBESON := "res://game/data/combat/gambeson.tres"
const MAIL := "res://game/data/combat/mail.tres"
const PLATE_PARTIAL := "res://game/data/combat/plate_partial.tres"
const PLATE_FULL := "res://game/data/combat/plate_full.tres"
## Each wave: the armour of every enemy of it.
const WAVES: Array[Array] = [
	[ARMOR_NONE], [GAMBESON, ARMOR_NONE], [MAIL], [PLATE_PARTIAL, GAMBESON], [PLATE_FULL],
	[ARMOR_NONE, GAMBESON, MAIL], [PLATE_PARTIAL], [GAMBESON, GAMBESON], [PLATE_FULL, MAIL, ARMOR_NONE],
]
const WAVE_DISTANCE: float = 13.0
const WAVE_PAUSE_TICKS: int = 90
const HERO_HEALTH: float = 260.0
const RESPAWN_TICKS: int = 150

@export var difficulty_hero: String = "hard"
@export var difficulty_enemies: String = "normal"
@export var rng_seed: int = 5
@export var overlay_font_size: int = 22

var hero: Unit
var ally: Unit
var overlay: DebugOverlay
var _enemies: Array[Unit] = []
var _wave: int = 0
var _next_id: int = 100
var _pause: int = 0
var _hero_dead_ticks: int = 0
var _angle: float = 0.6
var _dice := RandomNumberGenerator.new()


func _ready() -> void:
	super._ready()
	_dice.seed = rng_seed
	hero = _fighter(1, 0, Vector3(0.0, 0.0, 3.0), 0.0, difficulty_hero, HERO_HEALTH, GAMBESON)
	ally = _fighter(2, 0, Vector3(2.2, 0.0, 3.5), 0.0, difficulty_enemies, 100.0, MAIL)
	hero.favor_changed.connect(_on_favor_changed)
	hero.favor_tier_reached.connect(_on_tier_reached)
	overlay = DebugOverlay.new()
	overlay.show_controls_hint = false
	overlay.font_size = overlay_font_size
	add_child(overlay)
	overlay.watch_favor(hero)
	# The caption goes to the bottom of the screen: the overlay (top left, several lines) would cover it.
	_caption.position = Vector2(24.0, get_viewport().get_visible_rect().size.y - 70.0)
	caption("Favor of the crowd: wave 1")
	_spawn_wave()


func _fighter(id: int, army: int, at: Vector3, yaw: float, difficulty: String, health: float, armor_path: String) -> Unit:
	var controller := DuelAIController.new()
	controller.difficulty = load("res://game/data/ai/duel_ai_%s.tres" % difficulty) as DuelAIDifficulty
	controller.rng_seed = rng_seed * 1000 + id
	var unit := spawn(at, yaw, id, army, controller, health)
	unit.equipment.armor = load(armor_path) as ArmorData if armor_path != "" else null
	return unit


func _spawn_wave() -> void:
	_enemies.clear()
	var armors: Array = WAVES[_wave % WAVES.size()]
	var base_angle := _dice.randf_range(-0.6, 0.6)
	for i: int in armors.size():
		var angle := base_angle + (float(i) - float(armors.size() - 1) * 0.5) * 0.55
		var at := hero.global_position + Vector3(sin(angle), 0.0, -cos(angle)) * WAVE_DISTANCE
		at.y = 0.0
		_next_id += 1
		_enemies.append(_fighter(_next_id, 1, at, yaw_towards(at, hero.global_position), difficulty_enemies, 100.0, armors[i]))
	print("Wave %d: %d enemies" % [_wave + 1, armors.size()])


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if hero.is_dead:
		_hero_dead_ticks += 1
		if _hero_dead_ticks >= RESPAWN_TICKS:
			_hero_dead_ticks = 0
			hero.respawn(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 3.0)))
	if ally.is_dead and _hero_dead_ticks == 0 and tick() % 300 == 0:
		ally.respawn(Transform3D(Basis.IDENTITY, Vector3(2.2, 0.0, 3.5)))
	if _enemies.is_empty():
		return
	if _enemies.all(func(unit: Unit) -> bool: return unit.is_dead):
		_pause += 1
		if _pause >= WAVE_PAUSE_TICKS:
			_pause = 0
			for unit: Unit in _enemies:
				if unit.is_settled or unit.is_dead:
					unit.queue_free()
			_wave += 1
			caption("Favor of the crowd: wave %d" % (_wave + 1))
			_spawn_wave()


func _process(delta: float) -> void:
	_angle += 0.05 * delta
	var middle := hero.global_position + Vector3(0.0, 1.1, -2.5)
	look_camera(middle + Vector3(sin(_angle) * 8.0, 4.2, cos(_angle) * 8.0), middle)


func _on_favor_changed(value: float, delta: float, reason: int) -> void:
	print("FAVOR tick %d  %s %+.2f -> %.2f" % [CombatResolver.tick, UnitFavor.reason_name(reason), delta, value])


func _on_tier_reached(tier: int, value: float) -> void:
	print("FAVOR tick %d  TIER %d reached at %.2f" % [CombatResolver.tick, tier, value])
	caption("Tier %d reached! (Favor %.0f)" % [tier, value])
