class_name DuelGreybox
extends Node3D
## Greybox duel: the player (PlayerController) against an opponent on a flat floor.
## The opponent is the duel AI (DuelAIController) by default; F8 swaps it for the motionless
## training dummy and back, F9 cycles the AI difficulty (easy, normal, hard).
## Playable by hand in a normal window. With `demo` on, a ScriptedController plays the player
## and a second scripted unit fights back (see duel_demo.gd), for off-screen captures.

const ARMORS: Array[String] = [
	"", "res://game/data/combat/gambeson.tres", "res://game/data/combat/mail.tres",
	"res://game/data/combat/plate_partial.tres", "res://game/data/combat/plate_full.tres",
]
const RESPAWN_TICKS: int = 150
## Impacts closer than this to the camera are shown in the HUD, not as a world label.
const HUD_TEXT_DISTANCE: float = 2.5
## Minimum height (m) between two world damage labels that are alive close to each other.
const WORLD_TEXT_STACK: float = 0.22

const DIFFICULTIES: Array[String] = ["easy", "normal", "hard"]
## The first person guards F10 switches between: the upper edge of the shield just under the eyes, to
## look over the rim (default), or the shield up in front of the face.
const FIRST_PERSON_VIEWS: Array[String] = [
	"res://game/data/visual/first_person_view.tres",
	"res://game/data/visual/first_person_view_high.tres",
]

@export var demo: bool = false
## The opponent starts under AI control (F8 switches to the training dummy).
@export var opponent_ai: bool = true
## Fallen fighters (the player and the opponent) stand up again after RESPAWN_TICKS. Demos that
## manage their own rounds turn it off.
@export var auto_respawn: bool = true
@export_enum("easy", "normal", "hard") var ai_difficulty: int = 1
## Both fighters without a shield: the swords parry and bind each other (docs/TECH.md 5.11, `duel_swords_player.tscn`).
@export var sword_only: bool = false

@onready var player: Unit = $Player
@onready var dummy: Unit = $Dummy
@onready var rig: UnitCameraRig = $CameraRig

var _armor_index: int = 0
var _view_index: int = 0
var _dummy_dead_ticks: int = 0
var _dummy_spawn: Transform3D
var _player_dead_ticks: int = 0
var _player_spawn: Transform3D
var _hud: DuelHud
var _bind_hud: BindHud
var _ai_controller: DuelAIController
var _training_controller: UnitController

var _world_labels: Array[Label3D] = []


## A fighter without a shield, in the rules and on the screen.
static func take_shield_off(unit: Unit) -> void:
	unit.equipment.shield = null
	var visual := unit.visual as UnitVisual
	if visual != null:
		visual.show_shield = false
		var node := visual.get("_shield_node") as Node3D
		if node != null:
			node.visible = false


## The bind HUD of the player (tests).
func bind_hud() -> BindHud:
	return _bind_hud


## The HUD (tests).
func hud() -> DuelHud:
	return _hud


## The world damage labels still alive (tests).
func world_labels() -> Array[Label3D]:
	return _world_labels


func _ready() -> void:
	CombatResolver.new_game() # a duel is a new game: the global tick starts again from zero
	if sword_only:
		for unit: Unit in [player, dummy]:
			take_shield_off(unit)
	_dummy_spawn = dummy.global_transform
	_player_spawn = player.global_transform
	rig.set_target(player)
	if not demo:
		player.set_controller(PlayerController.new())
		_ai_controller = DuelAIController.new()
		_ai_controller.difficulty = _load_difficulty(ai_difficulty)
		_training_controller = dummy.controller
		if opponent_ai:
			_set_opponent_ai(true)
	_hud = DuelHud.new()
	add_child(_hud)
	_hud.setup(player, dummy, rig, not demo)
	if not demo:
		# What the player reads when two blades are bound: the ring of the window and the keys of the three choices.
		_bind_hud = BindHud.new()
		add_child(_bind_hud)
		_bind_hud.bind(player)
	for unit: Unit in [player, dummy]:
		unit.hit_landed.connect(show_damage)
	_build_landmarks()


func _exit_tree() -> void:
	# Whichever of the two controllers is not attached is not in the tree: free it by hand.
	for controller: UnitController in [_ai_controller, _training_controller]:
		if controller != null and is_instance_valid(controller) and controller.get_parent() == null:
			controller.free()


func _load_difficulty(index: int) -> DuelAIDifficulty:
	return load("res://game/data/ai/duel_ai_%s.tres" % DIFFICULTIES[clampi(index, 0, DIFFICULTIES.size() - 1)]) as DuelAIDifficulty


## Swaps the opponent's controller between the AI and the training dummy.
func _set_opponent_ai(on: bool) -> void:
	if _ai_controller == null:
		return
	var wanted: UnitController = _ai_controller if on else _training_controller
	if dummy.controller == wanted:
		return
	dummy.set_controller(wanted)
	print("Opponent: ", "AI (%s)" % DIFFICULTIES[ai_difficulty] if on else "training dummy")


func _physics_process(_delta: float) -> void:
	if not auto_respawn:
		return
	if dummy.is_dead:
		_dummy_dead_ticks += 1
		if _dummy_dead_ticks >= RESPAWN_TICKS:
			_dummy_dead_ticks = 0
			dummy.respawn(_dummy_spawn)
	if player.is_dead:
		_player_dead_ticks += 1
		if _player_dead_ticks >= RESPAWN_TICKS:
			_player_dead_ticks = 0
			player.respawn(_player_spawn)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_F6:
		_armor_index = (_armor_index + 1) % ARMORS.size()
		dummy.equipment.armor = load(ARMORS[_armor_index]) as ArmorData if ARMORS[_armor_index] != "" else null
		print("Dummy armor: ", ARMORS[_armor_index].get_file() if ARMORS[_armor_index] != "" else "none")
	elif key.keycode == KEY_F7:
		var controller := dummy.controller as DummyController
		if controller != null:
			controller.block = not controller.block
			print("Dummy blocks: ", controller.block)
	elif key.keycode == KEY_F10:
		set_first_person_view((_view_index + 1) % FIRST_PERSON_VIEWS.size())
	elif key.keycode == KEY_F8 and _ai_controller != null:
		_set_opponent_ai(dummy.controller != _ai_controller)
	elif key.keycode == KEY_F9 and _ai_controller != null:
		ai_difficulty = (ai_difficulty + 1) % DIFFICULTIES.size()
		_ai_controller.set_difficulty(_load_difficulty(ai_difficulty))
		print("AI difficulty: ", DIFFICULTIES[ai_difficulty])


## Puts the first person guard number `index` of FIRST_PERSON_VIEWS on the player's unit.
func set_first_person_view(index: int) -> void:
	_view_index = clampi(index, 0, FIRST_PERSON_VIEWS.size() - 1)
	var visual := player.visual as UnitVisual
	if visual != null:
		visual.first_person_view = load(FIRST_PERSON_VIEWS[_view_index]) as FirstPersonView
	print("First person guard: ", FIRST_PERSON_VIEWS[_view_index].get_file())


## Damage numbers (presentation only: reacts to the hit signal). Far from the camera they float in
## the world; in first person, or when the impact is closer than HUD_TEXT_DISTANCE, the text goes
## to the HUD instead: a billboard right in front of the lens would cover the screen.
func show_damage(info: HitInfo) -> void:
	var text := "%d %s%s" % [int(round(info.damage)), String(Unit.Zone.keys()[info.zone]).to_lower(), " (blocked)" if info.blocked else ""]
	var color := Color(0.55, 0.8, 1.0) if info.blocked else Color(1.0, 0.85, 0.3)
	var camera := rig.camera
	var close := camera != null and camera.global_position.distance_to(info.point) < HUD_TEXT_DISTANCE
	if rig.mode == UnitCameraRig.Mode.FIRST_PERSON or close:
		_hud.show_hit_text(text, color)
		return
	var label := Label3D.new()
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.pixel_size = 0.004
	label.font_size = 48
	label.outline_size = 10
	label.modulate = color
	label.position = info.point + Vector3(0.0, 0.3, 0.0)
	# A label still floating around the same spot pushes the new one above it, so two close blows
	# never print on top of each other.
	for other: Label3D in _world_labels:
		if other.position.distance_to(label.position) < 2.0:
			label.position.y = maxf(label.position.y, other.position.y + WORLD_TEXT_STACK)
	add_child(label)
	_world_labels.append(label)
	label.tree_exited.connect(func() -> void: _world_labels.erase(label))
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y + 0.8, 0.8)
	tween.tween_property(label, "modulate:a", 0.0, 0.8).set_delay(0.3)
	tween.chain().tween_callback(label.queue_free)


## A few pillars and a ramp-less ring so movement and turning are readable on the empty floor.
func _build_landmarks() -> void:
	var pillar_material := StandardMaterial3D.new()
	pillar_material.albedo_color = Color(0.55, 0.5, 0.42)
	for i: int in 12:
		var angle := TAU * float(i) / 12.0
		var body := StaticBody3D.new()
		body.collision_layer = 1
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var height := 2.0 + float(i % 3)
		box.size = Vector3(0.8, height, 0.8)
		shape.shape = box
		body.add_child(shape)
		var mesh := MeshInstance3D.new()
		var box_mesh := BoxMesh.new()
		box_mesh.size = box.size
		mesh.mesh = box_mesh
		mesh.material_override = pillar_material
		body.add_child(mesh)
		body.position = Vector3(cos(angle) * 22.0, height * 0.5, sin(angle) * 22.0)
		add_child(body)
