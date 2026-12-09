class_name RingRace
extends Node3D
## Rooftop ring races: time-trial courses of floating rings through the city
## (RaceCourse). Each course has a glowing start beacon, a tall beam of light
## you can see from afar. Fly, run, swing or speed into it and the clock
## starts (no countdown: leave at the speed you like); then fly through each
## ring in turn, the next one bright with a beam of its own and the two after
## it faint. The HUD (RaceHud) shows the timer, the next-ring arrow, the split
## at every ring against your personal best, and the finish time with a medal.
##
## Fastest time per course is kept in the settings ("race_bests": course id ->
## {time, splits}). The race stops (no time) on Backspace or a gamepad's Back
## button, when the hero is knocked out or taken elsewhere (Go to), when no ring
## has been passed for LEG_TIMEOUT seconds, or on flying into the start beacon
## again, which starts over.
##
## A ring counts when the hero's path in a physics tick crosses the ring's
## plane inside its radius, so even 190 m/s boosts can't skip one. All of it
## is worked out in world positions, so it survives floating-origin shifts.
##
## Co-op: nothing here moves; every player's own game times its own race. What
## others see is sent here over reliable RPCs (a start, each ring and the
## finish, a few messages a race): the HUD lists who's racing which course and
## how far along, and everyone's finish times, session by session, per course.
## Other players' heroes are shown by PlayerSync as ever.
##
## ?race_demo=COURSE (course id, or just 1 for the first) makes an autopilot
## fly a course for recording videos (RaceAutopilot).

## Emitted when a race starts, a ring is passed (`ring` counts from 1) and a
## race ends. `time` is zero unless it finished.
signal race_started(course: RaceCourse)
signal ring_passed(ring: int, time: float)
signal race_ended(course: RaceCourse, finished: bool, time: float)

enum State { IDLE, RACING, FINISHED }
## What a race message says (RPC).
enum Event { STARTED, RING, FINISHED, QUIT }

const BESTS_KEY := "race_bests"
const ACTION_QUIT := &"race_quit"
## A race ends with no time after this long without a ring (s).
const LEG_TIMEOUT := 75.0
## More than this in one physics tick means the hero was taken elsewhere (m).
const TELEPORT_DISTANCE := 800.0
## Leave the start beacon by this much more than its radius to be able to start
## (again), so finishing or quitting next to it doesn't start another race (m).
const REARM_DISTANCE := 40.0
## The finish stays on the screen for this long (s).
const RESULT_TIME := 9.0
## How far off a start's marker shows on the HUD, and its prompt (m).
const HINT_RANGE := 2500.0
const PROMPT_RANGE := 150.0
## Rings shown ahead, the next first.
const VISIBLE_AHEAD := 3
## Beacons further than this aren't drawn (m).
const START_SHOW_DISTANCE := 4000.0
## A ring with a building inside a sphere of this radius is lifted by LIFT_STEP,
## up to MAX_LIFTS times, as soon as its streets have loaded.
const CLEAR_RADIUS := 12.0
const LIFT_STEP := 20.0
const MAX_LIFTS := 16
## How often the rings near the race and its start look for buildings, and the
## start for the ground (s).
const RESOLVE_INTERVAL := 0.5
## Players who haven't been heard from this long aren't shown as racing (s).
const RIVAL_STALE := 120.0
const NOTICE_TIME := 6.0
const COLOR_NEXT := Color(0.25, 0.9, 1.0)
const COLOR_FINISH := Color(1.0, 0.8, 0.15)
const COLOR_START := Color(0.3, 1.0, 0.55)
const COLOR_FAR := Color(0.85, 0.95, 1.0)

@export var hero: Hero
## For the ground under a start and for lifting rings out of buildings; the
## race works without one (tests).
@export var city: CityStreamer

var courses: Array[RaceCourse] = []
var state := State.IDLE
var course: RaceCourse
## Seconds since the start, counted in physics ticks.
var elapsed := 0.0
## The ring to fly through next (an index into course.rings).
var next_ring := 0
## The time of each ring passed this race (s).
var splits := PackedFloat64Array()
## The saved best for the course being raced, as it was before this race:
## {time, splits}, or empty.
var best := {}
## Our time at the last ring against the best at it (s; NAN: none to compare).
var split_delta := NAN
## The last finish, for the HUD: {course, time, splits, delta (against the
## best before it; NAN: no best), best (new personal best), medal}.
var result := {}
var result_age := 0.0
## The nearest start in range (HINT_RANGE) while not racing, and how far it is.
var hint_course: RaceCourse
var hint_distance := INF
## Everyone's finishing times this visit: course id -> {player id: seconds}.
## Our own player id here is 0.
var board := {}
## Other players now racing: player id -> {course, ring, time, seen (msec)}.
var rivals := {}
## Short lines for the HUD: [text, color, msec when it goes].
var notices: Array = []

var _armed := true
var _leg := 0.0
var _prev_position := Vector3.INF
var _start_nodes := {}  # course id -> Node3D
var _slots: Array[Node3D] = []
var _materials := {}
var _ring_mesh: TorusMesh
var _resolved := {}  # course id -> PackedByteArray (1: the ring's place has been checked)
var _resolve_cooldown := 0.0
var _clear_query: PhysicsShapeQueryParameters3D
var _sounds := {}
var _players: Array[AudioStreamPlayer] = []
var _next_player := 0
var _pulse := 0.0


## Adds the "race_quit" action: Backspace and a gamepad's Back button. (Done in
## code, like the options menu's action, to keep the input map file alone.)
static func add_actions() -> void:
	if InputMap.has_action(ACTION_QUIT):
		return
	InputMap.add_action(ACTION_QUIT)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_BACKSPACE
	InputMap.action_add_event(ACTION_QUIT, key)
	var back := InputEventJoypadButton.new()
	back.button_index = JOY_BUTTON_BACK
	InputMap.action_add_event(ACTION_QUIT, back)


## "1:23.45" for a time in seconds, "--" for none.
static func format_time(seconds: float) -> String:
	if is_nan(seconds) or seconds < 0.0:
		return "--"
	var hundredths := int(roundf(seconds * 100.0))
	return "%d:%02d.%02d" % [hundredths / 6000, (hundredths / 100) % 60, hundredths % 100]


## A split's difference as "+1.2" or "-0.4".
static func format_delta(seconds: float) -> String:
	if is_nan(seconds):
		return ""
	return "%s%.1f" % ["+" if seconds >= 0.0 else "-", absf(seconds)]


## "Bronze", "Silver" or "Gold"; "" for none (see RaceCourse.medal).
static func medal_name(medal: int) -> String:
	return ["", "Bronze", "Silver", "Gold"][clampi(medal, 0, 3)]


static func medal_color(medal: int) -> Color:
	return [Color.WHITE, Color(0.8, 0.5, 0.25), Color(0.82, 0.86, 0.92), Color(1.0, 0.82, 0.2)][clampi(medal, 0, 3)]


func _ready() -> void:
	add_actions()
	# After the hero's own physics, so this tick's move is what's tested.
	process_physics_priority = 5
	courses = RaceCourse.all()
	for c in courses:
		var flags := PackedByteArray()
		flags.resize(c.rings.size())
		_resolved[c.id] = flags
	var sphere := SphereShape3D.new()
	sphere.radius = CLEAR_RADIUS
	_clear_query = PhysicsShapeQueryParameters3D.new()
	_clear_query.shape = sphere
	_clear_query.collision_mask = Hero.WORLD_LAYER
	_build_visuals()
	Net.player_left.connect(func(id: int) -> void: rivals.erase(id))
	Net.state_changed.connect(func() -> void:
		if not Net.is_online():
			rivals.clear())
	if LaunchOptions.has("race_demo"):
		var autopilot := RaceAutopilot.new()
		autopilot.name = "RaceAutopilot"
		autopilot.race = self
		autopilot.course_id = LaunchOptions.get_string("race_demo")
		add_child(autopilot)


func _unhandled_input(event: InputEvent) -> void:
	if state == State.RACING and event.is_action_pressed(ACTION_QUIT):
		quit_race("Race abandoned")
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if hero == null or hero.is_remote():
		return
	var at := hero.world_position()
	var jumped := _prev_position != Vector3.INF and at.distance_to(_prev_position) > TELEPORT_DISTANCE
	var before := _prev_position if _prev_position != Vector3.INF else at
	_prev_position = at
	_prune_rivals()
	if state == State.FINISHED:
		result_age += delta
		if result_age > RESULT_TIME:
			state = State.IDLE
	_resolve_cooldown -= delta
	if _resolve_cooldown <= 0.0:
		_resolve_cooldown = RESOLVE_INTERVAL
		_resolve(at)
	if hero.frozen:
		if state == State.RACING:
			quit_race("Race abandoned")
		return
	_update_arming_and_hint(at)
	if state == State.RACING:
		_race_tick(delta, before, at, jumped)
	elif _armed and hero.can_be_attacked():
		for candidate in courses:
			if candidate.in_start(at):
				start_race(candidate)
				break


## Starts racing a course from its start beacon, ending any race on.
func start_race(target: RaceCourse) -> void:
	course = target
	state = State.RACING
	elapsed = 0.0
	_leg = 0.0
	next_ring = 0
	splits = PackedFloat64Array()
	split_delta = NAN
	best = best_for(target.id)
	_armed = false
	result = {}
	_send(Event.STARTED, target.id, 0, 0.0)
	_play(&"start")
	notify("%s: go!" % target.title, COLOR_START)
	race_started.emit(target)


## Ends the race with no time (and says why).
func quit_race(reason: String) -> void:
	if state != State.RACING:
		return
	var ended := course
	state = State.IDLE
	_send(Event.QUIT, ended.id, next_ring, elapsed)
	_play(&"quit")
	notify(reason, Color(1.0, 0.5, 0.4))
	race_ended.emit(ended, false, 0.0)


## The saved best for a course: {time, splits}, or empty.
func best_for(course_id: String) -> Dictionary:
	var all = Settings.get_value(BESTS_KEY, {})
	if typeof(all) != TYPE_DICTIONARY or typeof(all.get(course_id)) != TYPE_DICTIONARY:
		return {}
	var saved: Dictionary = all[course_id]
	var target := _course(course_id)
	if target == null or not (saved.get("time") is float or saved.get("time") is int) or float(saved["time"]) <= 0.0:
		return {}
	var kept := PackedFloat64Array()
	if saved.get("splits") is Array and (saved["splits"] as Array).size() == target.rings.size():
		for value in saved["splits"]:
			kept.append(float(value))
	return {"time": float(saved["time"]), "splits": kept}


## Forgets every saved best (and this visit's board).
func clear_bests() -> void:
	Settings.set_value(BESTS_KEY, {})
	board.clear()


## The fastest finishing times on a course this visit, best first: [{name,
## time, you}], at most `count`.
func leaderboard(course_id: String, count := 4) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var times: Dictionary = board.get(course_id, {})
	for id: int in times:
		rows.append({"name": "You" if id == 0 else Net.player_name(id), "time": times[id], "you": id == 0})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)
	return rows.slice(0, count)


## Adds a line to the HUD for a few seconds.
func notify(text: String, color := Color(1.0, 0.9, 0.45)) -> void:
	notices.append([text, color, Time.get_ticks_msec() + int(NOTICE_TIME * 1000.0)])
	if notices.size() > 5:
		notices.pop_front()


## The lines to show now.
func current_notices() -> Array:
	var now := Time.get_ticks_msec()
	notices = notices.filter(func(notice: Array) -> bool: return notice[2] > now)
	return notices


## The running clock as the HUD shows it.
func elapsed_text() -> String:
	return format_time(elapsed)


## Where the next ring is (world position); INF when not racing.
func next_ring_position() -> Vector3:
	if state != State.RACING or next_ring >= course.rings.size():
		return Vector3.INF
	return course.rings[next_ring]


func _race_tick(delta: float, before: Vector3, at: Vector3, jumped: bool) -> void:
	elapsed += delta
	_leg += delta
	if jumped:
		quit_race("Race abandoned")
		return
	if hero.mode.name == &"KnockedOut":
		quit_race("Knocked out: race over")
		return
	if _leg > LEG_TIMEOUT:
		quit_race("Too slow: race over")
		return
	if _armed and course.in_start(at):
		start_race(course)  # back through the beacon: start again
		return
	var ring := course.rings[next_ring]
	var normal := course.normal(next_ring)
	var side_before := (before - ring).dot(normal)
	var side_after := (at - ring).dot(normal)
	if side_before == side_after or side_before * side_after > 0.0:
		return
	var fraction := side_before / (side_before - side_after)
	var crossing := before.lerp(at, fraction)
	# A little leeway past the ring's rim: the hero has a body.
	if crossing.distance_to(ring) > course.radius + 1.5:
		return
	var time := elapsed - (1.0 - fraction) * delta
	_pass_ring(time, ring, normal)


func _pass_ring(time: float, ring: Vector3, normal: Vector3) -> void:
	var index := next_ring
	splits.append(time)
	split_delta = NAN
	var saved_splits: PackedFloat64Array = best.get("splits", PackedFloat64Array())
	if index < saved_splits.size():
		split_delta = time - saved_splits[index]
	next_ring += 1
	_leg = 0.0
	_flash(ring, normal, index == course.rings.size() - 1)
	_send(Event.RING, course.id, next_ring, time)
	ring_passed.emit(next_ring, time)
	if next_ring >= course.rings.size():
		_finish(time)
	else:
		_play(&"ring", index)


func _finish(time: float) -> void:
	var saved_time: float = best.get("time", NAN)
	var new_best := is_nan(saved_time) or time < saved_time
	var medal := course.medal(time)
	result = {"course": course, "time": time, "splits": splits.duplicate(), "best": new_best,
		"delta": NAN if is_nan(saved_time) else time - saved_time, "medal": medal,
		"previous": saved_time}
	if new_best:
		var all = Settings.get_value(BESTS_KEY, {})
		if typeof(all) != TYPE_DICTIONARY:
			all = {}
		all[course.id] = {"time": time, "splits": Array(splits)}
		Settings.set_value(BESTS_KEY, all)
	var times: Dictionary = board.get(course.id, {})
	if not times.has(0) or time < times[0]:
		times[0] = time
	board[course.id] = times
	var ended := course
	state = State.FINISHED
	result_age = 0.0
	_send(Event.FINISHED, ended.id, ended.rings.size(), time)
	_play(&"finish")
	race_ended.emit(ended, true, time)


func _update_arming_and_hint(at: Vector3) -> void:
	hint_course = null
	hint_distance = INF
	var near_any := false
	for candidate in courses:
		var flat := Vector2(at.x - candidate.start.x, at.z - candidate.start.z).length()
		if flat < hint_distance:
			hint_distance = flat
			hint_course = candidate
		if flat < RaceCourse.START_RADIUS + REARM_DISTANCE:
			near_any = true
	if not near_any:
		_armed = true
	if hint_distance > HINT_RANGE or state == State.RACING:
		hint_course = null


## Looks for buildings inside the rings about to be shown (lifting those that
## are) and for the ground under the start.
func _resolve(at: Vector3) -> void:
	var aim: RaceCourse = course if state == State.RACING else hint_course
	if aim != null:
		var first := next_ring if state == State.RACING else 0
		for index in range(first, mini(first + VISIBLE_AHEAD + 1, aim.rings.size())):
			_settle_ring(aim, index)
	if city == null:
		return
	for candidate in courses:
		if Vector2(at.x - candidate.start.x, at.z - candidate.start.z).length() > HINT_RANGE:
			continue
		var probe := Vector3(candidate.start.x, candidate.start.y + 80.0, candidate.start.z)
		if city.has_collision_at(probe):
			var ground := city.ground_height_at(probe, 0.0)
			if not is_nan(ground):
				candidate.start.y = ground


func _settle_ring(target: RaceCourse, index: int) -> void:
	var flags: PackedByteArray = _resolved[target.id]
	if flags[index] == 1:
		return
	var position := target.rings[index]
	if city != null:
		if not city.has_collision_at(position):
			return
		var space := get_world_3d().direct_space_state
		for lift in MAX_LIFTS:
			_clear_query.transform = Transform3D(Basis.IDENTITY, WorldOrigin.to_local(position))
			if space.intersect_shape(_clear_query, 1).is_empty():
				break
			position.y += LIFT_STEP
		target.rings[index] = position
	flags[index] = 1
	_resolved[target.id] = flags


func _prune_rivals() -> void:
	var now := Time.get_ticks_msec()
	for id: int in rivals.keys():
		if now - int(rivals[id].seen) > RIVAL_STALE * 1000.0:
			rivals.erase(id)


func _course(course_id: String) -> RaceCourse:
	for candidate in courses:
		if candidate.id == course_id:
			return candidate
	return null


# --- Co-op -------------------------------------------------------------------


func _send(event: Event, course_id: String, ring: int, time: float) -> void:
	if not Net.is_online():
		return
	for id in Net.peers():
		_race_event.rpc_id(id, event, course_id, ring, time)


@rpc("any_peer", "call_remote", "reliable")
func _race_event(event: int, course_id: String, ring: int, time: float) -> void:
	var id := multiplayer.get_remote_sender_id()
	var target := _course(course_id)
	if target == null or event < 0 or event > Event.QUIT or ring < 0 or ring > target.rings.size() \
			or not is_finite(time) or time < 0.0 or time > 3600.0:
		return
	var name := Net.player_name(id)
	match event:
		Event.STARTED:
			rivals[id] = {"course": course_id, "ring": 0, "time": 0.0, "seen": Time.get_ticks_msec()}
			notify("%s started %s" % [name, target.title], COLOR_NEXT)
		Event.RING:
			rivals[id] = {"course": course_id, "ring": ring, "time": time, "seen": Time.get_ticks_msec()}
		Event.FINISHED:
			rivals.erase(id)
			var times: Dictionary = board.get(course_id, {})
			if not times.has(id) or time < times[id]:
				times[id] = time
			board[course_id] = times
			notify("%s finished %s in %s" % [name, target.title, format_time(time)], COLOR_FINISH)
		Event.QUIT:
			rivals.erase(id)


# --- Looks and sounds --------------------------------------------------------


func _process(delta: float) -> void:
	_pulse += delta
	_place_visuals()


func _build_visuals() -> void:
	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = RaceCourse.RING_RADIUS - 0.9
	_ring_mesh.outer_radius = RaceCourse.RING_RADIUS + 0.9
	_ring_mesh.rings = 40
	_ring_mesh.ring_segments = 8
	_materials[&"next"] = _material(COLOR_NEXT, 1.0, false)
	_materials[&"finish"] = _material(COLOR_FINISH, 1.0, false)
	_materials[&"far"] = _material(COLOR_FAR, 0.5, true)
	_materials[&"disc_next"] = _material(COLOR_NEXT, 0.16, true)
	_materials[&"disc_finish"] = _material(COLOR_FINISH, 0.2, true)
	_materials[&"beam_next"] = _material(COLOR_NEXT, 0.32, true, true)
	_materials[&"beam_finish"] = _material(COLOR_FINISH, 0.36, true, true)
	_materials[&"beam_start"] = _material(COLOR_START, 0.3, true, true)
	var disc := CylinderMesh.new()
	disc.top_radius = RaceCourse.RING_RADIUS
	disc.bottom_radius = RaceCourse.RING_RADIUS
	disc.height = 0.1
	disc.radial_segments = 32
	disc.rings = 1
	var beam := CylinderMesh.new()
	beam.top_radius = 0.9
	beam.bottom_radius = 0.9
	beam.height = 900.0
	beam.radial_segments = 8
	beam.rings = 1
	beam.cap_top = false
	beam.cap_bottom = false
	for k in VISIBLE_AHEAD:
		var slot := Node3D.new()
		slot.name = "Ring%d" % k
		slot.visible = false
		var ring := _instance(_ring_mesh, _materials[&"far"])
		ring.name = "Torus"
		slot.add_child(ring)
		var face := _instance(disc, _materials[&"disc_next"])
		face.name = "Disc"
		face.rotation = Vector3.ZERO
		slot.add_child(face)
		if k == 0:
			var pillar := _instance(beam, _materials[&"beam_next"])
			pillar.name = "Beam"
			pillar.top_level = false
			slot.add_child(pillar)
		add_child(slot)
		_slots.append(slot)
	var start_beam := CylinderMesh.new()
	start_beam.top_radius = RaceCourse.START_RADIUS
	start_beam.bottom_radius = RaceCourse.START_RADIUS
	start_beam.height = 260.0
	start_beam.radial_segments = 24
	start_beam.rings = 1
	start_beam.cap_top = false
	start_beam.cap_bottom = false
	var start_ring := TorusMesh.new()
	start_ring.inner_radius = RaceCourse.START_RADIUS - 0.8
	start_ring.outer_radius = RaceCourse.START_RADIUS + 0.8
	start_ring.rings = 40
	start_ring.ring_segments = 8
	for c in courses:
		var node := Node3D.new()
		node.name = "Start_" + c.id
		var column := _instance(start_beam, _materials[&"beam_start"])
		column.position.y = 130.0
		node.add_child(column)
		var base := _instance(start_ring, _materials[&"next"])
		base.name = "Base"
		node.add_child(base)
		var upper := _instance(start_ring, _materials[&"far"])
		upper.name = "Upper"
		node.add_child(upper)
		add_child(node)
		_start_nodes[c.id] = node
	for i in 3:
		var player := AudioStreamPlayer.new()
		player.bus = &"UI" if AudioServer.get_bus_index(&"UI") >= 0 else &"Master"
		player.volume_db = -7.0
		add_child(player)
		_players.append(player)


func _instance(mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


## An unlit, glowing material (it must read at night and from a kilometer off).
func _material(color: Color, alpha: float, blended: bool, additive := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if blended:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		if additive:
			material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return material


## Moves everything drawn to where it is in the scene now (the floating origin
## moves it, and it's world positions that are kept).
func _place_visuals() -> void:
	var at := hero.world_position() if hero else Vector3.ZERO
	for c in courses:
		var node: Node3D = _start_nodes[c.id]
		var flat := Vector2(at.x - c.start.x, at.z - c.start.z).length()
		node.visible = flat < START_SHOW_DISTANCE
		if not node.visible:
			continue
		node.global_position = WorldOrigin.to_local(c.start)
		var spin := _pulse * 0.8
		var upper := node.get_node("Upper") as Node3D
		upper.position.y = 7.0 + 2.0 * sin(_pulse * 2.0)
		upper.rotation.y = spin
		(node.get_node("Base") as Node3D).rotation.y = -spin
	var racing := state == State.RACING
	for k in VISIBLE_AHEAD:
		var slot := _slots[k]
		var index := next_ring + k
		slot.visible = racing and index < course.rings.size()
		if not slot.visible:
			continue
		var last := index == course.rings.size() - 1
		var normal := course.normal(index)
		slot.global_position = WorldOrigin.to_local(course.rings[index])
		slot.basis = Basis(Quaternion(Vector3.UP, normal))
		var pulse := 1.0 + 0.04 * sin(_pulse * 5.0) if k == 0 else 1.0
		slot.scale = Vector3.ONE * pulse
		var torus := slot.get_node("Torus") as MeshInstance3D
		var disc := slot.get_node("Disc") as MeshInstance3D
		torus.material_override = _materials[&"finish" if last else (&"next" if k == 0 else &"far")]
		disc.visible = k == 0
		disc.material_override = _materials[&"disc_finish" if last else &"disc_next"]
		if k == 0:
			var beam := slot.get_node("Beam") as MeshInstance3D
			beam.material_override = _materials[&"beam_finish" if last else &"beam_next"]
			# The beam stands straight up whatever the ring's tilt.
			beam.global_basis = Basis.IDENTITY


## A ring flashes and swells as it's passed.
func _flash(ring: Vector3, normal: Vector3, finish: bool) -> void:
	for n in 2:
		var flash := MeshInstance3D.new()
		flash.mesh = _ring_mesh
		var material := _material(COLOR_FINISH if finish else COLOR_NEXT, 1.0, true, true)
		flash.material_override = material
		flash.add_to_group("floating")  # (so an origin shift moves it too)
		add_child(flash)
		flash.global_position = WorldOrigin.to_local(ring)
		flash.basis = Basis(Quaternion(Vector3.UP, normal))
		var tween := flash.create_tween().set_parallel(true)
		var grow := 2.4 + float(n) * 1.4
		var time := 0.45 + 0.15 * n
		tween.tween_property(flash, "scale", Vector3.ONE * grow, time).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(material, "albedo_color:a", 0.0, time)
		tween.chain().tween_callback(flash.queue_free)


## Plays one of the tones (made the first time it's wanted); `index` raises a
## ring's pitch the further along the course.
func _play(kind: StringName, index := 0) -> void:
	if _players.is_empty() or DisplayServer.get_name() == "headless":
		return
	var key := StringName("%s%d" % [kind, mini(index, 8)])
	if not _sounds.has(key):
		_sounds[key] = _tone(kind, index)
	var player := _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	player.stream = _sounds[key]
	player.play()


## A short synthesized ding (a rising pair of notes), so no sound files are
## needed: ring tones climb a scale, the start rises, the finish is a chord
## arpeggio, a quit falls.
func _tone(kind: StringName, index: int) -> AudioStreamWAV:
	var rate := 22050
	var notes: Array[float] = []
	var spacing := 0.07
	var length := 0.32
	match kind:
		&"start":
			notes = [440.0, 660.0, 880.0]
			spacing = 0.08
		&"finish":
			notes = [523.25, 659.25, 783.99, 1046.5]
			spacing = 0.1
			length = 0.7
		&"quit":
			notes = [330.0, 247.0]
			spacing = 0.12
		_:
			var base := 660.0 * pow(1.122, float(index))  # two semitones a ring
			notes = [base, base * 1.5]
	var total := int((length + spacing * notes.size()) * rate)
	var data := PackedByteArray()
	data.resize(total * 2)
	for i in total:
		var t := float(i) / rate
		var value := 0.0
		for n in notes.size():
			var local := t - spacing * n
			if local < 0.0:
				continue
			var envelope := exp(-local * 9.0) * minf(local * 400.0, 1.0)
			value += sin(TAU * notes[n] * local) * envelope * 0.35
		data.encode_s16(i * 2, int(clampf(value, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	return stream
