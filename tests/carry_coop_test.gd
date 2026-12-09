extends Node
## Headless check of super strength in co-op, through the signaling server
## (like coop_test, over ENet on this machine): the host grabs a car out of
## traffic and throws it; the joined player sees the host's hero carrying (its
## mode), a copy of the car held over it, and the copy flying and landing.
## Run: godot --headless --path . res://tests/carry_coop_test.tscn [-- --port=8071 --tiles_url=...]

const SignalingServer := preload("res://tests/signaling_server.gd")
const DEFAULT_PORT := 8073
const AVENUE := Vector3(0.485, 0.0, -0.875)
const OPEN_AVENUE := Vector3(420.0, 3.0, -220.0)

var _role := "host"
var _port := DEFAULT_PORT
var _room := ""
var _server := SignalingServer.new()
var _world: Node
var _hero: Hero
var _city: CityStreamer
var _players: PlayerSync
var _traffic: Traffic
var _manager: CarryManager
var _steps: Array[Dictionary] = []
var _index := -1
var _time := 0.0
var _results: Array[String] = []
var _failures := 0
var _client_pid := 0
var _client_log := ""
var _client_report: Array = []
## (host) what the joined player has told us it saw.
var _seen_carry := false
var _seen_landing := false
var _host_done := false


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
	_world = load("res://scenes/world.tscn").instantiate()
	add_child(_world)
	for node_name in ["PlayerInput", "Crowd", "Encounters"]:
		_world.get_node(node_name).process_mode = Node.PROCESS_MODE_DISABLED
	_hero = _world.get_node("Hero")
	_city = _world.get_node("City")
	_players = _world.get_node("Players")
	_traffic = _world.get_node("Traffic")
	_manager = _world.get_node("CarryManager")
	process_physics_priority = -20
	_steps = _host_steps() if _role == "host" else _client_steps()


func _host_steps() -> Array[Dictionary]:
	return [
		_step("start the co-op server on port %d" % _port, 10.0, func(_i: HeroInput, first: bool) -> void:
			if first:
				var problem := _server.start(_port)
				if problem:
					_fail(problem),
			func() -> bool: return _server.is_up()),
		_step("host a game", 10.0, func(_i: HeroInput, first: bool) -> void:
			if first:
				Net.host(),
			func() -> bool: return Net.state == Net.State.HOSTING),
		_step("start a second game that joins", 40.0, func(_i: HeroInput, first: bool) -> void:
			if not first:
				return
			_client_log = ProjectSettings.globalize_path("user://carry_coop_client_%d.log" % _port)
			var args := ["--headless", "--log-file", _client_log, "--path", ProjectSettings.globalize_path("res://"),
				"res://tests/carry_coop_test.tscn", "--", "--role=client", "--room=" + Net.room_code]
			for arg in OS.get_cmdline_user_args():
				if not arg.begins_with("--role=") and not arg.begins_with("--room="):
					args.append(arg)
			_client_pid = OS.create_process(OS.get_executable_path(), args),
			func() -> bool: return Net.peers().size() == 1),
		_step("their hero appears next to ours; wait for traffic", 60.0, Callable(), func() -> bool:
			var other := _other_hero()
			return other != null and not _hero.frozen and not other.frozen and _city.pending_count() == 0 \
				and _traffic.car_count >= 3),
		_step("grab a car from traffic", 6.0, func(i: HeroInput, first: bool) -> void:
			if first:
				_stand_by_car()
			i.grab_held = _time > 0.5 and _time < 0.6,
			func() -> bool: return _hero.mode.name == &"Carry"),
		_step("they see us carrying it", 20.0, Callable(), func() -> bool: return _seen_carry),
		_step("throw it", 5.0, func(i: HeroInput, _first: bool) -> void:
			i.aim = AVENUE
			i.attack_held = _hero.mode.name == &"Carry" and _time > 0.3 and fmod(_time, 0.4) < 0.2,
			func() -> bool: return _time > 1.0 and _hero.mode.name == &"OnFoot"),
		_step("they see it fly and land", 20.0, Callable(), func() -> bool: return _seen_landing),
		_step("they report back", 20.0, func(_i: HeroInput, first: bool) -> void:
			if first:
				_finish_client.rpc(),
			func() -> bool: return not _client_report.is_empty()),
	]


func _client_steps() -> Array[Dictionary]:
	return [
		_step("join the host", 20.0, func(_i: HeroInput, first: bool) -> void:
			if first:
				Net.join(_room),
			func() -> bool: return Net.state == Net.State.JOINED),
		_step("see the host's hero carrying a car (a copy of it held over the copy)", 90.0, Callable(), func() -> bool:
			var other := _other_hero()
			if other == null or other.mode.name != &"Carry" or _manager._proxies.is_empty():
				return false
			var object: CarriedObject = _manager._proxies.values()[0]
			var overhead := object.global_position.y - other.global_position.y
			if object.kind == CarriedObject.Kind.CAR and object.state == CarriedObject.State.HELD and overhead > 1.0:
				_seen_carry_rpc.rpc_id(Net.host_id)
				return true
			return false),
		_step("see it fly and land", 30.0, Callable(), func() -> bool:
			if _manager._proxy_debris.is_empty() or not _manager._proxy_debris[0].is_resting():
				return false
			_seen_landing_rpc.rpc_id(Net.host_id)
			return true),
		_step("wait for the host to finish", 60.0, Callable(), func() -> bool: return _host_done),
	]


func _physics_process(delta: float) -> void:
	if _index < 0:
		_begin(0)
	var step := _steps[_index]
	var first := _time == 0.0
	_time += delta
	_hero.input.clear()
	if step.start.is_valid():
		step.start.call(_hero.input, first)
	var done: bool = step.until.call() if step.until.is_valid() else _time >= step.seconds
	if not done:
		if _time < step.seconds:
			return
		_fail("%s: timed out after %.0f s" % [step.name, step.seconds])
	else:
		_results.append("ok    %-70s %5.1f s" % [step.name, _time])
	if _index + 1 < _steps.size():
		_begin(_index + 1)
		return
	set_physics_process(false)
	_finish()


func _begin(index: int) -> void:
	_index = index
	_time = 0.0


func _finish() -> void:
	if _role == "client":
		_report.rpc_id(Net.host_id, _results, _failures)
		await get_tree().create_timer(1.0).timeout
		Net.leave()
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(1 if _failures else 0)
		return
	print("host:")
	for line in _results:
		print("  " + line)
	print("joined player:")
	for line: String in (_client_report[0] if _client_report.size() > 0 else ["(no report)"]):
		print("  " + line)
	var total: int = _failures + (int(_client_report[1]) if _client_report.size() > 1 else 1)
	if total and FileAccess.file_exists(_client_log):
		print("joined player's log:\n" + FileAccess.get_file_as_string(_client_log))
	if _client_pid and OS.is_process_running(_client_pid):
		OS.kill(_client_pid)
	_server.stop()
	print("carry co-op test finished: %d problems" % total)
	get_tree().quit(1 if total else 0)


func _fail(text: String) -> void:
	_failures += 1
	_results.append("FAIL  " + text)


func _other_hero() -> Hero:
	return _players.remote_heroes.values().front() if not _players.remote_heroes.is_empty() else null


func _stand_by_car() -> void:
	_hero.global_position = WorldOrigin.to_local(OPEN_AVENUE)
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
	var yaw: float = _traffic._yaw[best]
	var side := Vector3(cos(yaw), 0.0, -sin(yaw))
	var spot: Vector3 = _traffic._at[best] + side * (PropMeshes.CAR_SIZES[_traffic._model[best]].y * 0.5 + 1.2)
	var ground := _city.ground_height_at(spot, 8.0)
	spot.y = ground + 0.05 if not is_nan(ground) else spot.y
	_hero.global_position = WorldOrigin.to_local(spot)
	_hero.velocity = Vector3.ZERO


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


func _step(step_name: String, seconds: float, start := Callable(), until := Callable()) -> Dictionary:
	return {name = step_name, seconds = seconds, start = start, until = until}


@rpc("any_peer", "call_remote", "reliable")
func _seen_carry_rpc() -> void:
	_seen_carry = true


@rpc("any_peer", "call_remote", "reliable")
func _seen_landing_rpc() -> void:
	_seen_landing = true


@rpc("any_peer", "call_remote", "reliable")
func _finish_client() -> void:
	_host_done = true


@rpc("any_peer", "call_remote", "reliable")
func _report(results: Array, failures: int) -> void:
	_client_report = [results, failures]
