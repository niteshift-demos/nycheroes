class_name CarryDemo
extends Node
## A scripted demo of super strength for recording videos (?carry_demo=1, or
## `-- --carry_demo=1` on desktop; CarryManager starts it). The hero stands in
## front of a car on the avenue (traffic stops for heroes), grabs it, carries
## it toward a gang and throws it; picks a knocked-out thug up and throws it
## at a second gang; then a bench at a third. Captions say what's happening.
## Prints "[demo] start" and "[demo] finished" for a recorder to follow, and
## "[demo] pause" / "[demo] resume" while the city loads (see DemoDirector).

const AVENUE := Vector3(0.485, 0.0, -0.875)
## A stretch of 6th Avenue with clear street (world meters; dropped onto it).
const START := Vector3(420.0, 30.0, -220.0)
## Gangs start this far ahead of the hero (m), and the throw starts at this range.
const GANG_DISTANCE := 27.0
const THROW_RANGE := 15.0

enum Stage { LOAD, FIND_CAR, APPROACH, GRAB, CARRY, THROW, AFTER_CAR, BODY_WALK, BODY_GRAB, BODY_CARRY, BODY_THROW,
		AFTER_BODY, PROP_WALK, PROP_GRAB, PROP_CARRY, PROP_THROW, AFTER_PROP, DONE }

var manager: CarryManager
var hero: Hero

var _game: Game
var _camera: ThirdPersonCamera
var _city: CityStreamer
var _encounters: EncounterDirector
var _traffic: Traffic
var _stage := Stage.LOAD
var _time := 0.0
var _settle := 1.0
var _caption: Label
var _gang: Array[Thug] = []
var _goal := Vector3.ZERO
var _look_yaw := 0.0
var _announced := false
var _grabbed := false


func _ready() -> void:
	process_physics_priority = -20  # before the hero reads its input
	_game = get_parent().get_parent() as Game
	_camera = _game.hero_camera
	_city = _game.city
	_encounters = _game.encounters
	_traffic = _game.get_node_or_null("Traffic") as Traffic
	_game.player_input.process_mode = Node.PROCESS_MODE_DISABLED
	_game.hud.visible = false
	_encounters.max_gangs = 0
	var crowd := _game.get_node_or_null("Crowd")
	if crowd:
		crowd.process_mode = Node.PROCESS_MODE_DISABLED
	_look_yaw = atan2(-AVENUE.x, -AVENUE.z)
	_game.place_hero(START, _look_yaw, true)
	_camera.yaw = _look_yaw
	_camera.pitch = -0.2
	_make_caption()
	# The prompt belongs to the HUD, which the demo hides: draw it on our own layer.
	for child in _game.hud.get_children():
		if child is CarryPrompt:
			child.reparent(_caption.get_parent())


func _physics_process(delta: float) -> void:
	hero.input.clear()
	hero.input.aim = _camera.aim_direction()
	_time += delta
	match _stage:
		Stage.LOAD:
			if hero.frozen or _city.pending_count() > 0 or _traffic == null or _traffic.car_count < 8:
				return
			_settle -= delta
			if _settle <= 0.0:
				print("[demo] start (frame %d)" % Engine.get_frames_drawn())
				_goto(Stage.FIND_CAR)
		Stage.FIND_CAR:
			if _time < 0.5:
				return
			_stand_before_a_car()
			_say("Super strength: grab a car off the street")
			_goto(Stage.APPROACH)
		Stage.APPROACH:
			if hero.frozen:
				return
			_walk_to(_goal, 1.0)
			if manager.prompt.ends_with("car") and _time > 1.0:
				_goto(Stage.GRAB)
			elif _time > 12.0:
				_goto(Stage.GRAB)
		Stage.GRAB:
			hero.input.grab_held = _time < 0.15
			if hero.mode.name == &"Carry":
				_say("Carry it overhead")
				_goto(Stage.CARRY)
				_spawn_gang(GANG_DISTANCE, 3)
			elif _time > 1.0:
				_goto(Stage.APPROACH)  # (missed: try again)
		Stage.CARRY:
			var thug := _nearest_standing()
			if _time > 1.5:
				_walk_toward(thug, 0.7)
			if thug and _time > 2.0 and _distance_to(thug) < THROW_RANGE or _time > 9.0:
				_say("...and throw it")
				_goto(Stage.THROW)
		Stage.THROW:
			_aim_at(_nearest_standing())
			hero.input.attack_held = _time > 0.5 and _time < 0.6
			if _time > 1.0 and _time < 1.1:
				_say("It knocks them flat")
			if _time > 4.5:
				_goto(Stage.AFTER_CAR)
		Stage.AFTER_CAR:
			if _time > 2.0:
				_say("Or pick up a knocked-out thug")
				_goto(Stage.BODY_WALK)
				_goal = _nearest_body_position()
		Stage.BODY_WALK:
			_walk_to(_goal, 1.0)
			if manager.prompt == "knocked-out thug" or _time > 6.0:
				_goto(Stage.BODY_GRAB)
		Stage.BODY_GRAB:
			hero.input.grab_held = _time < 0.15
			if hero.mode.name == &"Carry":
				_goto(Stage.BODY_CARRY)
				_spawn_gang(GANG_DISTANCE, 3)
			elif _time > 1.2:
				_goto(Stage.BODY_WALK)
		Stage.BODY_CARRY:
			var thug := _nearest_standing()
			if _time > 1.5:
				_walk_toward(thug, 0.7)
			if thug and _time > 2.0 and _distance_to(thug) < THROW_RANGE - 4.0 or _time > 9.0:
				_say("...and throw it at his friends")
				_goto(Stage.BODY_THROW)
		Stage.BODY_THROW:
			_aim_at(_nearest_standing())
			hero.input.attack_held = _time > 0.5 and _time < 0.6
			if _time > 4.0:
				_goto(Stage.AFTER_BODY)
		Stage.AFTER_BODY:
			if _time < 0.1:
				for thug in Combat.thugs:  # whoever is still standing goes down
					if not thug.is_down() and not thug.puppet:
						thug.take_hit(500.0, Vector3.UP * 4.0, true)
			if _time > 1.0:
				_say("Benches, hydrants and trash cans too")
				_goto(Stage.PROP_WALK)
				_goal = _nearest_prop_position()
		Stage.PROP_WALK:
			_walk_to(_goal, 1.0)
			if manager.prompt in ["bench", "hydrant", "trash can"] or _time > 8.0:
				_goto(Stage.PROP_GRAB)
		Stage.PROP_GRAB:
			hero.input.grab_held = _time < 0.15
			if hero.mode.name == &"Carry":
				_goto(Stage.PROP_CARRY)
				_spawn_gang(GANG_DISTANCE - 6.0, 3)
			elif _time > 1.2:
				_goto(Stage.PROP_WALK)
		Stage.PROP_CARRY:
			var thug := _nearest_standing()
			if _time > 1.0:
				_walk_toward(thug, 0.7)
			if thug and _time > 1.6 and _distance_to(thug) < THROW_RANGE - 5.0 or _time > 8.0:
				_goto(Stage.PROP_THROW)
		Stage.PROP_THROW:
			_aim_at(_nearest_standing())
			hero.input.attack_held = _time > 0.5 and _time < 0.6
			if _time > 4.5:
				_say("")
				_goto(Stage.AFTER_PROP)
		Stage.AFTER_PROP:
			if _time > 0.8:
				_goto(Stage.DONE)
				print("[demo] finished (frame %d)" % Engine.get_frames_drawn())
				if not Device.is_web():
					get_tree().quit()
	_steer_camera(delta)


func _goto(stage: Stage) -> void:
	_stage = stage
	_time = 0.0


## Puts the hero on the avenue ahead of a car, which stops for it.
func _stand_before_a_car() -> void:
	var best := -1
	var best_distance := INF
	var from := hero.world_position()
	for i in _traffic._highest + 1:
		if _traffic._path[i] == null or _traffic._grow[i] < 1.0 or _traffic._model[i] == CityTileDecoder.CAR_BUS \
				or _traffic._model[i] == CityTileDecoder.CAR_BOX_TRUCK:
			continue
		var distance := (_traffic._at[i] - from).length()
		if distance < best_distance and distance > 20.0:
			best_distance = distance
			best = i
	if best < 0:
		return
	var yaw: float = _traffic._yaw[best]
	var ahead := Vector3(sin(yaw), 0.0, cos(yaw))
	var spot: Vector3 = _traffic._at[best] + ahead * 22.0
	_look_yaw = atan2(ahead.x, ahead.z)  # the camera looks back at the car (+z is south: -forward)
	_game.place_hero(spot, _look_yaw, true)
	_goal = _traffic._at[best] + ahead * 2.0
	_camera.yaw = _look_yaw
	_camera.pitch = -0.2


func _spawn_gang(distance: float, count: int) -> void:
	var across := Vector3(AVENUE.z, 0.0, -AVENUE.x)
	var ahead := hero.forward()
	_gang.assign(_encounters.spawn_gang(hero.world_position() + ahead * distance, count, across))


func _nearest_standing() -> Thug:
	var best: Thug = null
	var best_distance := INF
	for thug in _gang:
		if is_instance_valid(thug) and not thug.is_down():
			var distance := _distance_to(thug)
			if distance < best_distance:
				best_distance = distance
				best = thug
	return best


func _distance_to(thug: Thug) -> float:
	return thug.global_position.distance_to(hero.global_position)


func _nearest_body_position() -> Vector3:
	var best := Vector3.INF
	var best_distance := INF
	for thug in Combat.thugs:
		if thug.is_down() and not thug.puppet and not thug.carried:
			var distance := thug.ground_position().distance_to(hero.global_position)
			if distance < best_distance:
				best_distance = distance
				best = WorldOrigin.to_world(thug.ground_position())
	return best if best != Vector3.INF else hero.world_position()


func _nearest_prop_position() -> Vector3:
	var best := hero.world_position() + hero.forward() * 3.0
	var best_distance := INF
	for tile in _city.near_tile_nodes(hero.world_position(), 80.0):
		for child in tile.get_children():
			var instance := child as MultiMeshInstance3D
			if instance == null or instance.name != CarryManager.SMALL_NAME or not instance.has_meta(CarryManager.PROPS_META):
				continue
			var data: PackedFloat32Array = instance.get_meta(CarryManager.PROPS_META)
			for i in data.size() / CarryManager.PROPS_STRIDE:
				var b := i * CarryManager.PROPS_STRIDE
				var type := int(data[b + 19] + 0.5)
				if data[b] <= 0.01 or (type != 8 and type != 5 and type != 11):
					continue
				var at := tile.global_transform * Vector3(data[b + 3], data[b + 7], data[b + 11])
				var distance := at.distance_to(hero.global_position)
				if distance < best_distance and distance > 4.0:
					best_distance = distance
					best = WorldOrigin.to_world(at)
	return best


## Runs toward a world position at `speed` of full stick.
func _walk_to(world: Vector3, speed: float) -> void:
	var offset := WorldOrigin.to_local(world) - hero.global_position
	offset.y = 0.0
	if offset.length() < 1.2:
		return
	var direction := offset.normalized()
	hero.input.move = direction
	hero.input.stick = Vector2(0.0, -speed)
	_look_yaw = atan2(-direction.x, -direction.z)


func _walk_toward(thug: Thug, speed: float) -> void:
	if thug:
		_walk_to(WorldOrigin.to_world(thug.global_position), speed)


func _aim_at(thug: Thug) -> void:
	if thug:
		hero.input.aim = (thug.body_center() - hero.global_position - Vector3.UP * 2.0).normalized()
		_look_yaw = atan2(-hero.input.aim.x, -hero.input.aim.z)


## The camera stays behind the hero's way, a little to the side, looking slightly down.
func _steer_camera(delta: float) -> void:
	_camera.yaw = lerp_angle(_camera.yaw, _look_yaw, 1.0 - exp(-3.0 * delta))
	_camera.pitch = lerpf(_camera.pitch, -0.22, 1.0 - exp(-3.0 * delta))


func _say(text: String) -> void:
	_caption.text = text
	_caption.modulate.a = 1.0 if text != "" else 0.0


func _make_caption() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_caption = Label.new()
	_caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_caption.offset_top = 40.0
	_caption.offset_bottom = 100.0
	_caption.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", 40)
	_caption.add_theme_color_override("font_outline_color", Color.BLACK)
	_caption.add_theme_constant_override("outline_size", 10)
	_caption.modulate.a = 0.0
	layer.add_child(_caption)
