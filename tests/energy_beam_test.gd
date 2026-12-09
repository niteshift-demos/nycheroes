extends Node3D
## Headless beam regression on synthetic geometry. Exercises HeroInput,
## wall occlusion from the hero and camera, range, damage and knockback,
## empty-meter rearming, and world-space impact state across an origin shift.
## Run: godot --headless --path . res://tests/energy_beam_test.tscn

const HERO_SCENE := preload("res://scenes/hero/hero.tscn")
const THUG_SCENE := preload("res://scenes/npc/thug.tscn")
const ORIGIN := Vector3(0.0, 4.0, 0.0)

var _hero: Hero
var _failures := 0


func _ready() -> void:
	_add_wall(Vector3(0.0, 3.0, -25.0), Vector3(120.0, 2.0, 120.0))
	_hero = HERO_SCENE.instantiate()
	_hero.position = ORIGIN
	add_child(_hero)
	_hero.frozen = false
	_run.call_deferred()


func _run() -> void:
	var wall := _add_wall(ORIGIN + Vector3(0.0, 1.2, -5.0), Vector3(1.4, 2.4, 0.4))
	var thug := _add_thug(ORIGIN + Vector3.FORWARD * 12.0)
	var distant := _add_thug(ORIGIN + Vector3.FORWARD * 49.0)
	await _ticks(5)

	# Offset the camera enough to see the thug around the wall. The shot from
	# the hero's eyes must still stop at the wall.
	var camera := ORIGIN + Vector3(3.0, 1.63, 4.0)
	_hero.input.beam_camera_world = camera
	_hero.input.aim = (thug.body_center() - camera).normalized()
	_hero.input.beam_held = true
	await _ticks(8)
	var beam := _hero.energy_beam
	_check(thug.health == 100.0 and beam.scorch_surface and absf(beam.world_end.z + 4.8) < 0.1,
		"Camera can see the thug while the wall stops the beam and receives a scorch mark")
	var endpoint := beam.world_end
	WorldOrigin.shift(Vector3(500.0, 0.0, -500.0))
	await _ticks(5)
	_check(beam.world_end.distance_to(endpoint) < 0.02, "Beam contact remains fixed in world space after an origin shift")

	wall.queue_free()
	await _ticks(3)
	await _ticks(4)
	_check(thug.health < 100.0 and thug.velocity.z < -5.0,
		"Unobstructed beam damages and knocks back a thug twelve meters away")
	await _ticks(60)
	_check(thug.is_down(), "Holding aim on a thug knocks it out")
	_hero.input.beam_camera_world = Vector3.INF
	_hero.input.aim = Vector3.FORWARD
	await _ticks(90)
	_check(beam.depleted and not beam.active and distant.health == 100.0,
		"Beam runs empty and cannot damage a thug beyond its range")
	await _ticks(100)
	_check(beam.energy > EnergyBeam.RESTART_ENERGY and not beam.active and beam.depleted,
		"Energy recharges while held without restarting an exhausted beam")
	_hero.input.clear()
	await _ticks(3)
	_hero.input.beam_held = true
	await _ticks(3)
	_check(beam.active and not beam.depleted, "Releasing and holding again restarts a charged beam")
	_hero.frozen = true
	await _ticks(3)
	_check(not beam.active, "Freezing the hero switches the beam off")
	WorldOrigin.shift(-WorldOrigin.offset)
	get_tree().quit(_failures)


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _add_wall(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	body.add_to_group("floating")
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	add_child(body)
	return body


func _add_thug(at: Vector3) -> Thug:
	var thug: Thug = THUG_SCENE.instantiate()
	thug.position = at
	add_child(thug)
	thug.set_physics_process(false)
	return thug


func _check(passed: bool, message: String) -> void:
	print("%s  %s" % ["ok" if passed else "FAIL", message])
	if not passed:
		_failures += 1
