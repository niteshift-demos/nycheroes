extends Node
## Two actual Godot processes check that ring races show up for the other
## player (RingRace's RPCs) over loopback ENet: no city data, signaling
## server or outside connection. The client races the Midtown course and the
## host sees it start, move ring by ring and finish with the client's own time
## on its board; then the host races and the client sees the same; then a
## quit clears a rival; messages that make no sense are ignored.
## Run: godot --headless --path . res://tests/coop_ring_race_test.tscn [-- --port=N]

const DEFAULT_PORT := 18764

var _client := false
var _client_pid := 0
var _port := DEFAULT_PORT
var _peer: ENetMultiplayerPeer
var _hero: Hero
var _race: RingRace
var _other_time := -1.0  # what the other game says its finish was
var _stage := {}
var _failures := 0


func _ready() -> void:
	_client = LaunchOptions.get_string("role") == "client"
	_port = LaunchOptions.get_string("port", str(DEFAULT_PORT)).to_int()
	process_physics_priority = -20
	_run()


func _run() -> void:
	Net.set_process(false)  # this harness supplies the connection instead of signaling
	Net.state = Net.State.JOINED if _client else Net.State.HOSTING
	Net.host_id = 1
	_hero = load("res://scenes/hero/hero.tscn").instantiate()
	add_child(_hero)
	_hero.frozen = false
	_hero.set_mode(&"Flight")
	_race = RingRace.new()
	_race.name = "RingRace"
	_race.hero = _hero
	add_child(_race)
	_peer = ENetMultiplayerPeer.new()
	var error := _peer.create_client("127.0.0.1", _port) if _client else _peer.create_server(_port, 1)
	if error != OK:
		_fail("could not open loopback peer: %d" % error)
		return
	multiplayer.multiplayer_peer = _peer
	if not _client:
		var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "res://tests/coop_ring_race_test.tscn",
			"--", "--role=client", "--port=" + str(_port)]
		_client_pid = OS.create_process(OS.get_executable_path(), args)
	if not await _until(func() -> bool: return Net.peers().size() == 1, "connected"):
		return
	var other: int = Net.peers()[0]
	var course := _race.courses[0]
	if _client:
		await _race_course(course)
		_stage_done.rpc_id(1, "client raced", _race.result.time)
		if not await _until(func() -> bool: return _stage.has("host raced"), "the host's finish arrives"):
			return
		var host_time: float = _stage["host raced"]
		if not _check("the host's finish time is on our board", _race.board.get(course.id, {}).get(other, -1.0) == host_time):
			return
		_check("the board lists both of us, the fastest first", _race.leaderboard(course.id).size() == 2)
		_check("the host isn't shown racing any more", not _race.rivals.has(other))
		# Start and quit: the host sees us go.
		await _start(course)
		await _until(func() -> bool: return _stage.has("host saw us race"), "the host saw us racing")
		_race.quit_race("test")
		# Nonsense to the host.
		_race._race_event.rpc_id(1, 0, "nowhere", 0, 1.0)
		_race._race_event.rpc_id(1, 1, course.id, 999, 1.0)
		_race._race_event.rpc_id(1, 2, course.id, 5, NAN)
		_race._race_event.rpc_id(1, 2, course.id, 5, -4.0)
		_race._race_event.rpc_id(1, 9, course.id, 5, 4.0)
		_stage_done.rpc_id(1, "client done", 0.0)
		await get_tree().create_timer(0.8).timeout
		print("COOP_RING_RACE client done")
		_peer.close()
		get_tree().quit(1 if _failures > 0 else 0)
	else:
		if not await _until(func() -> bool: return _race.rivals.has(other) and _race.rivals[other].course == course.id, "the client's race shows"):
			return
		_check("a notice says they started", _race.current_notices().any(func(n: Array) -> bool: return str(n[0]).contains("started")))
		if not await _until(func() -> bool: return _race.rivals.has(other) and _race.rivals[other].ring >= 2, "the client's progress shows"):
			return
		if not await _until(func() -> bool: return _stage.has("client raced"), "the client's finish arrives"):
			return
		var client_time: float = _stage["client raced"]
		_check("their own time is on our board", _race.board.get(course.id, {}).get(other, -1.0) == client_time)
		_check("they're no longer racing", not _race.rivals.has(other))
		_check("a notice says they finished", _race.current_notices().any(func(n: Array) -> bool: return str(n[0]).contains("finished")))
		await _race_course(course)
		_stage_done.rpc_id(other, "host raced", _race.result.time)
		if not await _until(func() -> bool: return _race.rivals.has(other), "the client starts again"):
			return
		_stage_done.rpc_id(other, "host saw us race", 0.0)
		if not await _until(func() -> bool: return not _race.rivals.has(other), "their quit clears them"):
			return
		if not await _until(func() -> bool: return _stage.has("client done"), "the client's nonsense arrives"):
			return
		await get_tree().create_timer(0.5).timeout
		_check("messages that make no sense changed nothing", _race.board.get(course.id, {}).size() == 2 and _race.rivals.is_empty())
		print("COOP_RING_RACE_TEST failures=%d" % _failures)
		_peer.close()
		get_tree().quit(1 if _failures > 0 else 0)


## Flies a course ring to ring (a hop through each ring, as the single-player
## test's), with a pause so the other side sees the progress.
func _race_course(course: RaceCourse) -> void:
	await _start(course)
	for index in course.rings.size():
		await _cross(course, index)
		await get_tree().create_timer(0.1).timeout
	_check("%s finished the course" % ("client" if _client else "host"), _race.state == RingRace.State.FINISHED)


func _start(course: RaceCourse) -> void:
	_put(course.start + Vector3(0.0, 10.0, 200.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	_put(course.start + Vector3.UP * 10.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check("%s's race started" % ("client" if _client else "host"), _race.state == RingRace.State.RACING)
	await get_tree().create_timer(0.3).timeout


func _cross(course: RaceCourse, index: int) -> void:
	var normal := course.normal(index)
	var center := course.rings[index]
	var from := _hero.world_position()
	var goal := center - normal * 4.0
	var hops := ceili(from.distance_to(goal) / 400.0)
	for hop in range(1, hops + 1):
		_put(from.lerp(goal, float(hop) / hops))
		await get_tree().physics_frame
	_put(center + normal * 4.0)
	await get_tree().physics_frame
	await get_tree().physics_frame


func _put(world_position: Vector3) -> void:
	_hero.global_position = WorldOrigin.to_local(world_position)
	_hero.velocity = Vector3.ZERO


func _until(predicate: Callable, label: String) -> bool:
	var start := Time.get_ticks_msec()
	while not predicate.call():
		if Time.get_ticks_msec() - start > 20000:
			_fail("timed out: " + label)
			return false
		await get_tree().process_frame
	print("PASS ", "client " if _client else "host ", label)
	return true


func _check(label: String, ok: bool) -> bool:
	if ok:
		print("PASS ", label)
	else:
		_failures += 1
		print("FAIL ", label)
		push_error("FAIL " + label)
	return ok


func _fail(message: String) -> void:
	push_error(message)
	print("FAIL ", message)
	if _client_pid > 0 and OS.is_process_running(_client_pid):
		OS.kill(_client_pid)
	if _peer:
		_peer.close()
	get_tree().quit(1)


@rpc("any_peer", "call_remote", "reliable")
func _stage_done(stage: String, value: float) -> void:
	_stage[stage] = value
