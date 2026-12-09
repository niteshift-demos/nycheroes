class_name CrimeDispatch
extends Node3D
## One police call per local district. The player who issues a call owns its
## lifecycle, while EncounterDirector still owns and replicates the combatants.
## Peers retain the latest reliable call state and display their nearest call.

enum Phase { REPORTED, PURSUIT, FIGHT, STOPPED }

const CHECK_INTERVAL := 0.25
const FIRST_CALL_DELAY := 8.0
const NEXT_CALL_DELAY := 28.0
const EXPIRY := 150.0
const RESULT_TIME := 7.0
const DISPLAY_RANGE := 440.0
const DISTRICT_RANGE := 285.0
const PURSUIT_SECONDS := 7.0
const COLORS := [Color("#ffbb64"), Color("#ffbb64"), Color("#ff8f6b"), Color("#85efb7")]

var hero: Hero
var city: CityStreamer
var encounters: EncounterDirector
## Used by the HUD and recording driver. A received call has the same fields
## as a local one, including its fixed world position, phase and fight count.
var current := {}

var _sites := CrimeSites.new()
var _local := {}
var _remote: Dictionary[int, Dictionary] = {}
var _remaining: Dictionary[int, bool] = {}
var _kind := CrimeSites.Kind.MUGGING
var _serial := 0
var _shown_id := Vector2i.ZERO
var _last_phase := -1
var _check := 0.0
var _cooldown := FIRST_CALL_DELAY
var _local_age := 0.0
var _shown_age := 0.0
var _visuals: CrimeVisuals
var _automatic := true


func _ready() -> void:
	_automatic = LaunchOptions.get_string("crimes", "1") != "0" and not LaunchOptions.has("demo")
	Net.player_joined.connect(_send_to)
	Net.player_left.connect(func(id: int) -> void: _remote.erase(id))
	Net.state_changed.connect(_room_changed)
	Net.readmitted.connect(_readmitted)
	Combat.thug_defeated.connect(_defeated)
	_visuals = CrimeVisuals.new()
	_visuals.car_material = city.car_material
	add_child(_visuals)


func _physics_process(delta: float) -> void:
	if not _local.is_empty():
		_local_age += delta
	for call: Dictionary in _remote.values():
		call.age = float(call.age) + delta
	_check -= delta
	if _check <= 0.0:
		_check = CHECK_INTERVAL
		_update_call()
		_select_call()
	if current.is_empty():
		return
	_shown_age += delta
	_visuals.update_call(current, _shown_age)


## World-space location for the HUD. The beacon follows the car in a pursuit.
func waypoint() -> Vector3:
	return _visuals.waypoint


func _update_call() -> void:
	if _local.is_empty():
		if not _automatic or encounters.max_gangs <= 0 or not encounters.is_processing() \
				or hero.frozen or encounters.hold_for_public or Net.state == Net.State.CONNECTING \
				or LaunchOptions.has("cam") or LaunchOptions.has("screenshot"):
			return
		_cooldown -= CHECK_INTERVAL
		if _cooldown <= 0.0:
			_cooldown = 2.0  # search again after some tiles or players have moved
			_try_dispatch()
		return

	var point: Vector3 = _local.point
	var phase: int = _local.phase
	if phase == Phase.STOPPED:
		if _local_age >= RESULT_TIME:
			_clear_call()
		return
	if _local_age >= EXPIRY and phase != Phase.PURSUIT:
		_clear_call()
		return

	var target := _nearest_hero(point)
	if target == null:
		return
	var distance := target.world_position().distance_to(point)
	match phase:
		Phase.REPORTED:
			if not city.has_collision_at(point):
				return
			if _local.kind == CrimeSites.Kind.CHASE:
				if distance < 105.0:
					_set_phase(Phase.PURSUIT)
			elif distance < 47.0:
				_start_fight(target)
		Phase.PURSUIT:
			if _local_age - float(_local.phase_at) >= PURSUIT_SECONDS and city.has_collision_at(point):
				_start_fight(target)
			elif _local_age >= EXPIRY:
				_clear_call()
		Phase.FIGHT:
			for id in _remaining:
				var thug := Combat.thug_by_id(id)
				if not is_instance_valid(thug) or thug.is_queued_for_deletion():
					_clear_call()
					return


func _try_dispatch() -> void:
	var center := hero.world_position()
	var ground := city.ground_height_at(center, 0.5)
	if is_nan(ground) or center.y - ground > 150.0:
		return
	for call: Dictionary in _remote.values():
		if call.phase != Phase.STOPPED and _flat_distance(center, call.point) < DISTRICT_RANGE:
			return

	var kind := _kind
	for attempt in CrimeSites.TITLES.size():
		if issue(kind):
			_kind = (_kind + 1) % CrimeSites.TITLES.size() as CrimeSites.Kind
			return
		kind = (kind + 1) % CrimeSites.TITLES.size() as CrimeSites.Kind


## Issue a real street call. The optional preference is used by the recording
## and regression test to repeat a camera setup without hard-coding street names.
func issue(kind: CrimeSites.Kind, preferred: Vector3 = Vector3.INF) -> bool:
	if not _local.is_empty():
		return false
	var site := _sites.find(city, hero.world_position(), kind, preferred)
	if site.is_empty():
		return false
	_serial += 1
	_local = site
	_local.merge({serial = _serial, phase = Phase.REPORTED, phase_at = 0.0, remaining = 2 if kind == CrimeSites.Kind.MUGGING else 3})
	_local_age = 0.0
	_broadcast()
	return true


func _nearest_hero(point: Vector3) -> Hero:
	var result: Hero
	var nearest := INF
	for player in Combat.heroes:
		if player.frozen or player.mode.name == &"KnockedOut":
			continue
		var distance := player.world_position().distance_squared_to(point)
		if distance < nearest:
			nearest = distance
			result = player
	return result


func _start_fight(target: Hero) -> void:
	var gang := encounters.spawn_gang(_local.point, _local.remaining, _local.direction, target)
	for thug in gang:
		_remaining[thug.net_id] = true
	_set_phase(Phase.FIGHT)


func _defeated(thug: Thug) -> void:
	if thug.puppet or not _remaining.erase(thug.net_id):
		return
	_local.remaining = _remaining.size()
	if _remaining.is_empty():
		_local_age = 0.0
		_set_phase(Phase.STOPPED)
	else:
		_broadcast()


func _set_phase(phase: Phase) -> void:
	_local.phase = phase
	_local.phase_at = _local_age
	_broadcast()


func _clear_call() -> void:
	_local = {}
	_remaining.clear()
	_local_age = 0.0
	_cooldown = NEXT_CALL_DELAY
	_broadcast()


func _select_call() -> void:
	var nearest := DISPLAY_RANGE
	var chosen := {}
	var chosen_id := Vector2i.ZERO
	var center := hero.world_position()
	var choices := _remote.duplicate()
	if not _local.is_empty():
		choices[Net.local_id()] = _local
	for id in choices:
		var call: Dictionary = choices[id]
		var distance := _flat_distance(center, call.point)
		var key := Vector2i(id, call.serial)
		if call.phase == Phase.STOPPED and key != _shown_id:
			continue  # no result popup for a call we never saw
		if key == _shown_id and distance < DISPLAY_RANGE:
			chosen = call
			chosen_id = key
			break  # keep the heading stable when another call comes into range
		if distance < nearest:
			chosen = call
			chosen_id = key
			nearest = distance
	var phase := int(chosen.get("phase", -1))
	if _shown_id != chosen_id or _last_phase != phase:
		if phase == Phase.STOPPED:
			GameAudio.play_ui(&"powerup")
		elif not chosen.is_empty() and _shown_id != chosen_id:
			GameAudio.play_ui(&"ui_toggle")
		if phase == Phase.PURSUIT:
			GameAudio.play(&"siren", WorldOrigin.to_local(chosen.route[0]))
		_shown_id = chosen_id
		_last_phase = phase
		_shown_age = maxf(float(chosen.get("age", _local_age)) - float(chosen.get("phase_at", 0.0)), 0.0)
	current = chosen
	if current.is_empty():
		_visuals.hide()


func _room_changed() -> void:
	if not Net.is_online():
		_remote.clear()
	else:
		_broadcast()


func _readmitted() -> void:
	# EncounterDirector may have handed the old gang to the new host.
	_remote.clear()
	_clear_call()


func _broadcast() -> void:
	if Net.is_online():
		for id in Net.peers():
			_send_to(id)


func _send_to(id: int) -> void:
	var packet := _local.duplicate()
	if not packet.is_empty():
		packet.age = _local_age
	_receive_call.rpc_id(id, packet)


@rpc("any_peer", "call_remote", "reliable")
func _receive_call(packet: Dictionary) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if packet.is_empty():
		_remote.erase(sender)
		return
	if not _valid_call(packet):
		return
	_remote[sender] = packet


static func _valid_call(packet: Dictionary) -> bool:
	if not (packet.get("point") is Vector3 and packet.get("names") is String \
			and packet.get("kind") is int and packet.get("phase") is int \
			and packet.get("serial") is int and packet.get("remaining") is int \
			and packet.get("route") is PackedVector3Array and packet.get("age") is float \
			and packet.get("phase_at") is float):
		return false
	var point: Vector3 = packet.point
	var route: PackedVector3Array = packet.route
	# A real chase route is short and near its reported corner. Bound the
	# distance before giving any received path to Curve3D's baker.
	var length := 0.0
	if route.size() > 128:
		return false
	for k in route.size():
		if not route[k].is_finite() or route[k].distance_to(point) > 100.0:
			return false
		if k > 0:
			length += route[k].distance_to(route[k - 1])
	return length <= CrimeSites.CHASE_LENGTH + 1.0 and point.is_finite() and packet.names.length() <= 110 \
		and packet.kind >= 0 and packet.kind < CrimeSites.TITLES.size() \
		and packet.phase >= Phase.REPORTED and packet.phase <= Phase.STOPPED \
		and packet.remaining >= 0 and packet.remaining <= 3 \
		and (packet.kind != CrimeSites.Kind.CHASE or route.size() >= 2)


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
