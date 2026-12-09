extends Node
## Two actual Godot processes check, over loopback ENet and the production
## PlayerSync, that a player's XP level reaches the other player: it shows on
## the copy of their hero (the level and the name tag's "LV n"), the level
## they arrive with makes no level-up burst, and a later level-up does. No
## city data, signaling service or external connection (like
## customization_coop_test).
## Run: godot --headless --path . res://tests/hero_xp_coop_test.tscn
var _client := false
var _client_pid := 0
var _peer: ENetMultiplayerPeer
var _players: PlayerSync
var _hero: Hero
var _reports := {}
var _port := 18764


func _ready() -> void:
	_client = LaunchOptions.get_string("role") == "client"
	_port = LaunchOptions.get_string("port", str(_port)).to_int()
	_run()


func _run() -> void:
	Net.set_process(false)  # this harness supplies the connection instead of signaling
	Net.state = Net.State.JOINED if _client else Net.State.HOSTING
	Net.host_id = 1
	_hero = load("res://scenes/hero/hero.tscn").instantiate()
	_hero.frozen = true
	add_child(_hero)
	var progress := HeroProgress.attach(_hero)
	# The host arrives at level 3, the client at level 2.
	progress.award_xp(HeroProgress.xp_to_reach(2 if _client else 3), "")
	_players = PlayerSync.new()
	_players.name = "Players"
	_players.hero = _hero
	add_child(_players)
	_peer = ENetMultiplayerPeer.new()
	var error := _peer.create_client("127.0.0.1", _port) if _client else _peer.create_server(_port, 1)
	if error != OK:
		_fail("could not open loopback peer: %d" % error)
		return
	multiplayer.multiplayer_peer = _peer
	if not _client:
		var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "res://tests/hero_xp_coop_test.tscn", "--", "--role=client", "--port=" + str(_port)]
		_client_pid = OS.create_process(OS.get_executable_path(), args)
	if not await _until(func() -> bool: return _players.remote_heroes.size() == 1, "peer's hero created"):
		return
	var other_id: int = _players.remote_heroes.keys()[0]
	var copy := _players.remote_heroes[other_id] as Hero
	var their_level := 3 if _client else 2
	if not await _until(func() -> bool: return copy.level == their_level, "their level %d arrived with the hero's state" % their_level):
		return
	var tag := copy.get_node("NameTag") as Label3D
	if not tag.text.ends_with("LV %d" % their_level):
		_fail("the name tag doesn't show the level: '%s'" % tag.text)
		return
	print("PASS ", "client " if _client else "host ", "name tag shows it ('%s')" % tag.text)
	if copy.get_node_or_null("LevelUpBurst") != null:
		_fail("the level they arrived with made a burst")
		return
	print("PASS ", "client " if _client else "host ", "no burst for the level they arrived with")
	# Each reaches the next level; the other sees the burst.
	if _client:
		_report.rpc_id(1, "arrived")
		await get_tree().create_timer(0.5).timeout
		_hero.award_xp(HeroProgress.xp_to_reach(3) - _hero.progress.xp, "level up")
		_report.rpc_id(1, "levelled")
		if not await _until(func() -> bool: return _reports.has("host_done"), "host saw the burst"):
			return
		print("HERO_XP_COOP client passed")
		_peer.close()
		get_tree().quit()
	else:
		if not await _until(func() -> bool: return _reports.has("arrived"), "client confirms it saw our level"):
			return
		if not await _until(func() -> bool: return copy.level == 3 and copy.get_node_or_null("LevelUpBurst") != null, "client's level-up showed as a burst on its copy"):
			return
		if not (copy.get_node("NameTag") as Label3D).text.ends_with("LV 3"):
			_fail("the name tag didn't follow the level")
			return
		print("PASS name tag follows the level")
		_report.rpc_id(other_id, "host_done")
		await get_tree().create_timer(1.0).timeout
		print("HERO_XP_COOP_TEST failures=0")
		_peer.close()
		get_tree().quit()


func _until(predicate: Callable, label: String) -> bool:
	var start := Time.get_ticks_msec()
	while not predicate.call():
		if Time.get_ticks_msec() - start > 15000:
			_fail("timed out: " + label)
			return false
		await get_tree().process_frame
	print("PASS ", "client " if _client else "host ", label)
	return true


func _fail(message: String) -> void:
	push_error(message)
	if _client_pid > 0 and OS.is_process_running(_client_pid):
		OS.kill(_client_pid)
	if _peer:
		_peer.close()
	get_tree().quit(1)


@rpc("any_peer", "call_remote", "reliable")
func _report(stage: String) -> void:
	_reports[stage] = true
