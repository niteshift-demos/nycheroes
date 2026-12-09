extends Node
## Headless check of civilian rescues (RescueDirector) on a made-up block: a
## 40 m building by a street, no city tiles needed. It checks that a ledge is
## found on the roof's edge toward the hero, and that a civilian then stands
## on it with the ambulance's drop zone on the street; that one nobody reaches
## slips, falls and lands (a miss: a toast and a heap on the street); that the
## hero reaching one on the ledge, or catching one in mid-air (even flying
## through them between two ticks) picks them up; that a carried civilian
## rides in the hero's arms, and is put down if the hero is knocked out; that
## handing one over at the drop zone counts, heals the hero and sets the
## "Rescued!" toast; that a rescue survives a world origin shift; and that the
## co-op state (RescueDirector.encode / apply_state) round-trips and refuses
## junk.
## Run: godot --headless --path . res://tests/rescue_test.tscn

const DT := 1.0 / 60.0
## The building: world x, z of its middle, size, and the roof's height. The
## hero is south of it (at +z), so the ledge is its south edge.
const BUILDING := Vector3(0.0, 0.0, -80.0)
const SIZE := Vector3(40.0, 40.0, 30.0)
## Another tower (same size) with a setback on its south face.
const SETBACK_TOWER := Vector3(200.0, 0.0, -80.0)

var _problems := 0
var _hero: Hero
var _director: RescueDirector
var _rescued_signals := 0
var _outcomes: Array[int] = []


func _ready() -> void:
	_box(Vector3(-300.0, -2.0, -300.0), Vector3(300.0, 0.0, 300.0))  # the street
	_box(BUILDING + Vector3(-SIZE.x, 0.0, -SIZE.z) * 0.5, BUILDING + Vector3(SIZE.x * 0.5, SIZE.y, SIZE.z * 0.5))
	# A second tower, with a 12 m setback along its south face: nothing to be caught
	# falling onto it, so no ledge on that face.
	_box(SETBACK_TOWER + Vector3(-SIZE.x, 0.0, -SIZE.z) * 0.5, SETBACK_TOWER + Vector3(SIZE.x * 0.5, SIZE.y, SIZE.z * 0.5))
	_box(SETBACK_TOWER + Vector3(-SIZE.x * 0.5, 0.0, SIZE.z * 0.5), SETBACK_TOWER + Vector3(SIZE.x * 0.5, 12.0, SIZE.z * 0.5 + 10.0))
	_hero = load("res://scenes/hero/hero.tscn").instantiate()
	add_child(_hero)
	_hero.global_position = Vector3(0.0, 0.5, 0.0)
	_hero.frozen = false
	_director = RescueDirector.new()
	_director.name = "Rescue"
	_director.hero = _hero
	_director.enabled = false  # started by hand below
	add_child(_director)
	_director.rescued.connect(func(_count: int) -> void: _rescued_signals += 1)
	_director.ended.connect(func(outcome: int) -> void: _outcomes.append(outcome))
	await _ticks(10)

	_finds_a_ledge()
	_no_ledge_over_a_setback()
	await _a_missed_rescue()
	await _picking_up_from_the_ledge()
	await _catching_in_mid_air()
	await _carrying_and_handing_over()
	await _knocked_out_while_carrying()
	await _origin_shift()
	_network_state()

	print("rescue test finished: %d problems" % _problems)
	get_tree().quit(1 if _problems else 0)


func _finds_a_ledge() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var ledge := {}
	var tries := 0
	while ledge.is_empty() and tries < 400:
		tries += 1
		ledge = RescueDirector.find_ledge(get_viewport().world_3d.direct_space_state, _hero.global_position,
			Vector3(0.0, 0.0, -1.0), rng)
	var feet: Vector3 = ledge.get("feet", Vector3.INF)
	var edge_z := BUILDING.z + SIZE.z * 0.5
	var on_edge := not ledge.is_empty() and absf(feet.y - SIZE.y) < 0.2 \
		and absf(feet.z - (edge_z - RescueDirector.EDGE_INSET)) < RescueDirector.EDGE_STEP + 0.01 \
		and absf(feet.x - BUILDING.x) <= SIZE.x * 0.5
	_check("a ledge is found on the building's edge facing the hero (%d tries, feet %s)" % [tries, feet], on_edge)
	_check("... with the fall measured to the street", not ledge.is_empty() and absf(float(ledge.street)) < 0.2)
	_check("... and it falls toward the hero", not ledge.is_empty() and (ledge.outward as Vector3).dot(Vector3(0.0, 0.0, 1.0)) > 0.99)


func _no_ledge_over_a_setback() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var space := get_viewport().world_3d.direct_space_state
	var over_setback := 0
	var elsewhere := 0
	for attempt in 600:
		var ledge := RescueDirector.find_ledge(space, Vector3(200.0, 0.5, 0.0), Vector3(0.0, 0.0, -1.0), rng)
		if ledge.is_empty():
			continue
		if (ledge.outward as Vector3).z > 0.9:
			over_setback += 1
		else:
			elsewhere += 1
	_check("no ledge over a setback (%d ledges on the other faces, %d over it)" % [elsewhere, over_setback],
		over_setback == 0)


## Starts a rescue and returns once the civilian is standing on its ledge.
func _start_rescue() -> void:
	_director.trigger_now()
	var waited := 0
	while not _director.is_active() and waited < 1500:
		await _ticks(1)
		waited += 1


func _a_missed_rescue() -> void:
	_hero.global_position = Vector3(0.0, 0.5, 0.0)
	await _start_rescue()
	var civilian := _director.civilian
	_check("a rescue starts: a civilian on the ledge, the ambulance's zone on the street",
		civilian != null and civilian.state == RescueCivilian.State.LEDGE and is_instance_valid(_director.drop_zone)
		and absf(_director.drop_zone.world_position.y) < 2.5)
	_check("the ledge countdown runs", _director.ledge_left > RescueDirector.LEDGE_TIME - 2.0)
	if civilian == null:
		return
	_director.ledge_left = 0.3
	var slipped := await _until(func() -> bool: return civilian.state == RescueCivilian.State.FALLING, 1.0)
	_check("unreached, they slip off the ledge", slipped)
	var started_at := civilian.world_position.y
	var landed := await _until(func() -> bool: return civilian.state == RescueCivilian.State.FAILED, 6.0)
	_check("... fall and hit the street (from %.0f m)" % started_at, landed)
	_check("... which is a miss, with a toast", not _outcomes.is_empty() and _outcomes.back() == RescueDirector.Outcome.MISSED
		and _director.toast == "TOO LATE!")
	await _until(func() -> bool: return not _director.is_active(), 10.0)
	_check("the next rescue is scheduled after clearing the scene", not _director.is_active())


func _picking_up_from_the_ledge() -> void:
	_hero.global_position = Vector3(0.0, 0.5, 0.0)
	await _start_rescue()
	var civilian := _director.civilian
	_hero.velocity = Vector3.ZERO
	_hero.global_position = WorldOrigin.to_local(civilian.world_position) + Vector3(0.0, 0.1, 1.5)
	var carried := await _until(func() -> bool: return civilian.state == RescueCivilian.State.CARRIED, 1.0)
	_check("the hero reaching the ledge picks them up", carried)
	await _clear_rescue()


func _catching_in_mid_air() -> void:
	_hero.global_position = Vector3(0.0, 0.5, 0.0)
	await _start_rescue()
	var civilian := _director.civilian
	_director.ledge_left = 0.1
	await _until(func() -> bool: return civilian.state == RescueCivilian.State.FALLING and civilian.world_position.y < 30.0, 3.0)
	# Fly through them between two ticks: the hero is 4 m to one side now and 4 m
	# to the other next tick (8 m a tick is faster than any flight).
	var at := WorldOrigin.to_local(civilian.center())
	_hero.global_position = at + Vector3(-4.0, -0.9, 0.0)
	await get_tree().physics_frame
	_hero.global_position = at + Vector3(4.0, -0.9 - 0.3, 0.0)
	_hero.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check("a hero flying through a falling civilian catches them", civilian.state == RescueCivilian.State.CARRIED)
	await _clear_rescue()


func _carrying_and_handing_over() -> void:
	_hero.global_position = Vector3(0.0, 0.5, 0.0)
	_hero.health = 40.0
	await _start_rescue()
	var civilian := _director.civilian
	var zone := _director.drop_zone
	_hero.global_position = WorldOrigin.to_local(civilian.world_position) + Vector3(0.0, 0.1, 1.5)
	await _until(func() -> bool: return civilian.state == RescueCivilian.State.CARRIED, 1.0)
	await _ticks(3)
	var held := civilian.center().distance_to(_hero.world_position() + Vector3.UP * RescueCivilian.CARRY_UP)
	_check("a carried civilian lies in the hero's arms (%.2f m off)" % held, held < 1.0 and civilian.tilt.x > 1.0)
	_check("... still in them a moment later (the ambulance is far off)", civilian.state == RescueCivilian.State.CARRIED)
	_hero.global_position = WorldOrigin.to_local(zone.world_position) + Vector3(1.0, 0.5, 0.0)
	_hero.velocity = Vector3.ZERO
	var handed := await _until(func() -> bool: return civilian.state == RescueCivilian.State.CHEERING, 1.0)
	_check("bringing them to the ambulance hands them over", handed)
	_check("... counted once, with the signal", _director.rescued_count == 1 and _rescued_signals == 1)
	_check("... a health bonus (%.0f)" % _hero.health, _hero.health > 40.0 + RescueDirector.REWARD_HEALTH - 5.0)
	_check("... and the \"RESCUED!\" toast", _director.toast == "RESCUED!" and Time.get_ticks_msec() < _director.toast_until_msec)
	await _clear_rescue()


func _knocked_out_while_carrying() -> void:
	_hero.global_position = Vector3(0.0, 0.5, 0.0)
	await _start_rescue()
	var civilian := _director.civilian
	_hero.global_position = WorldOrigin.to_local(civilian.world_position) + Vector3(0.0, 0.1, 1.5)
	await _until(func() -> bool: return civilian.state == RescueCivilian.State.CARRIED, 1.0)
	_hero.set_mode(&"KnockedOut")
	await _ticks(3)
	_check("a knocked-out hero puts the civilian down to wait", civilian.state == RescueCivilian.State.WAITING)
	_hero.set_mode(&"OnFoot")
	_hero.global_position = WorldOrigin.to_local(civilian.world_position) + Vector3(0.0, 0.1, 1.0)
	var again := await _until(func() -> bool: return civilian.state == RescueCivilian.State.CARRIED, 1.0)
	_check("... and it can be picked up again", again)
	await _clear_rescue()


func _origin_shift() -> void:
	_hero.global_position = Vector3(0.0, 0.5, 0.0)
	await _start_rescue()
	var civilian := _director.civilian
	await _ticks(2)
	var world := civilian.world_position
	WorldOrigin.shift(Vector3(500.0, 0.0, 0.0))
	await _ticks(3)
	var drift := civilian.global_position.distance_to(WorldOrigin.to_local(world))
	_check("a civilian keeps its world position through an origin shift (%.3f m off)" % drift, drift < 0.01)
	_check("... and so does the drop zone", is_instance_valid(_director.drop_zone)
		and _director.drop_zone.global_position.distance_to(WorldOrigin.to_local(_director.drop_zone.world_position)) < 0.01)
	WorldOrigin.shift(-Vector3(500.0, 0.0, 0.0))
	await _clear_rescue()


func _network_state() -> void:
	var source := RescueCivilian.create(Vector3(1.0, 2.0, 3.0), 0.5)
	add_child(source)
	source.set_state(RescueCivilian.State.FALLING)
	source.tilt = Vector3(0.3, 0.0, -0.2)
	var puppet := RescueCivilian.create(Vector3.ZERO, 0.0, true)
	add_child(puppet)
	var ok := RescueDirector.apply_state(puppet, RescueDirector.encode(source))
	_check("co-op: a puppet takes the state encode() sends", ok and puppet.state == RescueCivilian.State.FALLING
		and puppet.world_position == Vector3(1.0, 2.0, 3.0) and is_equal_approx(puppet.facing, 0.5)
		and puppet.tilt.is_equal_approx(Vector3(0.3, 0.0, -0.2)))
	_check("co-op: ... refuses a short array", not RescueDirector.apply_state(puppet, [1, Vector3.ZERO]))
	_check("co-op: ... a state out of range", not RescueDirector.apply_state(puppet, [99, Vector3.ZERO, 0.0, Vector3.ZERO]))
	_check("co-op: ... and positions that aren't numbers", not RescueDirector.apply_state(puppet,
		[0, Vector3(NAN, 0.0, 0.0), 0.0, Vector3.ZERO]) and not RescueDirector.apply_state(puppet, ["x", 1, 2, 3]))
	source.queue_free()
	puppet.queue_free()


## Finishes whatever rescue is on, so the next one starts clean.
func _clear_rescue() -> void:
	if _director.is_active():
		_director._clear()
	_director.enabled = false
	await _ticks(2)


func _until(condition: Callable, seconds: float) -> bool:
	var time := 0.0
	while time < seconds:
		if condition.call():
			return true
		await get_tree().physics_frame
		time += DT
	return condition.call()


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _check(label: String, ok: bool) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", label])
	if not ok:
		_problems += 1


func _box(from: Vector3, to: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = CityStreamer.COLLISION_LAYER
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = to - from
	shape.position = (from + to) * 0.5
	body.add_child(shape)
	add_child(body)
