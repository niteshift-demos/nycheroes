class_name RescueDemo
extends Node
## ?rescue_demo=1 plays one civilian rescue by itself, for recording the
## video: the hero stands at Times Square, a civilian ends up on a rooftop
## ledge, the hero flies to them, catches them as they fall, carries them to
## the ambulance and hands them over. It drives the hero's input and the
## camera, like DemoDirector, but keeps the HUD (the alert, the markers and
## the toast are what's being shown). Prints "[demo] start" and
## "[demo] finished" so a recorder can follow; when recording with Godot's
## movie writer (`--write-movie`), the game quits then.

## 6th Avenue just north of Times Square (world meters; dropped onto the street).
const START := Vector3(420.0, 30.0, -220.0)
const AVENUE_YAW := 0.5  # facing up the avenue (radians; 0 is north)
const SETTLE_TIME := 1.5
## The ledge counts down from this (s): the video needn't wait the usual 12.
const LEDGE_SECONDS := 6.0
## The hero stops this far out from the ledge and waits for the slip (m).
const HOVER_DISTANCE := 14.0
const HOVER_BELOW := 10.0
## Carrying, the hero crosses the city this high above sea level (m): over
## every tower around Times Square.
const CRUISE_ALTITUDE := 420.0
## After the handover, this long to enjoy the cheer (s).
const CHEER_SECONDS := 4.5

enum Step { WAIT_CITY, WAIT_RESCUE, FLY_TO_LEDGE, CATCH, CARRY, CHEER, DONE }

@export var game: Game
@export var hero: Hero
@export var camera: ThirdPersonCamera
@export var city: CityStreamer
@export var director: RescueDirector

var step := Step.WAIT_CITY
var _time := 0.0
var _yaw := 0.0
var _pitch := -0.15
var _leg := 0  # carrying: 0 up over the roofs, 1 across them, 2 down onto the ambulance
var _side := 0.0  # extra yaw to see the hero from the side while carrying


func _ready() -> void:
	process_physics_priority = -20  # before the hero reads its input
	game.place_hero(START, AVENUE_YAW, true)
	_yaw = AVENUE_YAW
	camera.yaw = _yaw
	director.enabled = false  # started below, once the city is there
	var stats := game.hud.get_node_or_null("DebugLabel") as Control
	if stats:
		stats.visible = false  # (the video is of the rescue, not the numbers)


func _physics_process(delta: float) -> void:
	hero.input.clear()
	hero.input.aim = Vector3.FORWARD.rotated(Vector3.UP, _yaw)
	_time += delta
	if LaunchOptions.has("stats") and Engine.get_physics_frames() % 30 == 0:
		print("[demo] %s hero %s %s %s civilian %s" % [Step.keys()[step], hero.mode.name, hero.world_position().round(),
			hero.velocity.round(), RescueCivilian.State.keys()[director.civilian.state] if director.civilian else "-"])
	match step:
		Step.WAIT_CITY:
			if not hero.frozen and city.pending_count() == 0 and _time > SETTLE_TIME:
				print("[demo] start (frame %d)" % Engine.get_frames_drawn())
				director.trigger_now()
				_go(Step.WAIT_RESCUE)
		Step.WAIT_RESCUE:
			if director.is_active():
				director.ledge_left = LEDGE_SECONDS
				_go(Step.FLY_TO_LEDGE)
		Step.FLY_TO_LEDGE:
			_fly_to_ledge()
		Step.CATCH:
			_catch()
		Step.CARRY:
			_carry()
		Step.CHEER:
			if is_instance_valid(director.civilian):  # (the camera on the dancing civilian and the ambulance)
				_look(WorldOrigin.to_local(director.civilian.center()) - hero.global_position, -0.1)
				_side = lerpf(_side, 0.6, 0.05)
			hero.input.aim = Vector3.UP
			if _time > CHEER_SECONDS:
				_go(Step.DONE)
				print("[demo] finished (frame %d)" % Engine.get_frames_drawn())
				if OS.has_feature("movie"):
					get_tree().quit()


func _process(delta: float) -> void:
	var blend := 1.0 - exp(-3.0 * delta)
	camera.yaw = lerp_angle(camera.yaw, _yaw + _side, blend)
	camera.pitch = lerpf(camera.pitch, _pitch, blend)


func _go(next: Step) -> void:
	step = next
	_time = 0.0
	print("[demo] %s (frame %d)" % [Step.keys()[next], Engine.get_frames_drawn()])


func _fly_to_ledge() -> void:
	var civilian := director.civilian
	if not is_instance_valid(civilian):
		return
	_take_off()
	_side = lerpf(_side, 0.9, 0.05)
	var to := WorldOrigin.to_local(civilian.center()) - hero.global_position
	_look(to)
	if civilian.state != RescueCivilian.State.LEDGE:
		_go(Step.CATCH)
		return
	# Hold HOVER_DISTANCE out over the street from the ledge, level with it, so
	# the fall passes in front of the hero.
	var spot := WorldOrigin.to_local(civilian.center()) + _outward(civilian) * HOVER_DISTANCE + Vector3.DOWN * HOVER_BELOW
	var toward := spot - hero.global_position
	if toward.length() > 3.0:
		hero.input.aim = toward.normalized()
		hero.input.stick = Vector2(0.0, -1.0)
		hero.input.sprint_held = toward.length() > 30.0


## The level direction from a ledge civilian out over the street (what they
## face, and fall toward).
func _outward(civilian: RescueCivilian) -> Vector3:
	return Vector3(-sin(civilian.facing), 0.0, -cos(civilian.facing))


func _catch() -> void:
	var civilian := director.civilian
	if not is_instance_valid(civilian):
		return
	if civilian.state == RescueCivilian.State.CARRIED:
		_go(Step.CARRY)
		return
	_take_off()
	_side = lerpf(_side, 0.9, 0.05)
	if civilian.velocity.y > -14.0:
		_look(WorldOrigin.to_local(civilian.center()) - hero.global_position)
		return  # (wait for them to fall a little before swooping in)
	var target := WorldOrigin.to_local(civilian.center()) + civilian.velocity * 0.25
	var to := target - hero.global_position
	hero.input.aim = to.normalized()
	hero.input.stick = Vector2(0.0, -1.0)
	hero.input.sprint_held = to.length() > 8.0
	_look(to)


func _carry() -> void:
	var zone := director.drop_zone
	if director.civilian and director.civilian.state == RescueCivilian.State.CHEERING:
		_go(Step.CHEER)
		return
	if not is_instance_valid(zone):
		return
	_take_off()
	# Up over the roofs, along to above the ambulance, then straight down onto it.
	var above := WorldOrigin.to_local(zone.world_position)
	above.y = CRUISE_ALTITUDE
	var to := above - hero.global_position
	var across := Vector3(to.x, 0.0, to.z)
	if _leg == 0 and hero.global_position.y > above.y - 8.0:
		_leg = 1
	elif _leg == 1 and across.length() <= 6.0:
		_leg = 2
	hero.input.aim = [Vector3.UP, across.normalized(), (Vector3.DOWN + across * 0.1).normalized()][_leg]
	hero.input.stick = Vector2(0.0, -1.0)
	var height_above_zone := hero.world_position().y - zone.world_position.y
	hero.input.sprint_held = (_leg == 0 and above.y - hero.global_position.y > 170.0) \
			or (_leg == 1 and across.length() > 60.0) or (_leg == 2 and height_above_zone > 80.0)
	_look(across if _leg == 1 else Vector3.FORWARD.rotated(Vector3.UP, _yaw), -0.1 if _leg < 2 else -0.3)
	_side = lerpf(_side, 1.1, 0.02)


func _take_off() -> void:
	if hero.mode.name == &"OnFoot":
		hero.input.fly_toggle_pressed = true


## Points the camera along `direction`, level or tilted up and down to it
## (or by `pitch` when given).
func _look(direction: Vector3, pitch := NAN) -> void:
	var level := Vector2(direction.x, direction.z).length()
	_yaw = atan2(-direction.x, -direction.z)
	_pitch = clampf(atan2(direction.y, maxf(level, 0.1)), -0.5, 0.8) if is_nan(pitch) else pitch
