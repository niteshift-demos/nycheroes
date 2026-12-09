extends Node3D
## Headless test of sprint entry, wall steering, jumping, roof vaulting,
## origin shifts and the wall pose that a co-op snapshot restores.
## Run: godot --headless --path . res://tests/wall_run_test.tscn

const HERO_SCENE := preload("res://scenes/hero/hero.tscn")
const ROOF := 24.0

var _hero: Hero
var _failures := 0


func _ready() -> void:
	_box(Vector3(0, -0.5, 0), Vector3(120, 1, 120))
	_box(Vector3(0, 10, 16), Vector3(60, 20, 8))
	_box(Vector3(0, ROOF * 0.5, -16), Vector3(60, ROOF, 8), true)
	_hero = HERO_SCENE.instantiate()
	add_child(_hero)
	_hero.frozen = false

	await _reset(Vector3.ZERO)
	_hero.input.move = Vector3.BACK
	_hero.input.sprint_held = true
	await _ticks(65)
	_expect(_hero.mode.name == &"OnFoot" and _hero.global_position.y < 0.1, "Untagged walls block the sprint")

	await _reset(Vector3.ZERO)
	_hero.input.move = Vector3.FORWARD
	await _ticks(100)
	_expect(_hero.mode.name == &"OnFoot" and _hero.global_position.y < 0.1, "Walking into a facade stays on foot")

	await _reset(Vector3.ZERO)
	await _run_at_wall()
	_expect(_hero.mode.name == &"WallRun" and _hero.world_position().y > 1.0, "Sprint carries the hero up the facade")
	var before := _hero.world_position()
	WorldOrigin.shift(Vector3(500.0, 0.0, -500.0))
	_hero.input.move = Vector3.RIGHT
	await _ticks(24)
	var after := _hero.world_position()
	_expect(_hero.mode.name == &"WallRun" and after.x > before.x + 4.0 and absf(after.z - before.z) < 0.1,
		"Wall run traverses the facade across an origin shift")

	_hero.input.jump_held = true
	await _ticks(1)
	_expect(_hero.mode.name == &"OnFoot" and _hero.velocity.z > 12.0 and _hero.velocity.y > 10.0,
		"Jump kicks away and up")
	await _ticks(6)
	_expect(_hero.world_position().z > after.z + 1.0, "Wall jump clears the facade")
	WorldOrigin.shift(-WorldOrigin.offset)

	await _reset(Vector3.ZERO)
	await _run_at_wall()
	_hero.input.sprint_held = false
	await _ticks(8)
	_expect(_hero.mode.name == &"OnFoot" and _hero.velocity.y < 3.0, "Releasing sprint drops into ordinary air movement")

	await _reset(Vector3.ZERO)
	await _run_at_wall()
	_check_snapshot(false)
	var saw_vault := false
	for tick in 120:
		await _ticks(1)
		if _hero.mode is WallRunMode and (_hero.mode as WallRunMode).vaulting:
			if not saw_vault:
				_check_snapshot(true)
			saw_vault = true
		elif saw_vault:
			_hero.input.clear()
			if _hero.is_on_floor():
				break
	_expect(saw_vault and _hero.is_on_floor() and absf(_hero.world_position().y - ROOF) < 0.1 		and _hero.world_position().z < -13.0, "Reaching a clear roof vaults over the edge and lands on top")

	# A lower overhang blocks the capsule but leaves the roof probe clear.
	_box(Vector3(0, ROOF + 1.3, -13.0), Vector3(60, 0.5, 2.0))
	await _reset(Vector3.ZERO)
	await _run_at_wall()
	var blocked_vault := false
	for tick in 120:
		await _ticks(1)
		if _hero.mode is WallRunMode and (_hero.mode as WallRunMode).vaulting:
			blocked_vault = true
	_expect(not blocked_vault and _hero.world_position().z > -12.0, "A blocked roof never vaults through an overhang")
	get_tree().quit(1 if _failures else 0)


func _box(at: Vector3, size: Vector3, facade := false) -> void:
	var body := StaticBody3D.new()
	body.position = at
	body.add_to_group("floating")
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	if facade:
		collision.set_meta(WallRunMode.FACADE_META, true)
	body.add_child(collision)
	add_child(body)


func _reset(at: Vector3) -> void:
	_hero.frozen = true
	_hero.set_mode(&"OnFoot")
	_hero.position = WorldOrigin.to_local(at + Vector3.UP * 0.04)
	_hero.velocity = Vector3.ZERO
	_hero.input.clear()
	await _ticks(25)
	_hero.frozen = false
	await _ticks(6)


func _run_at_wall() -> void:
	_hero.input.move = Vector3.FORWARD
	_hero.input.sprint_held = true
	for tick in 100:
		await _ticks(1)
		if _hero.mode.name == &"WallRun" and _hero.world_position().y > 1.0:
			return


func _check_snapshot(vaulting: bool) -> void:
	var sync := PlayerSync.new()
	var copy: Hero = HERO_SCENE.instantiate()
	copy.remote_id = 2
	add_child(copy)
	var state := sync._encode(_hero)
	var snapshots := SnapshotBuffer.new()
	snapshots.push(float(state[0]), state)
	sync._follow(copy, snapshots)
	var wall := copy.mode as WallRunMode
	_expect(wall != null and wall.normal.is_equal_approx(Vector3.BACK) and wall.vaulting == vaulting,
		"Co-op snapshot restores the %s pose and wall normal" % ("vault" if vaulting else "climb"))
	copy.queue_free()
	sync.free()


func _ticks(count: int) -> void:
	for tick in count:
		await get_tree().physics_frame


func _expect(ok: bool, message: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", message])
	if not ok:
		_failures += 1
