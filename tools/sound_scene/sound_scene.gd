extends Node3D
## A sound scene: one scripted duel (approach, exchanges, parries wood then metal, heavy blows, a
## breathless fighter, a death) played by the REAL simulation, UnitAudio, CombatAudio and the bus
## layout, with a small crowd around so that the voice budget and the ducking have work to do.
## It exists to be rendered offline and listened to; nothing here is game logic.
##
##   SOUND_SCENE_RECORD=/path/duel.wav godot --headless --audio-driver Dummy --path . res://tools/sound_scene/sound_scene.tscn
##
## Headless on the Dummy audio driver, in real time (about 42 s): an AudioEffectRecord on the Master
## bus (after the limiter) writes the final mix, with the 3D positions heard from the camera. Nothing
## plays on the speakers. SOUND_SCENE_LOG=1 prints the events with their tick, to tune the choreography.
## (Godot Movie Maker also works, with tools/render_offscreen.sh capture, but costs about 1 s per frame.)

const TOTAL_TICKS: int = 2520
const SPRINT_FROM: int = 20
const ARRIVAL_TICK: int = 190
const MAIL: String = "res://game/data/combat/mail.tres"
const GAMBESON: String = "res://game/data/combat/gambeson.tres"
const PLATE: String = "res://game/data/combat/plate_partial.tres"

## The local player's controller: the sound system plays his steps, breath and blows louder.
class LocalScripted extends ScriptedController:
	func is_local_player() -> bool:
		return true

var _tick: int = 0
var _player: Unit
var _opponent: Unit
var _camera: Camera3D
var _hub: CombatAudio
var _log: bool = false
var _metal_shield: ShieldData
var _events: Array[String] = []
var _record: AudioEffectRecord
var _record_path: String = ""


func _ready() -> void:
	_log = OS.get_environment("SOUND_SCENE_LOG") != ""
	_hub = CombatAudio.of(get_tree())
	_build_floor()
	_build_ambience()
	_build_duel()
	_build_crowd()
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.current = true
	_follow_camera()
	var record_path := OS.get_environment("SOUND_SCENE_RECORD")
	if record_path != "":
		_record = AudioEffectRecord.new()
		AudioServer.add_bus_effect(0, _record)
		_record.set_recording_active(true)
		_record_path = record_path


func _build_floor() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 1.0, 400.0)
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3(0.0, -0.5, 0.0)
	add_child(body)


## Wind: low-passed noise, looped, on the Ambient bus (which the heavy hits duck).
func _build_ambience() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var rate := 22050
	var count := rate * 8
	var data := PackedByteArray()
	data.resize(count * 2)
	var low := 0.0
	var slow := 0.0
	for i: int in count:
		low += (rng.randf_range(-1.0, 1.0) - low) * 0.06
		slow += (rng.randf_range(-1.0, 1.0) - slow) * 0.0004
		var swell := 0.65 + 0.35 * sin(TAU * float(i) / float(count) * 2.0)
		data.encode_s16(i * 2, int(clampf((low * 0.8 + slow * 14.0) * swell, -1.0, 1.0) * 9000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = count
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = CombatAudio.BUS_AMBIENT
	player.volume_db = -14.0
	add_child(player)
	player.play()


func _stats(health: float, stamina: float) -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = health
	stats.max_stamina = stamina
	return stats


func _wear(unit: Unit, armor_path: String) -> void:
	unit.equipment.armor = load(armor_path) as ArmorData


# --- The duel -----------------------------------------------------------------------------------------

func _player_script() -> ScriptedController:
	var a := ARRIVAL_TICK
	var script := LocalScripted.new() \
		.move(0, Vector2(0.0, 1.0)).sprint(SPRINT_FROM, true).sprint(a - 12, false).stop(a) \
		.attack(a + 14).attack(a + 40).attack(a + 66) \
		.block(a + 110, true).block(a + 190, false) \
		.attack(a + 215).attack(a + 241) \
		.attack(a + 330, 30) \
		.dodge(a + 470, Vector2(-1.0, 0.0)).move(a + 494, Vector2(1.0, 0.0)).stop(a + 530) \
		.attack(a + 540).attack(a + 566).attack(a + 592) \
		.block(a + 640, true).block(a + 700, false) \
		.attack(a + 760, 34) \
		.attack(a + 880).attack(a + 906)
	# A flurry on his raised shield wears the player out: he pants.
	for k: int in 10:
		script.attack(1300 + k * 28)
	# Hit while he catches his breath, then he parries a blow, then the blows that end it.
	return script.block(1750, true).block(1860, false).attack(2120).attack(2146).attack(2172)


func _opponent_script() -> ScriptedController:
	var a := ARRIVAL_TICK
	return ScriptedController.new() \
		.block(a + 205, true).block(a + 300, false) \
		.attack(a + 120) \
		.attack(a + 400).attack(a + 600) \
		.block(a + 470, true).block(a + 500, false) \
		.attack(a + 660) \
		.block(a + 740, true).block(a + 840, false) \
		.attack(a + 860) \
		.block(1290, true).block(1600, false) \
		.attack(1660).attack(1800)


func _build_duel() -> void:
	_player = UnitSpawner.spawn(self, Vector3(0.0, 0.0, 0.0), 0.0, 1, 0, _player_script(), 1, true, _stats(400.0, 125.0))
	_wear(_player, GAMBESON)
	_opponent = UnitSpawner.spawn(self, Vector3(0.0, 0.0, -16.0), PI, 2, 1, _opponent_script(), 2, true, _stats(190.0, 400.0))
	_wear(_opponent, MAIL)
	_metal_shield = _opponent.equipment.shield.duplicate() as ShieldData
	_metal_shield.material = ShieldData.ShieldMaterial.METAL
	for unit: Unit in [_player, _opponent]:
		var tag := "P" if unit == _player else "O"
		unit.hit_received.connect(func(info: HitInfo) -> void: _note("%s hit zone %d type %d dmg %.0f%s%s" % [tag, info.zone, info.damage_type, info.damage, " BLOCKED" if info.blocked else "", " LETHAL" if info.lethal else ""]))
		unit.died.connect(func(_info: HitInfo) -> void: _note("%s died" % tag))
		unit.exhausted.connect(func() -> void: _note("%s exhausted" % tag))
		unit.attack_started.connect(func(kind: int, combo: int) -> void: _note("%s attack kind %d combo %d" % [tag, kind, combo]))


# --- The crowd: pairs fighting and soldiers marching, so that the voice pools are busy ---------------------

func _build_crowd() -> void:
	var tough := _stats(1.0e9, 1.0e9)
	var id := 100
	for i: int in 5:
		var side := -1.0 if i % 2 == 0 else 1.0
		var origin := Vector3(side * (9.0 + float(i) * 2.5), 0.0, -4.0 - float(i) * 4.0)
		var script := ScriptedController.new()
		for swing: int in 40:
			script.attack(300 + swing * (46 + i * 7) + i * 11, 1 if swing % 5 != 4 else 30)
		var fighter := UnitSpawner.spawn(self, origin, 0.0, id, 0, script, 0, true, tough)
		var guard := UnitSpawner.spawn(self, origin + Vector3(0.0, 0.0, -1.4), PI, id + 1, 1, ScriptedController.new().block(0, true), 0, true, tough)
		_wear(fighter, [MAIL, PLATE, GAMBESON][i % 3])
		_wear(guard, [PLATE, MAIL, MAIL][i % 3])
		id += 2
	for i: int in 12:
		var march := ScriptedController.new().move(0, Vector2(0.0, 1.0)).sprint(i * 7, false)
		var walker := UnitSpawner.spawn(self, Vector3(-22.0 + float(i % 6) * 1.6, 0.0, 6.0 + float(i / 6) * 1.8), 0.0, id, 0, march, 0, true, tough)
		_wear(walker, [GAMBESON, MAIL, PLATE][i % 3])
		id += 1


func _note(text: String) -> void:
	if _log:
		print("[%4d  %5.1fs] %s" % [_tick, float(_tick) / 60.0, text])


func _follow_camera() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var feet := _player.global_position
	_camera.look_at_from_position(feet + Vector3(0.0, 2.3, 3.4), feet + Vector3(0.0, 1.3, -4.0), Vector3.UP)


func _physics_process(_delta: float) -> void:
	_tick += 1
	_follow_camera()
	if _log and _tick % 90 == 0:
		_note("distance %.2f  P stamina %.0f state %d | O state %d health %.0f" % [_player.global_position.distance_to(_opponent.global_position), _player.stamina_value, _player.combat_state, _opponent.combat_state, _opponent.health_value])
	# From the middle of the fight the opponent holds a metal shield (the game has none yet).
	if _tick == ARRIVAL_TICK + 430:
		_opponent.equipment.shield = _metal_shield
		_note("O takes a metal shield")
	if _tick == TOTAL_TICKS - 120 and not _opponent.is_dead:
		_note("O is finished off")
		_opponent.combat.kill()
	if _tick >= TOTAL_TICKS:
		if _record != null:
			_record.set_recording_active(false)
			var recording := _record.get_recording()
			if recording != null:
				recording.save_to_wav(_record_path)
				print("recorded %.1f s to %s" % [recording.get_length(), _record_path])
			else:
				push_error("nothing was recorded")
		get_tree().quit()
