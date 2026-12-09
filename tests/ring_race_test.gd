extends Node
## Headless check of the ring races (scripts/race/): the courses' data, a race
## starting at its beacon, flying a course end to end with real flight (the
## clock, splits, finish, personal best saved and not beaten by a slower
## run, the medal), rings missed outside their radius, a race surviving a
## floating-origin shift, and each way a race ends (Backspace, being knocked
## out, taken elsewhere, too slow, flying into the beacon again). No city
## tiles needed: rings are tested on the hero's path alone. Co-op is
## coop_ring_race_test.
## Run: godot --headless --path . res://tests/ring_race_test.tscn

var _world: Game
var _hero: Hero
var _race: RingRace
var _failures := 0
var _checks := 0
var _passed_rings := 0


func _ready() -> void:
	process_physics_priority = -20  # before the hero each tick: scripted input is used at once
	_world = load("res://scenes/world.tscn").instantiate()
	add_child(_world)
	_world.set_physics_process(false)  # (Game would unfreeze the hero as soon as tiles are there)
	_world.get_node("PlayerInput").process_mode = Node.PROCESS_MODE_DISABLED
	_world.get_node("Crowd").process_mode = Node.PROCESS_MODE_DISABLED
	_world.get_node("Encounters").process_mode = Node.PROCESS_MODE_DISABLED
	_hero = _world.get_node("Hero")
	_race = _world.get_node("RingRace")
	_run()


func _run() -> void:
	await get_tree().physics_frame
	_hero.frozen = false  # (no city here to wait for)
	_hero.set_mode(&"Flight")
	_race.ring_passed.connect(func(_ring: int, _time: float) -> void: _passed_rings += 1)
	var race_hud := _world.get_node("HUD/RaceHud") as RaceHud
	_check("the race HUD covers the screen", race_hud.size == get_viewport().get_visible_rect().size and race_hud.race == _race)
	_test_data()
	_test_formats()
	await _test_bad_saved_bests()
	await _test_start_and_miss()
	await _test_ending_ways()
	await _test_origin_shift()
	await _test_flight_and_best()
	print("RING_RACE_TEST %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _test_data() -> void:
	var courses := RaceCourse.all()
	_check("four courses", courses.size() == 4)
	var ids := {}
	for course in courses:
		ids[course.id] = true
		var label := course.id
		_check("%s: rings and a title" % label, course.rings.size() >= 5 and course.title != "" and course.blurb != "")
		_check("%s: a route of 1-10 km" % label, course.length() > 1000.0 and course.length() < 10000.0)
		_check("%s: every ring is in the sky over the city" % label, _all_sane(course))
		var previous := course.start
		var spacing_ok := true
		for ring in course.rings:
			var gap := previous.distance_to(ring)
			spacing_ok = spacing_ok and gap > 80.0 and gap < 2500.0
			previous = ring
		_check("%s: rings 80 m to 2.5 km apart" % label, spacing_ok)
		_check("%s: the start isn't where the hero spawns" % label,
			Vector2(course.start.x, course.start.z).distance_to(Vector2(Game.DEFAULT_SPAWN.x, Game.DEFAULT_SPAWN.z)) > 100.0)
		_check("%s: the start's beacon holds its own centre" % label, course.in_start(course.start + Vector3.UP * 5.0)
			and not course.in_start(course.start + Vector3(40.0, 5.0, 0.0)))
		_check("%s: medals rise with speed" % label, course.medal(course.length() / 30.0) == 0
			and course.medal(course.length() / 90.0) == 2 and course.medal(course.length() / 130.0) == 3)
	_check("unique course ids", ids.size() == courses.size())
	var brooklyn := RaceCourse.find("brooklyn")
	var tower := Geo.to_world(40.7072684, -73.9983348)
	_check("the Brooklyn Bridge course goes over the Manhattan tower",
		Vector2(brooklyn.rings[1].x - tower.x, brooklyn.rings[1].z - tower.z).length() < 5.0)
	var midtown := RaceCourse.find("midtown")
	var normal := midtown.normal(0)
	_check("ring normals are unit vectors", absf(normal.length() - 1.0) < 0.001
		and absf(midtown.normal(midtown.rings.size() - 1).length() - 1.0) < 0.001)
	_check("an unknown course isn't found", RaceCourse.find("nowhere") == null)


func _all_sane(course: RaceCourse) -> bool:
	for ring in course.rings:
		if not ring.is_finite() or ring.y < 20.0 or ring.y > 700.0 or ring.length() > 20000.0:
			return false
	return true


func _test_formats() -> void:
	_check("format_time", RingRace.format_time(83.456) == "1:23.46" and RingRace.format_time(5.0) == "0:05.00"
		and RingRace.format_time(NAN) == "--" and RingRace.format_time(600.0) == "10:00.00")
	_check("format_delta", RingRace.format_delta(1.24) == "+1.2" and RingRace.format_delta(-0.44) == "-0.4"
		and RingRace.format_delta(NAN) == "")
	_check("medal names", RingRace.medal_name(3) == "Gold" and RingRace.medal_name(0) == "")


func _test_bad_saved_bests() -> void:
	for junk in ["text", 5, {"midtown": "fast"}, {"midtown": {"time": -3.0}}, {"midtown": {"time": 40.0, "splits": [1.0]}}]:
		Settings.set_value(RingRace.BESTS_KEY, junk)
		var best := _race.best_for("midtown")
		var ok: bool = best.is_empty() if not (junk is Dictionary and junk.get("midtown") is Dictionary and junk["midtown"].get("time", 0) > 0) \
			else (best.time == 40.0 and best.splits.is_empty())
		_check("saved bests that make no sense are ignored (%s)" % str(junk), ok)
	Settings.set_value(RingRace.BESTS_KEY, {})
	await get_tree().physics_frame


func _test_start_and_miss() -> void:
	var course := RaceCourse.find("midtown")
	var race_course := _race.courses[0]
	_put(race_course.start + Vector3(100.0, 40.0, 0.0))
	await _ticks(3)
	_check("no race away from the beacon", _race.state == RingRace.State.IDLE)
	_check("the nearest start is the hint", _race.hint_course == race_course and _race.hint_distance < 105.0)
	_put(race_course.start + Vector3(0.0, 10.0, 0.0))
	await _ticks(2)
	_check("flying into the beacon starts the race", _race.state == RingRace.State.RACING and _race.course == race_course)
	_check("the clock runs", _race.elapsed > 0.0)
	var started_at := _race.elapsed
	await _ticks(10)
	_check("the clock counts physics ticks", absf((_race.elapsed - started_at) - 10.0 / Engine.physics_ticks_per_second) < 0.02)
	# Across the first ring's plane well outside its radius: a miss.
	await _cross(race_course, 0, Vector3.UP * 40.0)
	_check("a ring missed by 40 m doesn't count", _race.next_ring == 0 and _race.splits.is_empty())
	await _cross(race_course, 0, Vector3.UP * (race_course.radius - 3.0))
	_check("a ring crossed near its rim counts", _race.next_ring == 1 and _race.splits.size() == 1)
	_check("rings can't be skipped: ring 3 before ring 2 doesn't count", await _cross_skip(race_course))
	_check("the split is the crossing's time", _race.splits[0] > 0.0 and _race.splits[0] <= _race.elapsed)
	_check("the ring_passed signal fired", _passed_rings == 1)
	_check("course %s is still racing" % course.id, _race.state == RingRace.State.RACING)
	_race.quit_race("test")


func _cross_skip(race_course: RaceCourse) -> bool:
	var before := _race.next_ring
	await _cross(race_course, 3, Vector3.ZERO)
	return _race.next_ring == before


func _test_ending_ways() -> void:
	var race_course := _race.courses[0]
	# Backspace.
	_put(race_course.start + Vector3.UP * 10.0)
	await _ticks(2)
	_check("(a race starts again)", _race.state == RingRace.State.RACING)
	var key := InputEventAction.new()
	key.action = RingRace.ACTION_QUIT
	key.pressed = true
	_race._unhandled_input(key)
	_check("Backspace abandons the race", _race.state == RingRace.State.IDLE and _race.result.is_empty())
	_check("quitting next to the beacon doesn't start another race", await _still_idle_in_beacon(race_course))
	# Away, then back in: it starts again.
	_put(race_course.start + Vector3(150.0, 30.0, 0.0))
	await _ticks(2)
	_put(race_course.start + Vector3.UP * 10.0)
	await _ticks(2)
	_check("leaving the beacon and returning starts a race", _race.state == RingRace.State.RACING)
	# Through the beacon again: a restart.
	await _ticks(30)
	var before := _race.elapsed
	_put(race_course.start + Vector3(150.0, 30.0, 0.0))
	await _ticks(2)
	_put(race_course.start + Vector3.UP * 10.0)
	await _ticks(2)
	_check("flying into the beacon again restarts the clock", _race.state == RingRace.State.RACING and _race.elapsed < before)
	# Knocked out.
	_hero.set_mode(&"KnockedOut")
	await _ticks(2)
	_check("being knocked out ends the race", _race.state == RingRace.State.IDLE)
	_hero.set_mode(&"Flight")
	# Taken elsewhere (the Go to box).
	_put(race_course.start + Vector3(300.0, 30.0, 0.0))
	await _ticks(2)
	_put(race_course.start + Vector3.UP * 10.0)
	await _ticks(2)
	_put(race_course.start + Vector3(6000.0, 100.0, 0.0))
	await _ticks(2)
	_check("being taken across the city ends the race", _race.state == RingRace.State.IDLE)
	# Too slow.
	_put(race_course.start + Vector3.UP * 10.0)
	await _ticks(2)
	_race._leg = RingRace.LEG_TIMEOUT + 1.0
	await _ticks(2)
	_check("75 seconds without a ring ends the race", _race.state == RingRace.State.IDLE)
	# Frozen (placed by the host).
	_put(race_course.start + Vector3(300.0, 30.0, 0.0))
	await _ticks(2)
	_put(race_course.start + Vector3.UP * 10.0)
	await _ticks(2)
	_hero.frozen = true
	await _ticks(2)
	_hero.frozen = false
	_check("being held in place (placed elsewhere) ends the race", _race.state == RingRace.State.IDLE)


func _still_idle_in_beacon(race_course: RaceCourse) -> bool:
	_put(race_course.start + Vector3.UP * 12.0)
	await _ticks(5)
	return _race.state == RingRace.State.IDLE


func _test_origin_shift() -> void:
	var race_course := _race.courses[0]
	_put(race_course.start + Vector3(300.0, 30.0, 0.0))
	await _ticks(2)
	_put(race_course.start + Vector3.UP * 10.0)
	await _ticks(2)
	_check("(racing)", _race.state == RingRace.State.RACING)
	await _cross(race_course, 0, Vector3.ZERO)
	var world_before := _hero.world_position()
	WorldOrigin.shift(Vector3(1000.0, 0.0, -500.0))
	_check("the shift moved the scene, not the hero's world position",
		_hero.world_position().distance_to(world_before) < 0.01)
	await _cross(race_course, 1, Vector3.ZERO)
	_check("rings still count after a floating-origin shift", _race.next_ring == 2)
	WorldOrigin.shift(Vector3(-1000.0, 0.0, 500.0))
	_race.quit_race("test")


## Flies the Midtown course with the real flight mode, steering at each ring.
func _test_flight_and_best() -> void:
	var race_course := _race.courses[0]
	_passed_rings = 0
	# A fast saved best, which this flight can't beat.
	Settings.set_value(RingRace.BESTS_KEY, {race_course.id: {"time": 5.0, "splits": [1.0, 2.0, 3.0, 4.0, 5.0]}})
	_put(race_course.start + Vector3(0.0, 60.0, 200.0))
	_hero.velocity = Vector3.ZERO
	var seen_split_delta := false
	var seconds := 0.0
	while _race.state != RingRace.State.FINISHED and seconds < 150.0:
		var target := race_course.start + Vector3.UP * 20.0 if _race.state == RingRace.State.IDLE else _race.next_ring_position()
		var input := _hero.input
		input.clear()
		input.aim = (target - _hero.world_position()).normalized()
		input.stick = Vector2(0.0, -1.0)
		input.sprint_held = true
		await get_tree().physics_frame
		seconds += 1.0 / Engine.physics_ticks_per_second
		seen_split_delta = seen_split_delta or not is_nan(_race.split_delta)
	_hero.input.clear()
	_check("a flight through every ring finishes the race (%.1f s flown)" % seconds, _race.state == RingRace.State.FINISHED)
	if _race.state != RingRace.State.FINISHED:
		return
	var result := _race.result
	_check("every ring signalled", _passed_rings == race_course.rings.size())
	_check("the splits only grow", _race.splits.size() == race_course.rings.size() and _increasing(_race.splits))
	_check("the finish is the last split", is_equal_approx(result.time, _race.splits[_race.splits.size() - 1]))
	_check("a time of a fast flight: %s over %.1f km" % [RingRace.format_time(result.time), race_course.length() / 1000.0],
		result.time > 8.0 and result.time < 120.0)
	_check("the splits were compared with the saved best", seen_split_delta)
	_check("a slower time isn't a new best", not result.best and result.delta > 0.0 and _race.best_for(race_course.id).time == 5.0)
	_check("it's on this visit's board", _race.leaderboard(race_course.id).size() == 1 and _race.leaderboard(race_course.id)[0].you)
	# Now a first time: fly again with no saved best.
	Settings.set_value(RingRace.BESTS_KEY, {})
	_race.state = RingRace.State.IDLE
	_put(race_course.start + Vector3(0.0, 60.0, 200.0))
	seconds = 0.0
	while _race.state != RingRace.State.FINISHED and seconds < 150.0:
		var target2 := race_course.start + Vector3.UP * 20.0 if _race.state == RingRace.State.IDLE else _race.next_ring_position()
		var input2 := _hero.input
		input2.clear()
		input2.aim = (target2 - _hero.world_position()).normalized()
		input2.stick = Vector2(0.0, -1.0)
		input2.sprint_held = true
		await get_tree().physics_frame
		seconds += 1.0 / Engine.physics_ticks_per_second
	_check("a first time is a new best, and is saved", _race.state == RingRace.State.FINISHED and _race.result.best
		and is_equal_approx(_race.best_for(race_course.id).time, _race.result.time)
		and _race.best_for(race_course.id).splits.size() == race_course.rings.size())
	_check("the board keeps the fastest of the visit", _race.leaderboard(race_course.id)[0].time <= _race.result.time + 0.001)
	_hero.input.clear()


func _increasing(values: PackedFloat64Array) -> bool:
	for i in values.size() - 1:
		if values[i + 1] <= values[i]:
			return false
	return true


## Puts the hero at a world position for the next tick.
func _put(world_position: Vector3) -> void:
	_hero.global_position = WorldOrigin.to_local(world_position)
	_hero.velocity = Vector3.ZERO


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


## Moves the hero across ring `index`'s plane in two ticks, `offset` from the
## ring's centre.
func _cross(race_course: RaceCourse, index: int, offset: Vector3) -> void:
	var normal := race_course.normal(index)
	var center := race_course.rings[index] + offset
	# In hops of under 400 m: more in a tick would look like being taken elsewhere.
	var from := _hero.world_position()
	var goal := center - normal * 4.0
	var hops := ceili(from.distance_to(goal) / 400.0)
	for hop in range(1, hops + 1):
		_put(from.lerp(goal, float(hop) / hops))
		await get_tree().physics_frame
	_put(center + normal * 4.0)
	await get_tree().physics_frame
	await get_tree().physics_frame


func _check(label: String, ok: bool) -> void:
	_checks += 1
	if ok:
		print("PASS ", label)
	else:
		_failures += 1
		print("FAIL ", label)
		push_error("FAIL " + label)
