extends Node3D
## Headless test of pickup, occlusion, fast movement, floating origin, local
## saves and remote effects over ENet. The fixture provides collision without city files.
## Run: godot --headless --path . res://tests/landmark_hunt_test.tscn

const HERO_SCENE := preload("res://scenes/hero/hero.tscn")
const ID := "empire"

class FlatCity extends CityStreamer:
	func _ready() -> void:
		pass

	func has_collision_at(_world_position: Vector3) -> bool:
		return true

	func ground_height_at(_world_position: Vector3, _search_from := INF, _mask := COLLISION_LAYER) -> float:
		return 15.0


var _failed := false
var _hero: Hero
var _city: FlatCity
var _hunt: LandmarkHunt
var _facts: Array[String] = []
var _peer: ENetMultiplayerPeer
var _peer_reported := false
var _save_path := "user://landmark_hunt_test_%d.cfg" % OS.get_process_id()


func _ready() -> void:
	if LaunchOptions.has("client_port"):
		_connect_and_receive.call_deferred()
	else:
		_run.call_deferred()


func _run() -> void:
	Settings.use_file(_save_path)
	var at := LandmarkCatalog.world_position(ID)
	_check(LandmarkCatalog.SITES.size() == 50 and at.z > 1000.0 and at.y == 460.0, "50 sites and the Empire State projection")
	_city = FlatCity.new()
	add_child(_city)
	_hero = HERO_SCENE.instantiate()
	add_child(_hero)
	_hero.set_physics_process(false)
	_hero.frozen = false
	_move_to(at + Vector3.RIGHT * 20.0)
	_hunt = _start_hunt()
	await _ticks()
	_check(_hunt.token_nearby and _hunt.count() == 0, "nearby hint without collecting from 20 meters")

	WorldOrigin.shift(Vector3(1000.0, 0.0, -1500.0))
	var token: LandmarkToken = _hunt._tokens[ID]
	_check(WorldOrigin.to_world(token.global_position).is_equal_approx(at), "a live token stays at its world position through a shift")

	var wall := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.3, 4.0, 4.0)
	var shape := CollisionShape3D.new()
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	wall.global_position = WorldOrigin.to_local(at + Vector3.RIGHT)
	await _ticks()
	_move_to(at + Vector3.RIGHT * 1.8)
	await _ticks()
	_check(_hunt.count() == 0, "a solid wall blocks a pickup within reach")
	wall.queue_free()

	_move_to(at + Vector3.RIGHT * 3.1)
	await _ticks()
	_move_to(at - Vector3.RIGHT * 3.1)
	await _ticks()
	_check(_hunt.count() == 1 and _facts == ["Empire State Building"], "crossing between ticks earns one pickup and one fact")
	_move_to(at)
	await _ticks()
	_check(_hunt.count() == 1 and _facts.size() == 1, "standing inside a collected token cannot earn it again")

	_hunt.queue_free()
	await _ticks()
	Settings.use_file(_save_path)
	_hunt = _start_hunt()
	await _ticks()
	_check(_hunt.count() == 1 and not _hunt._tokens.has(ID), "reloading Settings restores the count and keeps the token gone")

	var park := LandmarkCatalog.world_position("times_square")
	park.y = 16.4
	_move_to(park + Vector3.RIGHT * 6.0)
	await _ticks(20)
	_check(_hunt._tokens.has("times_square"), "street token waits for the city surface")
	var before := _hunt.get_child_count()
	_hunt._show_remote_pickup(2, "times_square", park)
	_check(_hunt.get_child_count() == before + 1 and _hunt._tokens.has("times_square") and _hunt.count() == 1,
		"a peer pickup adds a burst and keeps our token and count")
	_hunt._show_remote_pickup(2, "times_square", park + Vector3.RIGHT * 7.0)
	_check(_hunt.get_child_count() == before + 1, "a peer cannot move a pickup effect off its landmark")

	DirAccess.remove_absolute(_save_path)
	await _send_to_peer(at)
	get_tree().quit(1 if _failed else 0)


func _start_hunt() -> LandmarkHunt:
	var hunt := LandmarkHunt.new()
	hunt.hero = _hero
	hunt.city = _city
	hunt.picked_up.connect(func(title: String, _fact: String) -> void: _facts.append(title))
	add_child(hunt)
	return hunt


func _move_to(world: Vector3) -> void:
	_hero.global_position = WorldOrigin.to_local(world - LandmarkHunt.HERO_CENTER)


func _ticks(count := 3) -> void:
	for i in count:
		await get_tree().physics_frame


func _check(condition: bool, description: String) -> void:
	if condition:
		print("OK: ", description)
	else:
		_failed = true
		push_error(description)


func _send_to_peer(at: Vector3) -> void:
	# Use an OS-assigned port so simultaneous headless runs can coexist.
	_peer = ENetMultiplayerPeer.new()
	if _peer.create_server(0, 1) != OK:
		_check(false, "open an ENet server")
		return
	_hunt.players = _attach_player_sync(false)
	_move_to(at + Vector3.RIGHT * 5.0)
	multiplayer.multiplayer_peer = _peer
	var port := _peer.host.get_local_port()
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"res://tests/landmark_hunt_test.tscn", "--", "--client_port=%d" % port]
	var pid := OS.create_process(OS.get_executable_path(), args)
	var connected := await _wait_for(func() -> bool:
		for copy: Hero in _hunt.players.remote_heroes.values():
			if copy.world_position().distance_to(at) < 20.0:
				return true
		return false)
	if connected:
		_hunt.players.send_landmark_pickup(ID, at)
	_check(connected and await _wait_for(func() -> bool: return _peer_reported),
		"production PlayerSync delivers a pickup burst over ENet without adding to the peer's count")
	_peer.close()
	if not _peer_reported and pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)


func _connect_and_receive() -> void:
	var at := LandmarkCatalog.world_position(ID)
	_city = FlatCity.new()
	add_child(_city)
	_hero = HERO_SCENE.instantiate()
	add_child(_hero)
	_hero.set_physics_process(false)
	_move_to(at + Vector3.LEFT * 8.0)
	var players := _attach_player_sync(true)
	_hunt = LandmarkHunt.new()
	_hunt.hero = _hero
	_hunt.city = _city
	_hunt.players = players
	_hunt.practice = true
	add_child(_hunt)
	players.landmark_pickup_seen.connect(func(_sender: int, id: String, world: Vector3) -> void:
		var effect := _hunt.get_child(0) as LandmarkToken
		if id == ID and world.is_equal_approx(at) and effect.burst and _hunt.count() == 0:
			_confirm_pickup.rpc_id(1))
	_peer = ENetMultiplayerPeer.new()
	var port := LaunchOptions.get_string("client_port").to_int()
	if _peer.create_client("127.0.0.1", port) != OK:
		get_tree().quit(1)
		return
	multiplayer.multiplayer_peer = _peer
	multiplayer.server_disconnected.connect(get_tree().quit)


func _attach_player_sync(client: bool) -> PlayerSync:
	Net.set_process(false)
	Net.state = Net.State.JOINED if client else Net.State.HOSTING
	Net.host_id = 1
	var players := PlayerSync.new()
	players.name = "Players"
	players.hero = _hero
	add_child(players)
	return players


func _wait_for(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 8000
	while not predicate.call():
		if Time.get_ticks_msec() >= deadline:
			return false
		await get_tree().process_frame
	return true


@rpc("any_peer", "call_remote", "reliable")
func _confirm_pickup() -> void:
	_peer_reported = true
