extends Node
## Headless check that another player sees a civilian rescue in co-op: the
## host and a joined game (a second copy of this scene, over ENet through the
## signaling server) each have a hero, PlayerSync and a RescueDirector on the
## same made-up block (a 40 m building by a street; no city tiles). The host's
## hero rescues a civilian: the joined game must show a puppet of them on the
## ledge (where the host's is), falling, carried and cheering, and hear that
## the host rescued them. It then reports what it saw back to the host.
## Run: godot --headless --path . res://tests/rescue_coop_test.tscn [-- --port=8072]

const SignalingServer := preload("res://tests/signaling_server.gd")
const DEFAULT_PORT := 8072
const BUILDING := Vector3(0.0, 0.0, -80.0)
const SIZE := Vector3(40.0, 40.0, 30.0)
## How close the puppet must be to the real civilian on the ledge (m).
const TOLERANCE := 1.5

var _role := "host"
var _port := DEFAULT_PORT
var _room := ""
var _server := SignalingServer.new()
var _hero: Hero
var _players: PlayerSync
var _director: RescueDirector
var _time := 0.0
var _phase := 0
var _client_pid := 0
var _client_report: Array = []
var _problems := 0
## Client: what its puppet showed, the host's ledge position it saw, and
## whether the host's rescue was announced.
var _seen := {}
var _ledge_error := INF
var _heard_rescue := false
var _done_at := -1.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			_role = arg.trim_prefix("--role=")
		elif arg.begins_with("--port="):
			_port = int(arg.trim_prefix("--port="))
		elif arg.begins_with("--room="):
			_room = arg.trim_prefix("--room=")
	LaunchOptions.set_default("signal", "ws://127.0.0.1:%d" % _port)
	LaunchOptions.set_default("net", "enet")
	_box(Vector3(-300.0, -2.0, -300.0), Vector3(300.0, 0.0, 300.0))
	_box(BUILDING + Vector3(-SIZE.x * 0.5, 0.0, -SIZE.z * 0.5), BUILDING + Vector3(SIZE.x * 0.5, SIZE.y, SIZE.z * 0.5))
	_hero = load("res://scenes/hero/hero.tscn").instantiate()
	_hero.name = "Hero"
	add_child(_hero)
	_hero.global_position = Vector3(0.0 if _role == "host" else 6.0, 0.5, 0.0)
	_hero.frozen = false
	_players = PlayerSync.new()
	_players.name = "Players"
	_players.hero = _hero
	add_child(_players)
	_director = RescueDirector.new()
	_director.name = "Rescue"
	_director.hero = _hero
	_director.enabled = false
	add_child(_director)
	_director.peer_rescued.connect(func(_player: int) -> void: _heard_rescue = true)
	process_physics_priority = -20


func _physics_process(delta: float) -> void:
	_time += delta
	if _role == "host":
		_host(delta)
	else:
		_client()


func _host(_delta: float) -> void:
	match _phase:
		0:
			var problem := _server.start(_port)
			if problem:
				_fail(problem)
			_phase = 1
		1:
			if _server.is_up():
				Net.host()
				_phase = 2
		2:
			if Net.state == Net.State.HOSTING:
				var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"),
					"res://tests/rescue_coop_test.tscn", "--", "--role=client", "--room=" + Net.room_code, "--port=%d" % _port]
				_client_pid = OS.create_process(OS.get_executable_path(), args)
				_phase = 3
				_time = 0.0
		3:
			if Net.peers().size() == 1 and not _players.remote_heroes.is_empty():
				print("ok    the joined game's hero appears in ours")
				_time = 0.0
				_phase = 4
			elif _time > 40.0:
				_fail("the second game never joined")
				_finish()
		4:
			if _time > 2.0:  # (the other side has its copy of our hero by now)
				_director.trigger_now()
				_phase = 5
				_time = 0.0
		5:
			if _director.is_active() and _director.civilian.state == RescueCivilian.State.LEDGE:
				_phase = 6
				_time = 0.0
			elif _time > 30.0:
				_fail("no civilian appeared on the ledge")
				_finish()
		6:
			if _time > 1.5:  # long enough for the other game to show them on the ledge
				_director.ledge_left = 0.2
				_phase = 7
		7:
			var civilian := _director.civilian
			if civilian.state == RescueCivilian.State.FALLING and civilian.world_position.y < 30.0:
				_hero.velocity = Vector3.ZERO
				_hero.global_position = WorldOrigin.to_local(civilian.center()) + Vector3(0.0, -0.9, 1.0)
				_phase = 8
				_time = 0.0
		8:
			if _director.civilian.state == RescueCivilian.State.CARRIED and _time > 1.0:
				_hero.velocity = Vector3.ZERO
				_hero.global_position = WorldOrigin.to_local(_director.drop_zone.world_position) + Vector3(1.0, 0.5, 0.0)
				_phase = 9
				_time = 0.0
		9:
			if _director.rescued_count == 1:
				print("ok    the host rescued the civilian")
				_phase = 10
				_time = 0.0
			elif _time > 10.0:
				_fail("the host never handed the civilian over")
				_finish()
		10:
			if not _client_report.is_empty():
				_finish()
			elif _time > 20.0:
				_fail("the joined game never reported")
				_finish()


func _client() -> void:
	if _phase == 0:
		Net.join(_room)
		_phase = 1
	var puppet := _director.get_node_or_null("Puppet%d" % Net.host_id) as RescueCivilian
	if puppet:
		_seen[int(puppet.state)] = true
		if puppet.state == RescueCivilian.State.LEDGE and _ledge_error == INF:
			# Where the host's civilian stands: the ledge's inset from the roof's front edge.
			var edge := BUILDING.z + SIZE.z * 0.5
			_ledge_error = absf(puppet.world_position.y - SIZE.y) + absf(puppet.world_position.z - (edge - RescueDirector.EDGE_INSET))
	if _heard_rescue and _done_at < 0.0:
		_done_at = _time + 1.0
	if (_done_at > 0.0 and _time > _done_at) or _time > 50.0:
		set_physics_process(false)
		var lines: Array = []
		var failures := 0
		var states: Array = _seen.keys()
		states.sort()
		for wanted in [RescueCivilian.State.LEDGE, RescueCivilian.State.FALLING, RescueCivilian.State.CARRIED,
				RescueCivilian.State.CHEERING]:
			var ok: bool = _seen.has(int(wanted))
			lines.append("%s the puppet was %s" % ["ok   " if ok else "FAIL ", RescueCivilian.State.keys()[wanted]])
			failures += 0 if ok else 1
		var near := _ledge_error < TOLERANCE * 2.0
		lines.append("%s the puppet stood where the host's civilian did on the ledge (%.2f m off)" % ["ok   " if near else "FAIL ", _ledge_error])
		failures += 0 if near else 1
		lines.append("%s the host's rescue was announced" % ["ok   " if _heard_rescue else "FAIL "])
		failures += 0 if _heard_rescue else 1
		_report.rpc_id(Net.host_id, lines, failures)
		await get_tree().create_timer(1.0).timeout
		Net.leave()
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(1 if failures else 0)


@rpc("any_peer", "call_remote", "reliable")
func _report(lines: Array, failures: int) -> void:
	_client_report = [lines, failures]


func _finish() -> void:
	set_physics_process(false)
	print("joined player:")
	var failures := 0
	if _client_report.is_empty():
		print("  (no report)")
		failures = 1
	else:
		for line: String in _client_report[0]:
			print("  " + line)
		failures = int(_client_report[1])
	if _client_pid and OS.is_process_running(_client_pid):
		OS.kill(_client_pid)
	_server.stop()
	var total := _problems + failures
	print("rescue co-op test finished: %d problems" % total)
	get_tree().quit(1 if total else 0)


func _fail(text: String) -> void:
	_problems += 1
	print("FAIL  " + text)


func _box(from: Vector3, to: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = CityStreamer.COLLISION_LAYER
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = to - from
	shape.position = (from + to) * 0.5
	body.add_child(shape)
	add_child(body)
