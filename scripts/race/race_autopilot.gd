class_name RaceAutopilot
extends Node
## Flies a ring-race course by itself, for recording videos: ?race_demo=COURSE
## (a course id such as midtown, brooklyn, park or downtown; 1 means the
## first). It waits for the city around the hero to load, puts the hero in the
## air a little before the start beacon, flies into it and through every ring
## with the boost on (steering around buildings in the way), and keeps the
## camera behind. It prints "[race_demo] start frame N" and "[race_demo] finished
## TIME frame N" (frames drawn, to trim a recording's loading screen), and with ?race_demo_quit quits a few seconds after the finish.
## It drives the hero's input like the player does (before the hero's physics
## each tick), so the race itself runs exactly as for a player.

## How far before the start beacon the flight begins (m), and how high above
## its base.
const RUN_UP := 220.0
const RUN_UP_HEIGHT := 70.0
## Looks this far ahead for a building in the way (m).
const LOOK_AHEAD := 90.0
## Seconds to hold after the finish before quitting.
const HOLD := 7.0
## Gives up waiting for the city to load after this many real seconds.
const LOAD_TIMEOUT := 240.0

@export var race: RingRace
var course_id := ""

var _game: Game
var _phase := 0
var _wait := 0.0
var _hold := 0.0
var _yaw := 0.0
var _pitch := -0.15
var _avoid := 0.0


func _ready() -> void:
	process_physics_priority = -20  # before the hero, like PlayerInput
	set_process(true)


func _physics_process(delta: float) -> void:
	var hero := race.hero
	if _game == null:
		_game = race.get_parent() as Game
		if _game == null:
			return
		_game.player_input.process_mode = Node.PROCESS_MODE_DISABLED
	var course := race.course if race.course else _pick_course()
	match _phase:
		0:  # waiting for the city
			_wait += delta
			if not hero.frozen and (race.city == null or race.city.pending_count() == 0 or _wait > LOAD_TIMEOUT):
				_phase = 1
			return
		1:  # up in the air before the start
			var target := _pick_course()
			var back := (target.rings[0] - target.start)
			back.y = 0.0
			back = back.normalized()
			var from := target.start - back * RUN_UP + Vector3.UP * RUN_UP_HEIGHT
			_game.place_hero(from, atan2(back.x, back.z) + PI, false)
			hero.set_mode(&"Flight")
			hero.frozen = false
			_yaw = atan2(-back.x, -back.z)
			_phase = 2
			print("[race_demo] start frame %d" % Engine.get_frames_drawn())
			return
		2:
			_fly(hero, course, delta)


func _process(delta: float) -> void:
	if _phase != 2 or race == null:
		return
	var camera := _game.hero_camera
	var blend := 1.0 - exp(-3.0 * delta)
	camera.yaw = lerp_angle(camera.yaw, _yaw, blend)
	camera.pitch = lerpf(camera.pitch, _pitch, blend)


func _fly(hero: Hero, course: RaceCourse, delta: float) -> void:
	var input := hero.input
	var at := hero.world_position()
	if race.state == RingRace.State.FINISHED:
		input.clear()
		input.aim = hero.forward()
		_hold += delta
		if _hold == delta:
			print("[race_demo] finished %s frame %d" % [RingRace.format_time(float(race.result.time)), Engine.get_frames_drawn()])
		if _hold > HOLD and LaunchOptions.has("race_demo_quit"):
			get_tree().quit()
		return
	var target := race.next_ring_position() if race.state == RingRace.State.RACING else course.start + Vector3.UP * 25.0
	var aim := (target - at).normalized()
	# A building in the way: climb until the way's clear.
	var query := PhysicsRayQueryParameters3D.create(hero.global_position, hero.global_position + aim * LOOK_AHEAD, Hero.WORLD_LAYER)
	var blocked := not hero.get_world_3d().direct_space_state.intersect_ray(query).is_empty()
	_avoid = move_toward(_avoid, 1.0 if blocked else 0.0, delta * (4.0 if blocked else 1.5))
	aim = (aim + Vector3.UP * _avoid * 1.4).normalized()
	input.clear()
	input.aim = aim
	input.stick = Vector2(0.0, -1.0)
	input.sprint_held = true
	_yaw = atan2(-aim.x, -aim.z)
	_pitch = clampf(asin(aim.y) - 0.12, -0.6, 0.4)


func _pick_course() -> RaceCourse:
	for candidate in race.courses:
		if candidate.id == course_id:
			return candidate
	return race.courses[0]
