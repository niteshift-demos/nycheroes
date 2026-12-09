class_name LandmarkHunt
extends Node3D
## Spawns nearby landmark tokens, tracks this player's discoveries and
## replays nearby co-op pickup effects in world coordinates.

signal picked_up(title: String, fact: String)

const SAVE_KEY := "landmark_tokens"
const SCAN_INTERVAL := 0.25
const SHOW_RADIUS := 110.0
const HINT_RADIUS := 24.0
const PICKUP_RADIUS := 2.4
const HERO_CENTER := Vector3(0.0, 1.0, 0.0)
## Reject jumps from fast travel and spawn while still allowing boosted flight.
const MAX_SWEEP := 9.0
const REMOTE_EFFECT_RADIUS := 75.0

var hero: Hero
var city: CityStreamer
var players: PlayerSync
var practice := false
var token_nearby := false

var _collected := PackedStringArray()
var _positions: Dictionary[String, Vector3] = {}
var _tokens: Dictionary[String, LandmarkToken] = {}
var _previous := Vector3.INF
var _scan_left := 0.0
var _chime_left := 0.0


func _ready() -> void:
	process_physics_priority = 5
	for id: String in LandmarkCatalog.SITES:
		_positions[id] = LandmarkCatalog.world_position(id)
	if not practice:
		var saved: Variant = Settings.get_value(SAVE_KEY, PackedStringArray())
		if saved is PackedStringArray:
			for id: String in saved:
				if _positions.has(id) and not _collected.has(id):
					_collected.append(id)
	if players:
		players.landmark_pickup_seen.connect(_show_remote_pickup)


func count() -> int:
	return _collected.size()


func _physics_process(delta: float) -> void:
	token_nearby = false
	if not hero.can_be_attacked():
		_previous = Vector3.INF
		return

	var at := hero.world_position() + HERO_CENTER
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = SCAN_INTERVAL
		_update_nearby_tokens(at)

	var from := _previous
	if not from.is_finite() or from.distance_squared_to(at) > MAX_SWEEP * MAX_SWEEP:
		from = at
	_previous = at
	_chime_left -= delta
	var closest := HINT_RADIUS * HINT_RADIUS
	var chime_at := Vector3.ZERO
	for id: String in _tokens.keys():
		var token := _tokens[id]
		var world := WorldOrigin.to_world(token.global_position)
		var distance := world.distance_squared_to(at)
		if distance < closest:
			closest = distance
			chime_at = token.global_position
			token_nearby = true
		var contact := Geometry3D.get_closest_point_to_segment(world, from, at)
		if contact.distance_squared_to(world) <= PICKUP_RADIUS * PICKUP_RADIUS and _clear_path(contact, token.global_position):
			_pick_up(id, world)
			return
	if token_nearby and _chime_left <= 0.0:
		GameAudio.play(&"ui_toggle", chime_at, -14.0, 1.8)
		_chime_left = 2.3


func _update_nearby_tokens(at: Vector3) -> void:
	for id: String in _positions:
		if _collected.has(id):
			continue
		var world := _positions[id]
		var nearby := Vector2(world.x - at.x, world.z - at.z).length_squared() <= SHOW_RADIUS * SHOW_RADIUS
		if not nearby:
			if _tokens.has(id):
				_tokens[id].queue_free()
				_tokens.erase(id)
			continue
		if _tokens.has(id):
			continue
		if LandmarkCatalog.SITES[id][2] == null:
			if not city.has_collision_at(world):
				continue
			world.y = city.ground_height_at(world, INF, CityStreamer.COLLISION_LAYER | CityStreamer.WATER_LAYER) + 1.4
			if is_nan(world.y):
				continue
		var token := LandmarkToken.new()
		add_child(token)
		token.global_position = WorldOrigin.to_local(world)
		_tokens[id] = token


func _clear_path(from_world: Vector3, to_scene: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(WorldOrigin.to_local(from_world), to_scene, CityStreamer.COLLISION_LAYER)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _pick_up(id: String, world: Vector3) -> void:
	_tokens[id].queue_free()
	_tokens.erase(id)
	_collected.append(id)
	token_nearby = false
	if not practice:
		Settings.set_value(SAVE_KEY, _collected)
	if players:
		players.send_landmark_pickup(id, world)
	_show_burst(world)
	var site: Array = LandmarkCatalog.SITES[id]
	picked_up.emit(site[3], site[4])


func _show_remote_pickup(_peer: int, id: String, world: Vector3) -> void:
	if not _positions.has(id) or world.distance_squared_to(hero.world_position()) > REMOTE_EFFECT_RADIUS * REMOTE_EFFECT_RADIUS:
		return
	var expected := _positions[id]
	if Vector2(world.x - expected.x, world.z - expected.z).length_squared() > 4.0:
		return
	var height: Variant = LandmarkCatalog.SITES[id][2]
	if height != null and absf(world.y - float(height)) > 2.0:
		return
	_show_burst(world)


func _show_burst(world: Vector3) -> void:
	var effect := LandmarkToken.new()
	effect.burst = true
	add_child(effect)
	effect.global_position = WorldOrigin.to_local(world)
	GameAudio.play(&"powerup", effect.global_position, -5.0, 1.2)
