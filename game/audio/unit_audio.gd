class_name UnitAudio
extends Node
## The sounds of one unit: listens to its signals and asks the CombatAudio hub to play them.
## Presentation only (docs/TECH.md 5.1): it reads the unit and never changes it.
##
## Who plays what:
##  - the unit that RECEIVES a hit plays everything about that hit (impact by armor, zone and damage
##    type; block sound; pain cry; kill thud), so a hit is never played twice;
##  - the attacker only ducks the ambience (hit_landed);
##  - the swing and the effort grunt start when the blade leaves (state ACTIVE), not at the button press.

@export var sound_set: UnitSoundSet
## The sounds of the bow and the crossbow (what a shot, a draw and a reload sound like).
@export var ranged_sounds: RangedSoundSet = preload("res://game/data/audio/ranged_sounds.tres")

# Micro-profiling of all the handlers, enabled by benches only.
static var profiling: bool = false
static var profile_usec: int = 0
static var profile_calls: int = 0

var unit: Unit
## The shared hub, found again on demand when the one this unit knew was freed (scene change, teardown).
var hub: CombatAudio:
	get:
		if not is_instance_valid(hub) or hub.is_queued_for_deletion():
			hub = CombatAudio.of(get_tree())
		return hub
var _rng := RandomNumberGenerator.new()
var _steps: int = 0
var _last_pain_tick: int = -1000000
var _breathing: bool = false
var _breath_timer: float = 0.0
## Counts the deaths of this unit (respawn included): a body fall belongs to the death that scheduled it.
var _death_serial: int = 0
## This unit's body was reported to the hub (carrion birds): to say it is gone when the unit is freed or gets up again.
var _body_reported: bool = false


func _ready() -> void:
	unit = get_parent() as Unit
	if unit == null or sound_set == null:
		set_process(false)
		return
	hub = CombatAudio.of(get_tree())  # (the getter would do it; this makes the hub exist as early as possible)
	hub.register_unit(unit)
	_rng.seed = 7919 + unit.unit_id * 104729
	unit.footstep.connect(_on_footstep)
	unit.combat_state_changed.connect(_on_state_changed)
	unit.attack_started.connect(_on_attack_started)
	unit.attack_upgraded.connect(_on_attack_upgraded)
	unit.hit_landed.connect(_on_hit_landed)
	unit.hit_received.connect(_on_hit_received)
	unit.blocked.connect(_on_blocked)
	unit.shield_clashed.connect(_on_shield_clashed)
	unit.blades_met.connect(_on_blades_met)
	unit.jumped.connect(_on_jumped)
	unit.landed.connect(_on_landed)
	unit.health_changed.connect(_on_health_changed)
	unit.stamina_changed.connect(_on_stamina_changed)
	unit.exhausted.connect(_on_exhausted)
	unit.died.connect(_on_died)
	unit.ranged_state_changed.connect(_on_ranged_state_changed)
	unit.projectile_loosed.connect(_on_projectile_loosed)
	unit.reload_finished.connect(_on_reload_finished)
	unit.reload_interrupted.connect(_on_ranged_stopped)
	unit.draw_cancelled.connect(_on_ranged_stopped)
	set_process(false)


func is_local() -> bool:
	return unit.controller != null and unit.controller.is_local_player()


func is_breathing() -> bool:
	return _breathing


# --- Helpers --------------------------------------------------------------------------------------

func _head() -> Vector3:
	return unit.global_position + Vector3(0.0, sound_set.head_height, 0.0)


func _chest() -> Vector3:
	return unit.global_position + Vector3(0.0, sound_set.chest_height, 0.0)


func _play(role: SoundRole, position: Vector3, volume_db: float = 0.0, pitch: float = 1.0, local: bool = false, bonus: float = 0.0) -> void:
	if role != null:
		hub.request(role, position, volume_db, pitch, local, bonus, self)


func _material() -> int:
	return sound_set.armor_material(unit.equipment.armor)


func _begin() -> int:
	return Time.get_ticks_usec() if profiling else 0


func _end(started: int) -> void:
	if profiling:
		profile_usec += Time.get_ticks_usec() - started
		profile_calls += 1


# --- Movement -------------------------------------------------------------------------------------

func _on_footstep(_foot: int) -> void:
	var started := _begin()
	if not unit.is_dead:
		var feet := unit.global_position
		hub.report_step(feet, unit.is_sprinting, unit.is_crouching)
		var local := is_local()
		var surface := _surface()
		var role := sound_set.step_role(surface)
		var volume := 0.0
		if unit.is_sprinting:
			volume += sound_set.sprint_step_db
		elif unit.is_crouching:
			volume += sound_set.crouch_step_db
		if local:
			volume += sound_set.local_step_db
		if hub.in_range(role, feet):
			_play(role, feet, volume, 1.0, local)
		_steps += 1
		var rustle := sound_set.rustle_role(_material())
		if rustle != null and sound_set.rustle_every > 0 and _steps % sound_set.rustle_every == 0 and hub.in_range(rustle, feet):
			_play(rustle, feet + Vector3(0.0, sound_set.step_rustle_height, 0.0), volume, 1.0, local)
	_end(started)


## Surface under the feet: a `surface` meta on the floor collider, else the default of the sound set.
func _surface() -> int:
	var collision := unit.get_last_slide_collision()
	if collision != null:
		var collider := collision.get_collider() as Node
		if collider != null and collider.has_meta(&"surface"):
			return int(collider.get_meta(&"surface"))
	return sound_set.default_surface


func _on_jumped() -> void:
	var started := _begin()
	if not unit.is_dead:
		var local := is_local()
		if _rng.randf() < sound_set.jump_voice_chance:
			_play(sound_set.jump_voice, _head(), sound_set.local_voice_db if local else 0.0, 1.0, local)
		_play(sound_set.rustle_role(_material()), _chest(), 0.0, 1.0, local)
	_end(started)


func _on_landed(fall_speed: float) -> void:
	var started := _begin()
	if not unit.is_dead and fall_speed >= sound_set.land_min_speed:
		var hard := fall_speed >= sound_set.land_hard_speed
		var role := sound_set.land_hard if hard else sound_set.land
		# Quieter for a short hop: land_soft_db at the minimum speed, nominal at the hard threshold.
		var amount := clampf((fall_speed - sound_set.land_min_speed) / maxf(0.01, sound_set.land_hard_speed - sound_set.land_min_speed), 0.0, 1.0)
		var local := is_local()
		_play(role, unit.global_position, lerpf(sound_set.land_soft_db, 0.0, amount) + (sound_set.local_step_db if local else 0.0), 1.0, local)
		_play(sound_set.rustle_role(_material()), _chest(), 0.0, 1.0, local)
	_end(started)


# --- Bow and crossbow ------------------------------------------------------------------------------------

func _weapon_point() -> Vector3:
	return unit.global_position + Vector3(0.0, sound_set.weapon_height, 0.0)


func _on_ranged_state_changed(state: int) -> void:
	var started := _begin()
	if not unit.is_dead:
		var local := is_local()
		match state:
			UnitRanged.State.DRAWING:
				_play(ranged_sounds.draw_creak, _weapon_point(), ranged_sounds.local_creak_db if local else 0.0, 1.0, local)
			UnitRanged.State.RELOADING:
				_play(ranged_sounds.crossbow_reload, _weapon_point(), 0.0, 1.0, local)
	_end(started)


## The string was let go, or the crossbow fired: the shot, then (a few ticks later) the whistle of the flight.
func _on_projectile_loosed(_index: int, tension: float, muzzle: Vector3, velocity: Vector3) -> void:
	var started := _begin()
	var local := is_local()
	var data := unit.equipment.active_ranged()
	hub.stop_owned(self, SoundRole.Category.FOLEY)
	hub.report_noise(muzzle, CombatAudio.NoiseKind.SHOT)
	var shot := ranged_sounds.crossbow_shot if data != null and data.is_crossbow() else ranged_sounds.loose_snap
	_play(shot, muzzle + Vector3(0.0, ranged_sounds.loose_height_offset, 0.0), ranged_sounds.local_loose_db if local else 0.0, lerpf(0.94, 1.04, clampf(tension, 0.0, 1.0)), local)
	if velocity.length() >= ranged_sounds.whistle_min_speed and is_inside_tree():
		var delay := float(ranged_sounds.whistle_delay_ticks) * Unit.TICK_DELTA
		get_tree().create_timer(delay).timeout.connect(func() -> void:
			if is_instance_valid(self) and is_instance_valid(unit):
				_play(ranged_sounds.whistle, muzzle + velocity.normalized() * 3.0, 0.0, 1.0, false))
	_end(started)


func _on_reload_finished() -> void:
	if not unit.is_dead:
		hub.stop_owned(self, SoundRole.Category.FOLEY)
		_play(ranged_sounds.crossbow_ready, _weapon_point(), 0.0, 1.0, is_local())


## A draw let down or a reload broken off: the creak or the windlass stops.
func _on_ranged_stopped() -> void:
	hub.stop_owned(self, SoundRole.Category.FOLEY)


# --- Combat: own actions ---------------------------------------------------------------------------

func _on_state_changed(state: Unit.CombatState) -> void:
	var started := _begin()
	match state:
		Unit.CombatState.ACTIVE:
			_on_blade_leaves()
		Unit.CombatState.DODGING:
			var local := is_local()
			_play(sound_set.rustle_role(_material()), _chest(), sound_set.dodge_rustle_db, 1.0, local)
			if _rng.randf() < sound_set.effort_light_chance:
				_play(sound_set.effort_light, _head(), sound_set.local_voice_db if local else 0.0, 1.0, local)
	_end(started)


func _on_blade_leaves() -> void:
	var heavy := unit.attack_kind == Unit.AttackKind.HEAVY
	var local := is_local()
	_play(sound_set.swing_heavy if heavy else sound_set.swing_light, unit.global_position + Vector3(0.0, sound_set.weapon_height, 0.0), 0.0, 1.0, local)
	if heavy:
		_play(sound_set.effort_heavy, _head(), sound_set.local_voice_db if local else 0.0, 1.0, local)
	elif _rng.randf() < sound_set.effort_light_chance:
		_play(sound_set.effort_light, _head(), sound_set.local_voice_db if local else 0.0, 1.0, local)


## The press of the attack button: gear shifts. (The swing itself waits for ACTIVE.)
func _on_attack_started(kind: Unit.AttackKind, _combo: int) -> void:
	var started := _begin()
	if kind == Unit.AttackKind.LIGHT and not unit.is_dead:
		_play(sound_set.rustle_role(_material()), _chest(), sound_set.attack_rustle_db, 1.0, is_local())
	_end(started)


## Later simulation versions announce the upgrade to a heavy attack here instead of a second attack_started.
func _on_attack_upgraded(_kind: Unit.AttackKind) -> void:
	var started := _begin()
	if not unit.is_dead:
		_play(sound_set.rustle_role(_material()), _chest(), 0.0, sound_set.upgrade_rustle_pitch, is_local())
	_end(started)


# --- Combat: hits ------------------------------------------------------------------------------------

func _on_hit_landed(info: HitInfo) -> void:
	var started := _begin()
	var heavy := info.attack_kind == Unit.AttackKind.HEAVY or info.lethal
	if info.target != null and hub.listener_position().distance_to(info.point) <= hub.budget.duck_range:
		hub.duck(hub.budget.duck_db_heavy if heavy else hub.budget.duck_db_hit)
	hub.report_noise(info.point, CombatAudio.NoiseKind.HEAVY if heavy else CombatAudio.NoiseKind.HIT)
	_end(started)


func _on_blocked(info: HitInfo) -> void:
	var started := _begin()
	if info.projectile:
		# An arrow in the shield: a knock, not a blade ringing.
		var shield_hit := unit.equipment.shield
		var metal := shield_hit != null and shield_hit.material == ShieldData.ShieldMaterial.METAL
		_play(ranged_sounds.hit_metal if metal else ranged_sounds.hit_wood, info.point, 0.0, 1.0, is_local())
		if info.block_broken:
			_play(sound_set.block_break, info.point, 0.0, 1.0, is_local())
		_end(started)
		return
	# A lethal blocked hit is played by hit_received (armor impact + kill thud).
	if not info.lethal:
		var shield := unit.equipment.shield
		var local := is_local() or _is_local_unit(info.attacker)
		var heavy := info.attack_kind == Unit.AttackKind.HEAVY
		var volume := sound_set.heavy_hit_db if heavy else 0.0
		var pitch := sound_set.heavy_hit_pitch if heavy else 1.0
		_play(sound_set.block_role(shield), info.point, volume, pitch, local)
		if info.block_broken:
			_play(sound_set.block_break, info.point, 0.0, 1.0, local)
	_end(started)


## Two shields meet: one sound per clash (the unit with the lower id plays it, the other stays quiet),
## wood on wood (or metal) a little lower than a parry, louder with the strength of the clash.
func _on_shield_clashed(other: Unit, point: Vector3, strength: float) -> void:
	if other == null or unit.unit_id > other.unit_id:
		return
	var started := _begin()
	var shield := unit.equipment.shield
	var volume: float = lerpf(sound_set.clash_min_db, sound_set.clash_max_db, clampf(strength, 0.0, 1.0))
	var local := is_local() or (other.controller != null and other.controller.is_local_player())
	_play(sound_set.block_role(shield), point, volume, sound_set.clash_pitch, local)
	hub.report_noise(point, CombatAudio.NoiseKind.CLASH)
	_end(started)


## Two blades meet (TECH 5.13): iron on iron, one sound per clash (the unit with the lower id plays it), louder and a little higher
## with the strength of the clash. The metal layer of the shield parries is reused until the project has its own recordings of blades.
func _on_blades_met(other: Unit, point: Vector3, strength: float, _u_self: float, _u_other: float) -> void:
	if other == null or unit.unit_id > other.unit_id or sound_set.block_metal == null:
		return
	var started := _begin()
	var volume: float = lerpf(sound_set.clash_min_db, sound_set.clash_max_db, clampf(strength, 0.0, 1.0)) + 3.0
	var local := is_local() or (other.controller != null and other.controller.is_local_player())
	_play(sound_set.block_metal, point, volume, 1.0 + 0.12 * clampf(strength, 0.0, 1.0), local)
	_end(started)


func _on_hit_received(info: HitInfo) -> void:
	var started := _begin()
	if info.blocked and not info.lethal:
		_end(started)
		return
	var zone := clampi(info.zone, 0, Unit.Zone.size() - 1)
	var material := sound_set.hit_material(unit.equipment.armor, zone)
	var role := sound_set.impact_role(material, info.damage_type)
	var heavy := info.attack_kind == Unit.AttackKind.HEAVY
	var volume := sound_set.zone_volume_db[zone] + (sound_set.heavy_hit_db if heavy else info.combo_index * sound_set.light_combo_db_step)
	var pitch := sound_set.zone_pitch[zone] * (sound_set.heavy_hit_pitch if heavy else 1.0)
	var local := is_local() or _is_local_unit(info.attacker)
	_play(role, info.point, volume, pitch, local)
	if info.lethal:
		_play(sound_set.kill, info.point, 0.0, 1.0, local, sound_set.kill_priority_bonus)
	elif not info.blocked and info.damage > 0.0 and info.target == unit:
		_pain_cry()
	_end(started)


func _pain_cry() -> void:
	var now := unit.sim_tick
	if now - _last_pain_tick < sound_set.pain_min_ticks:
		return
	_last_pain_tick = now
	var local := is_local()
	_play(sound_set.pain, _head(), sound_set.local_voice_db if local else 0.0, 1.0, local)


func _is_local_unit(other: Unit) -> bool:
	return other != null and other.controller != null and other.controller.is_local_player()


func _on_died(_info: HitInfo) -> void:
	var started := _begin()
	_set_breathing(false)
	# A dying unit stops whatever it was saying (its breath, a pain cry) before the death cry.
	hub.stop_owned(self, SoundRole.Category.VOICE)
	hub.report_noise(unit.global_position, CombatAudio.NoiseKind.DEATH)
	_body_reported = true
	hub.report_body(unit.get_instance_id(), unit.global_position, true)
	var local := is_local()
	_play(sound_set.death, _head(), sound_set.local_voice_db if local else 0.0, 1.0, local, sound_set.death_priority_bonus)
	_death_serial += 1
	var timer := get_tree().create_timer(sound_set.body_fall_delay)
	timer.timeout.connect(_on_body_falls.bind(_death_serial))
	_end(started)


## The unit is back on its feet (a respawn resets its health): its body is no longer there.
func _on_health_changed(_value: float, _max_value: float) -> void:
	if _body_reported and not unit.is_dead:
		_body_reported = false
		hub.report_body(unit.get_instance_id(), Vector3.ZERO, false)


func _exit_tree() -> void:
	# The hub that exists, never a new one (the scene is leaving).
	var tree := get_tree()
	var shared: CombatAudio = null
	if tree != null and tree.root.has_meta(&"combat_audio_hub"):
		shared = tree.root.get_meta(&"combat_audio_hub") as CombatAudio
	if not is_instance_valid(shared):
		return
	if unit != null:
		shared.unregister_unit(unit)
	# A unit freed with its body: the dead are no longer on the field.
	if _body_reported and unit != null:
		_body_reported = false
		shared.report_body(unit.get_instance_id(), Vector3.ZERO, false)


## The body hits the ground, unless the unit was respawned (or died again) in the meantime.
func _on_body_falls(serial: int) -> void:
	if is_inside_tree() and unit.is_dead and serial == _death_serial:
		_play(sound_set.fall_role(_material()), unit.global_position + Vector3(0.0, sound_set.fallen_body_height, 0.0), 0.0, 1.0, is_local())


# --- Stamina: breath ------------------------------------------------------------------------------

func _on_exhausted() -> void:
	var started := _begin()
	if not unit.is_dead:
		_set_breathing(true)
		_breath_timer = sound_set.breath_interval
		_play_breath()
	_end(started)


func _on_stamina_changed(value: float, max_value: float) -> void:
	var ratio := value / maxf(0.001, max_value)
	if _breathing:
		if ratio >= sound_set.breath_recover_ratio or unit.is_dead:
			_set_breathing(false)
	elif ratio <= sound_set.breath_low_ratio and not unit.is_dead:
		_set_breathing(true)


func _set_breathing(on: bool) -> void:
	if on == _breathing:
		return
	_breathing = on
	_breath_timer = sound_set.breath_interval if on else 0.0
	set_process(on)


func _process(delta: float) -> void:
	if unit.is_dead:
		_set_breathing(false)
		return
	_breath_timer -= delta
	if _breath_timer <= 0.0:
		_breath_timer += sound_set.breath_interval * _rng.randf_range(sound_set.breath_interval_jitter.x, sound_set.breath_interval_jitter.y)
		_play_breath()


func _play_breath() -> void:
	var local := is_local()
	_play(sound_set.breath, _head(), sound_set.local_breath_db if local else 0.0, 1.0, local)
