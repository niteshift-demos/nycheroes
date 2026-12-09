extends Node
## Headless check on streamed NYC streets: all three dispatches, pursuit
## movement, the floating origin and results. A second game joins after a call
## goes out, defeats the owner's gang and sees the same clearance.
## Run: godot --headless --path . res://tests/crime_alerts_test.tscn -- --tiles=DIR
## Needs tools/signaling's npm packages. Use --port= to override port 8086.

const SignalingServer := preload("res://tests/signaling_server.gd")
const TEST_SCENE := "res://tests/crime_alerts_test.tscn"
const START := Vector3(420.0, 30.0, -220.0)
const SHIFT := Vector3(500.0, 0.0, 0.0)

var _game: Game
var _dispatch: CrimeDispatch
var _server := SignalingServer.new()
var _pid := 0
var _client_log := ""
var _client_report := false


func _ready() -> void:
	var port := LaunchOptions.get_string("port", "8086").to_int()
	LaunchOptions.set_default("signal", "ws://127.0.0.1:%d" % port)
	LaunchOptions.set_default("net", "enet")
	LaunchOptions.set_default("crimes", "0")
	_game = load("res://scenes/world.tscn").instantiate()
	add_child(_game)
	_game.player_input.process_mode = Node.PROCESS_MODE_DISABLED
	_game.encounters.max_gangs = 0
	_dispatch = _game.get_node("CrimeDispatch")
	var room := LaunchOptions.get_string("crime-peer")
	if room:
		Net.join(room)
		await _check_peer()
	else:
		_game.place_hero(START, 0.0, true)
		if await _check_local():
			await _check_room(port)


func _check_local() -> bool:
	if not _check(await _until(func() -> bool: return not _game.hero.frozen and _game.city.pending_count() == 0), "city loaded"):
		return false
	for kind in CrimeSites.TITLES.size():
		var start := _game.hero.world_position()
		if not _check(_dispatch.issue(kind), "dispatch issued for %s" % CrimeSites.TITLES[kind]):
			return false
		if not _check(await _until(func() -> bool: return not _dispatch.current.is_empty()), "received local dispatch"):
			return false
		var call := _dispatch.current
		var point: Vector3 = call.point
		var flat := Vector2(point.x - start.x, point.z - start.z).length()
		if not _check(flat >= CrimeSites.NEAR and flat <= CrimeSites.FAR and str(call.names).contains(" & "),
				"%s at %s, %.0f m away" % [CrimeSites.TITLES[kind], call.names, flat]):
			return false
		WorldOrigin.shift(SHIFT)
		await get_tree().physics_frame
		if not _check(point.is_equal_approx(_dispatch.waypoint()), "waypoint survived origin shift"):
			return false
		WorldOrigin.shift(-SHIFT)

		var street: Vector3 = call.direction
		_game.place_hero(point + street * 4.0 + Vector3.UP, 0.0)
		if kind == CrimeSites.Kind.CHASE:
			if not _check(await _until(_phase.bind(CrimeDispatch.Phase.PURSUIT)), "car chase began"):
				return false
			var lead := _dispatch.waypoint()
			await get_tree().create_timer(2.0).timeout
			if not _check(lead.distance_to(_dispatch.waypoint()) > 3.0, "car and waypoint moved along the lane"):
				return false

		if not _check(await _until(_phase.bind(CrimeDispatch.Phase.FIGHT)), "encounter spawned"):
			return false
		Combat.shockwave(WorldOrigin.to_local(point), 12.0, 1000.0, 16.0)
		if not _check(await _until(_phase.bind(CrimeDispatch.Phase.STOPPED)), "last thug down triggered Crime stopped"):
			return false
		if not _check(await _until(func() -> bool: return _dispatch.current.is_empty()), "result cleared"):
			return false
		_game.place_hero(START, 0.0, true)
		if not _check(await _until(func() -> bool: return not _game.hero.frozen), "returned to the starting street"):
			return false
	return true


func _check_room(port: int) -> void:
	if not _check(await _until(func() -> bool: return not _game.hero.frozen), "host is on the street"):
		return
	var problem := _server.start(port)
	if not problem.is_empty():
		_check(false, problem)
		return
	if not _check(await _until(_server.is_up), "signaling started"):
		return
	Net.host()
	if not _check(await _until(func() -> bool: return Net.is_online()), "room opened"):
		return
	if not _check(_dispatch.issue(CrimeSites.Kind.MUGGING), "issued a dispatch before the peer joined"):
		return
	_client_log = ProjectSettings.globalize_path("user://crime_alerts_peer.log")
	var args := ["--headless", "--log-file", _client_log, "--path", ProjectSettings.globalize_path("res://"),
		TEST_SCENE, "--", "--crime-peer=" + Net.room_code]
	args.append_array(OS.get_cmdline_user_args())
	_pid = OS.create_process(OS.get_executable_path(), args)
	if not _check(await _until(_phase.bind(CrimeDispatch.Phase.STOPPED), 35.0), "owner received the peer's hits and cleared the dispatch"):
		return
	if _check(await _until(func() -> bool: return _client_report), "late joiner reported the same clearance"):
		_finish(0)


func _check_peer() -> void:
	if not _check(await _until(_phase.bind(CrimeDispatch.Phase.REPORTED)), "late joiner received cross streets and waypoint"):
		return
	# The normal private-room join places the peer beside the host. Wait
	# for that placement to settle before moving the peer to the call.
	if not _check(await _until(func() -> bool:
		return not _game.hero.frozen and _game.hero.world_position().distance_to(START) < 30.0),
		"peer finished spawning next to the host"):
		return
	var point: Vector3 = _dispatch.current.point
	_game.place_hero(point + Vector3.UP, 0.0)
	if not _check(await _until(func() -> bool:
		return _phase(CrimeDispatch.Phase.FIGHT) and Combat.thugs.filter(func(t: Thug) -> bool: return t.puppet and not t.is_down()).size() == 2),
		"approaching as a peer spawned the owner's two thugs at %s" % point):
		return
	Combat.shockwave(WorldOrigin.to_local(point), 14.0, 1000.0, 16.0)
	if _check(await _until(_phase.bind(CrimeDispatch.Phase.STOPPED)), "peer saw Crime stopped after its own hit"):
		_report.rpc_id(Net.host_id)


@rpc("any_peer", "call_remote", "reliable")
func _report() -> void:
	_client_report = true


func _phase(expected: int) -> bool:
	return _dispatch.current.get("phase", -1) == expected


func _until(condition: Callable, seconds := 20.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if condition.call():
			return true
		await get_tree().physics_frame
	return false


func _check(ok: bool, message: String) -> bool:
	if ok:
		print("[crime test] ", message)
	else:
		push_error("[crime test] " + message)
		if not _client_log.is_empty():
			print(FileAccess.get_file_as_string(_client_log))
		_finish(1)
	return ok


func _finish(code: int) -> void:
	if _pid > 0 and OS.is_process_running(_pid):
		OS.kill(_pid)
	_server.stop()
	get_tree().quit(code)
