extends Node
## Headless check of super strength (pick up and throw): grabs a car out of
## traffic (it leaves the sim), carries it slower than running, throws it into
## a gang (thugs go down; the car lies where it landed and shrinks away),
## picks up a hydrant or bench from a tile's props (it disappears there and
## comes back when the thrown piece is gone), picks up a knocked-out thug and
## throws it (it ragdolls again), puts a thing down with jump, and drops what
## it holds when knocked out. Prints what happened at each step.
## Run: godot --headless --path . res://tests/carry_test.tscn -- --tiles_url=https://nycheroes.party/tiles
## (without --tiles_url it reads data/tiles, like the other tests)

const AVENUE := Vector3(0.485, 0.0, -0.875)
const OPEN_AVENUE := Vector3(420.0, 3.0, -220.0)
const THUG_SCENE := preload("res://scenes/npc/thug.tscn")

var _world: Node
var _hero: Hero
var _city: CityStreamer
var _traffic: Traffic
var _manager: CarryManager
var _steps: Array[Dictionary] = []
var _index := -1
var _time := 0.0
var _failures := 0
var _gang: Array[Thug] = []
var _cars_before := 0
var _walked_from := Vector3.ZERO
var _top_speed := 0.0
var _prop := {}
var _held_kind := -1


func _ready() -> void:
	_world = load("res://scenes/world.tscn").instantiate()
	add_child(_world)
	_world.get_node("PlayerInput").process_mode = Node.PROCESS_MODE_DISABLED
	_world.get_node("Encounters").process_mode = Node.PROCESS_MODE_DISABLED
	_world.get_node("Crowd").process_mode = Node.PROCESS_MODE_DISABLED
	_hero = _world.get_node("Hero")
	_city = _world.get_node("City")
	_traffic = _world.get_node("Traffic")
	_manager = _world.get_node("CarryManager")
	process_physics_priority = -20
	_steps = [
		_step("wait for the city and some traffic", 60.0, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_teleport(OPEN_AVENUE),
			func() -> bool: return not _hero.frozen and _city.pending_count() == 0 and _traffic.car_count >= 3),
		_step("stop traffic next to a car and stand by it", 3.0, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_stand_by_car(),
			func() -> bool: return _time > 0.3 and _hero.is_on_floor() and _manager.can_grab()),
		_step("grab it: the car leaves traffic and is held overhead", 3.0, func(i: HeroInput, t: float) -> void:
			if t == 0.0:
				_cars_before = _traffic.car_count
			i.grab_held = t < 0.1,
			func() -> bool: return _hero.mode.name == &"Carry" and _manager.held != null),
		_step("the car is overhead after lifting", 1.0, Callable(), Callable()),
		_step("walk with it (slower than running)", 2.0, func(i: HeroInput, t: float) -> void:
			if t == 0.0:
				_walked_from = _hero.global_position
				_top_speed = 0.0
			i.move = AVENUE
			i.stick = Vector2(0.0, -1.0)
			_top_speed = maxf(_top_speed, _hero.horizontal_speed())),
		_step("throw it into a gang", 5.0, func(i: HeroInput, t: float) -> void:
			if t == 0.0:
				_spawn_gang(_hero.world_position() + AVENUE * 16.0, 3)
			i.aim = (AVENUE + Vector3.UP * 0.05).normalized()
			i.attack_held = t > 0.2 and t < 0.3,
			func() -> bool: return _time > 1.0 and _gang.all(func(thug: Thug) -> bool: return thug.is_down())),
		_step("the thrown car lies where it landed", 6.0, Callable(), func() -> bool:
			return _manager._debris.size() > 0 and _manager._debris[0].is_resting()),
		_step("pick the wreck up again", 4.0, func(i: HeroInput, t: float) -> void:
			if t == 0.0:
				for thug in _gang:
					thug.puppet = true  # (not ours to pick up: the wreck is what we want)
				_teleport_next_to(_manager._debris[0].global_position)
			i.grab_held = t > 0.5 and t < 0.6,
			func() -> bool: return _hero.mode.name == &"Carry" and _manager.held != null and _manager._debris.is_empty()),
		_step("put it down with jump", 3.0, func(i: HeroInput, t: float) -> void:
			i.jump_held = t > 1.0 and t < 1.1,
			func() -> bool: return _hero.mode.name == &"OnFoot" and _manager.held == null and _manager._debris.size() == 1),
		_step("find a hydrant, a bench or a bin in the tile's props", 3.0, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				for thug in _gang:
					thug.puppet = false
				_prop = _find_prop()
				if _prop.is_empty():
					_fail("no street furniture in the tiles near the avenue (is the props surface decoded?)")
				else:
					_teleport(_prop.world + Vector3(1.8, 0.0, 0.0)),
			func() -> bool: return _time > 0.5),
		_step("grab it: the piece disappears from its tile", 4.0, func(i: HeroInput, t: float) -> void:
			i.grab_held = t > 0.6 and t < 0.7,
			func() -> bool: return _hero.mode.name == &"Carry" and _prop_hidden()),
		_step("throw it", 4.0, func(i: HeroInput, t: float) -> void:
			i.aim = AVENUE
			i.attack_held = t > 1.0 and t < 1.1,
			func() -> bool: return _time > 1.5 and _hero.mode.name == &"OnFoot"),
		_step("it shrinks away and the piece is back in its tile", 14.0, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				for object in _manager._debris:
					object._rest_time = CarriedObject.REST_TIME - 1.0,
			func() -> bool: return _manager._debris.is_empty() and not _prop_hidden()),
		_step("let the bodies settle", 2.5, Callable(), Callable()),
		_step("pick up a knocked-out thug", 4.0, func(i: HeroInput, t: float) -> void:
			if t == 0.0:
				_teleport_next_to(_gang[0].ground_position())
			i.grab_held = t > 0.6 and t < 0.7,
			func() -> bool:
				return _hero.mode.name == &"Carry" and _gang[0].carried),
		_step("the body is held overhead", 1.0, Callable(), Callable()),
		_step("throw the body: it's a ragdoll again", 4.0, func(i: HeroInput, t: float) -> void:
			i.aim = AVENUE
			i.attack_held = t > 1.0 and t < 1.1,
			func() -> bool: return _time > 1.5 and not _gang[0].carried and _gang[0]._ragdoll != null),
		_step("grab a car again and get knocked out: it's dropped", 6.0, func(i: HeroInput, t: float) -> void:
			if t == 0.0:
				_stand_by_car()
			i.grab_held = t > 0.6 and t < 0.7
			if t > 2.0 and _hero.mode.name == &"Carry":
				_hero.take_hit(1000.0, Vector3.ZERO),
			func() -> bool: return _time > 2.5 and _hero.mode.name == &"KnockedOut" and _manager.held == null),
	]


func _physics_process(delta: float) -> void:
	if _index < 0:
		_index = 0
	var step := _steps[_index]
	_hero.input.clear()
	if step.apply.is_valid():
		step.apply.call(_hero.input, _time)
	_time += delta
	var finished: bool = (step.until.is_valid() and step.until.call()) or (not step.until.is_valid() and _time >= step.seconds)
	if not finished and _time < step.seconds:
		return
	if not finished:
		_fail("%s: timed out after %.0f s" % [step.name, step.seconds])
	else:
		_check(step.name)
		print("ok    %-62s %5.1fs  mode %-10s hero %s  cars %d" % [step.name, _time, _hero.mode.name,
			_hero.world_position().round(), _traffic.car_count])
	_index += 1
	_time = 0.0
	if _index >= _steps.size():
		print("carry test finished: %d problems" % _failures)
		get_tree().quit(1 if _failures else 0)


## Extra checks at the end of a step.
func _check(step_name: String) -> void:
	if step_name.begins_with("grab it: the car"):
		if _traffic.car_count != _cars_before - 1:
			_fail("the car didn't leave traffic (%d cars before, %d now)" % [_cars_before, _traffic.car_count])
		if _manager.held == null or _manager.held.kind != CarriedObject.Kind.CAR:
			_fail("what's held isn't a car")
	elif step_name.begins_with("the car is overhead"):
		var overhead := _manager.held.global_position.y - _hero.global_position.y
		if overhead < 1.5:
			_fail("the car is only %.1f m above the hero's feet" % overhead)
	elif step_name.begins_with("the body is held"):
		var offset := _gang[0].global_position - _hero.global_position
		print("      body %s above/around the hero's feet" % offset.snapped(Vector3.ONE * 0.01))
		if offset.y < 1.5 or Vector2(offset.x, offset.z).length() > 2.0:
			_fail("the carried body is %s from the hero's feet, not overhead" % offset)
	elif step_name.begins_with("walk with it"):
		var moved := _hero.global_position.distance_to(_walked_from)
		if _top_speed > CarryMode.SPEEDS[0] + 0.5 or moved < 3.0:
			_fail("walked %.1f m at up to %.1f m/s (the car's limit is %.1f)" % [moved, _top_speed, CarryMode.SPEEDS[0]])


func _fail(text: String) -> void:
	_failures += 1
	print("FAIL  " + text)


## A car near the hero stands still (traffic stops), the hero beside it.
func _stand_by_car() -> void:
	_traffic.process_mode = Node.PROCESS_MODE_DISABLED
	_ignore_parked_cars()
	var best := -1
	var best_distance := INF
	for i in _traffic._highest + 1:
		if _traffic._path[i] == null or _traffic._grow[i] < 1.0:
			continue
		var distance := (_traffic._at[i] - _hero.world_position()).length()
		if distance < best_distance:
			best_distance = distance
			best = i
	if best < 0:
		_fail("no car in traffic")
		return
	var yaw: float = _traffic._yaw[best]
	var side := Vector3(cos(yaw), 0.0, -sin(yaw))
	_teleport(_traffic._at[best] + side * (PropMeshes.CAR_SIZES[_traffic._model[best]].y * 0.5 + 1.2))


## Parked cars near the hero don't count as pickable (the test wants the car in traffic).
func _ignore_parked_cars() -> void:
	for tile in _city.near_tile_nodes(_hero.world_position(), 100.0):
		for child in tile.get_children():
			var instance := child as MultiMeshInstance3D
			if instance != null and instance.name == CarryManager.CARS_NAME and instance.has_meta(CarryManager.PROPS_META):
				var data: PackedFloat32Array = instance.get_meta(CarryManager.PROPS_META)
				for i in data.size() / CarryManager.PROPS_STRIDE:
					data[i * CarryManager.PROPS_STRIDE] = 0.0
				instance.set_meta(CarryManager.PROPS_META, data)


## The nearest hydrant, bench or bin in the loaded tiles' props, as
## {instance, index, world}, or {}.
func _find_prop() -> Dictionary:
	var best := {}
	var best_distance := INF
	for tile in _city.near_tile_nodes(_hero.world_position(), 600.0):
		for child in tile.get_children():
			var instance := child as MultiMeshInstance3D
			if instance == null or instance.name != CarryManager.SMALL_NAME or not instance.has_meta(CarryManager.PROPS_META):
				continue
			var data: PackedFloat32Array = instance.get_meta(CarryManager.PROPS_META)
			for i in data.size() / CarryManager.PROPS_STRIDE:
				var b := i * CarryManager.PROPS_STRIDE
				var type := int(data[b + 19] + 0.5)
				if type != 5 and type != 8 and type != 11:
					continue
				var at := tile.global_transform * Vector3(data[b + 3], data[b + 7], data[b + 11])
				var distance := at.distance_to(_hero.global_position)
				if distance < best_distance:
					best_distance = distance
					best = {instance = instance, index = i, world = WorldOrigin.to_world(at)}
	return best


func _prop_hidden() -> bool:
	if _prop.is_empty():
		return false
	var data: PackedFloat32Array = _prop.instance.get_meta(CarryManager.PROPS_META)
	return data[_prop.index * CarryManager.PROPS_STRIDE] <= 0.01


func _spawn_gang(world_center: Vector3, count: int) -> void:
	_gang.clear()
	for k in count:
		var thug: Thug = THUG_SCENE.instantiate()
		add_child(thug)
		var spot := world_center + Vector3(AVENUE.z, 0.0, -AVENUE.x) * (k - (count - 1) * 0.5) * 1.6
		var ground := _city.ground_height_at(spot, 6.0)
		spot.y = ground if not is_nan(ground) else _hero.world_position().y
		thug.global_position = WorldOrigin.to_local(spot) + Vector3.UP * 0.2
		thug.setup(_hero, k, TAU * k / count)
		thug.frozen = true  # they stand there for the throw
		_gang.append(thug)


func _teleport(world_position: Vector3) -> void:
	var ground := _city.ground_height_at(world_position, 8.0)
	if not is_nan(ground):
		world_position.y = ground + 0.05
	_hero.global_position = WorldOrigin.to_local(world_position)
	_hero.velocity = Vector3.ZERO


func _teleport_next_to(scene_position: Vector3) -> void:
	_teleport(WorldOrigin.to_world(scene_position) + Vector3(1.6, 0.0, 0.0))


func _step(step_name: String, seconds: float, apply := Callable(), until := Callable()) -> Dictionary:
	return {name = step_name, seconds = seconds, apply = apply, until = until}
