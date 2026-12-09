extends Node3D
## Headless aimed web regression in a small physics scene with the real hero
## and thug. Run: godot --headless --path . res://tests/web_yank_zip_test.tscn

const HERO := preload("res://scenes/hero/hero.tscn")
const THUG := preload("res://scenes/npc/thug.tscn")

var _failed := false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_box(Vector3(0, 1.5, 0), Vector3(80, 1, 120), true)
	_box(Vector3(0, 8, -30), Vector3(12, 12, 2))
	var hero: Hero = HERO.instantiate()
	hero.position = Vector3(0, 2.05, 0)
	add_child(hero)
	hero.frozen = false
	var thug: Thug = THUG.instantiate()
	thug.position = Vector3(0, 2.05, -17)
	add_child(thug)
	thug.setup(hero, 0, 0.0)
	# Keep the scene still while checking aim, then enable the real thug AI on fire.
	thug.set_physics_process(false)
	var obstruction := _box(Vector3(0, 3, -9), Vector3(2, 2, 1), true)
	await _ticks(5)
	hero.input.aim = Vector3.DOWN
	await _ticks(2)
	_expect(hero.web_zip.target == WebZipMode.Target.NONE, "street can't take a line")
	hero.input.aim = hero.global_position.direction_to(thug.global_position)
	await _ticks(2)
	_expect(hero.web_zip.target == WebZipMode.Target.NONE, "wall occludes a thug")
	obstruction.queue_free()
	await _ticks(3)
	_expect(hero.web_zip.target == WebZipMode.Target.THUG, "reticle finds the visible thug")
	thug.set_physics_process(true)
	var initial := thug.global_position
	hero.input.web_shot_held = true
	await _ticks(3)
	_expect(hero.web_zip.yank_time > 0.0 and thug.state == Thug.State.STAGGER, "shot interrupts and yanks")
	_expect(is_equal_approx(thug.health, 100.0), "pull deals no punch damage")
	var sync := PlayerSync.new()
	var wire := sync._encode(hero)
	var copy: Hero = HERO.instantiate()
	copy.remote_id = 42
	add_child(copy)
	var snapshots := SnapshotBuffer.new()
	snapshots.push(wire[0], wire)
	sync._follow(copy, snapshots)
	_expect(copy.web_zip.yank_time > 0.0 and copy.web_zip.line_world.is_equal_approx(hero.web_zip.line_world),
		"peer can draw the moving yank line")
	await _ticks(40)
	_expect(thug.global_position.z > initial.z + 10.0, "thug is pulled into striking distance")
	thug.queue_free()
	var previous_world := hero.world_position()
	hero.input.aim = Vector3(0, 0.32, -1).normalized()
	await _ticks(30)
	_expect(hero.world_position().distance_to(previous_world) < 0.1, "holding the action can't refire")
	hero.input.web_shot_held = false
	await _ticks(2)
	_expect(hero.web_zip.target == WebZipMode.Target.SURFACE, "reticle finds the wall")
	hero.input.web_shot_held = true
	await _ticks(8)
	_expect(hero.mode.name == &"WebZip" and hero.velocity.length() > 65.0, "hero zips at speed")
	wire = sync._encode(hero)
	snapshots = SnapshotBuffer.new()
	snapshots.push(wire[0], wire)
	WorldOrigin.shift(Vector3(500, 0, 0))
	sync._follow(copy, snapshots)
	_expect(copy.mode.name == &"WebZip" and copy.web_zip.line_world.is_equal_approx(hero.web_zip.line_world),
		"peer sees the zip and shares its world-space anchor after an origin shift")
	var from := hero.world_position()
	var block := _box(WorldOrigin.to_local(from + Vector3(0, 2, -5)), Vector3(4, 7, 1))
	await _ticks(16)
	_expect(hero.mode.name == &"OnFoot" and hero.world_position().z > from.z - 5.0,
		"zip sweep stops at a newly obstructed path")
	block.queue_free()
	hero.input.web_shot_held = false
	await _ticks(60)
	hero.global_position = WorldOrigin.to_local(Vector3(0, 28, -18))
	hero.set_mode(&"Flight")
	hero.velocity = Vector3.ZERO
	hero.input.aim = Vector3(0, -15, -12).normalized()
	await _ticks(4)
	_expect(hero.web_zip.target == WebZipMode.Target.SURFACE, "roof can be targeted from above")
	hero.input.web_shot_held = true
	await _ticks(28)
	_expect(hero.mode.name == &"Flight" and hero.world_position().distance_to(Vector3(0, 14.25, -30)) < 1.1,
		"zip arrives above the roof and resumes flight")
	sync.free()
	print("[web yank/zip] %s" % ("FAILED" if _failed else "PASS"))
	get_tree().quit(1 if _failed else 0)


func _box(at: Vector3, size: Vector3, street := false) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	if street:
		shape.set_meta(&"street_surface", true)
	body.add_child(shape)
	body.position = at
	body.add_to_group("floating")
	add_child(body)
	return body


func _ticks(count: int) -> void:
	for tick in count:
		await get_tree().physics_frame


func _expect(passed: bool, message: String) -> void:
	print("[web yank/zip] %s %s" % ["PASS" if passed else "FAIL", message])
	_failed = _failed or not passed
