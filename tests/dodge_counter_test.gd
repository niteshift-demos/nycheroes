extends Node
## Headless check of dodging, blocking and countering on a flat test street
## (no city needed): a thug's wind-up shows its telegraph; a block raised just
## as the punch lands parries it (no damage, the thug reels, a counter window
## opens, time slows for a beat); a guard held early soaks most of the damage;
## a roll through the punch is a perfect dodge; the counter punch launches the
## reeling thug; an unanswered punch still hurts; dodge and block modes are in
## the co-op mode list. Prints each check and exits non-zero on a failure.
## Run: godot --headless --path . res://tests/dodge_counter_test.tscn

const HERO_SCENE := preload("res://scenes/hero/hero.tscn")
const THUG_SCENE := preload("res://scenes/npc/thug.tscn")

var _hero: Hero
var _failures := 0
var _thug: Thug


func _ready() -> void:
	process_physics_priority = -20  # before the hero reads its input
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 1.0, 400.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	floor_body.collision_layer = Combat.WORLD_LAYER
	add_child(floor_body)
	_hero = HERO_SCENE.instantiate()
	add_child(_hero)
	_hero.global_position = Vector3(0.0, 0.2, 0.0)
	_hero.frozen = false
	_run.call_deferred()


func _run() -> void:
	await _frames(20)
	_check("dodge and block are in the co-op mode list",
		PlayerSync.MODES.has(&"Dodge") and PlayerSync.MODES.has(&"Block"))
	_check("the hero has a dodge, a block and a defense state",
		_hero.get_mode(&"Dodge") is DodgeMode and _hero.get_mode(&"Block") is BlockMode and _hero.defense != null)

	# 1. An unanswered punch hurts, and the wind-up was telegraphed.
	await _new_thug()
	var warned := false
	var max_wait := 400
	while max_wait > 0 and not _thug.punch_just_landed():
		warned = warned or _thug._telegraph.is_warning()
		await _frames(1)
		max_wait -= 1
	await _frames(3)
	_check("a thug's wind-up shows its telegraph", warned)
	_check("an unanswered punch hurts (health %d)" % int(_hero.health), _hero.health < 100.0)
	_hero.health = 100.0
	await _clear()

	# 2. A guard raised early soaks most of the damage.
	await _new_thug()
	_hero.input.block_held = true
	await _until_swing(0.5)
	_hero.input.block_held = true
	await _until_landed()
	await _frames(3)
	var lost := 100.0 - _hero.health
	_check("a guard held early soaks the punch (lost %.1f of %.1f)" % [lost, Thug.PUNCH_DAMAGE],
		lost > 0.0 and lost < Thug.PUNCH_DAMAGE * 0.5)
	_check("a guard doesn't stagger the hero", _hero.hurt_time <= 0.0)
	_hero.health = 100.0
	await _clear()

	# 3. A block raised just as the punch lands is a parry; the counter launches the thug.
	await _new_thug()
	await _until_swing(0.2)
	_hero.input.block_held = true
	await _until_landed()
	await _frames(3)
	_check("a parry takes no damage (health %d)" % int(_hero.health), _hero.health >= 100.0)
	_check("a parry leaves the thug reeling", _thug.state == Thug.State.STAGGER and _thug._telegraph.is_stunned())
	_check("a parry opens the counter window", _hero.defense.counter_ready())
	_check("a parry slows our game for a beat (time scale %.2f)" % Engine.time_scale, Engine.time_scale < 0.9)
	_hero.input.block_held = false
	await _frames(15)
	_hero.input.attack_held = true
	await _frames(2)
	_hero.input.attack_held = false
	_check("attacking in the window throws a counter", _hero.mode.name == &"Melee" and (_hero.mode as MeleeMode).countering)
	var waited := 0
	while waited < 200 and not _thug.is_down():
		await _frames(1)
		waited += 1
	_check("the counter launches the thug", _thug.is_down())
	_check("the counter window is used up", not _hero.defense.counter_ready())
	await _clear()

	# 4. Rolling through a punch is a perfect dodge.
	await _new_thug()
	await _until_swing(0.25)
	_hero.input.dodge_held = true
	_hero.input.move = Vector3(1.0, 0.0, 0.0)  # roll sideways
	await _frames(2)
	_check("dodge starts a roll", _hero.mode.name == &"Dodge")
	var start := _hero.global_position
	_hero.input.dodge_held = false
	await _until_landed()
	await _frames(3)
	_check("a perfect dodge takes no damage (health %d)" % int(_hero.health), _hero.health >= 100.0)
	_check("a perfect dodge opens the counter window", _hero.defense.counter_ready())
	_check("the roll covers ground", _hero.global_position.distance_to(start) > 1.0)
	await _clear()

	# 5. The dodge has a cooldown.
	_hero.input.move = Vector3(1.0, 0.0, 0.0)
	_hero.input.dodge_held = true
	await _frames(2)
	_hero.input.dodge_held = false
	while _hero.mode.name == &"Dodge":
		await _frames(1)
	_hero.input.dodge_held = true
	await _frames(2)
	_check("a second dodge right away is refused", _hero.mode.name != &"Dodge")
	_hero.input.dodge_held = false
	_hero.input.clear()

	print("dodge_counter_test: %s" % ("FAILED (%d)" % _failures if _failures > 0 else "passed"))
	Engine.time_scale = 1.0
	get_tree().quit(1 if _failures > 0 else 0)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


## Puts a fresh thug 1.7 m in front of the hero (north), ready to swing.
func _new_thug() -> void:
	_hero.input.clear()
	_hero.facing = 0.0
	_hero.defense.counter_time = 0.0
	_hero.defense.block_lockout = 0.0
	_hero.defense.dodge_cooldown = 0.0
	_thug = THUG_SCENE.instantiate()
	add_child(_thug)
	_thug.global_position = Vector3(0.0, 0.2, -1.7)
	_thug.setup(_hero, 0, PI)
	_thug._cooldown = 0.0
	await _frames(2)


func _clear() -> void:
	_hero.input.clear()
	if is_instance_valid(_thug):
		_thug.queue_free()
	await _frames(30)
	Engine.time_scale = 1.0
	_hero.defense._slowing = false
	if _hero.mode.name != &"OnFoot":
		_hero.set_mode(&"OnFoot")
	_hero.velocity = Vector3.ZERO
	_hero.global_position = Vector3(0.0, 0.2, 0.0)
	_hero.hurt_time = 0.0
	await _frames(5)


## Waits until the thug is swinging with at most `left` seconds to land.
func _until_swing(left: float) -> void:
	var guard := 600
	while guard > 0 and not (_thug.is_swinging() and _thug.swing_time_left() > 0.0 and _thug.swing_time_left() <= left):
		await _frames(1)
		guard -= 1


## Waits until the punch has landed (or been turned aside, which cuts it short).
func _until_landed() -> void:
	var guard := 600
	while guard > 0 and _thug.swing_time_left() > 0.0:
		await _frames(1)
		guard -= 1


func _check(what: String, ok: bool) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures += 1
