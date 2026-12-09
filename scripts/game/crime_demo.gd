class_name CrimeDemo
extends Node
## Movie Maker tour of a real dispatch, its pursuit and the ensuing fight.
## Only the starting location, camera cuts and the hero's inputs are scripted.

const START := Vector3(420.0, 30.0, -220.0)
const PREFERRED_CORNER := Vector3(489.0, 0.0, -350.0)

var game: Game
var dispatch: CrimeDispatch
var _time := 0.0
var _ready_time := 0.0
var _heading := Vector3.FORWARD
var _flight_target := Vector3.ZERO
var _stage := 0
var _cleared := 0.0
var _fight_time := 0.0
var _started := false


func _ready() -> void:
	process_physics_priority = -20
	game.player_input.process_mode = Node.PROCESS_MODE_DISABLED
	game.encounters.max_gangs = 0
	game.hud.get_node("DebugLabel").hide()
	game.place_hero(START, 0.0, true)


func _physics_process(delta: float) -> void:
	var hero := game.hero
	hero.input.clear()
	if not _started:
		if hero.frozen or game.city.pending_count() > 0:
			return
		_ready_time += delta
		if _ready_time < 1.3:
			return
		if not dispatch.issue(CrimeSites.Kind.CHASE, PREFERRED_CORNER):
			push_error("[crime demo] No chase site on the loaded streets.")
			get_tree().quit(1)
			return
		_started = true
		print("[crime demo] start frame ", Engine.get_process_frames())
		return

	_time += delta
	var call := dispatch.current
	if call.is_empty():
		if _time > 3.0:
			push_error("[crime demo] Dispatch disappeared before the end of the take.")
			get_tree().quit(1)
		return
	var point: Vector3 = call.point
	var route: PackedVector3Array = call.route
	var forward := (route[-1] - route[0]).slide(Vector3.UP).normalized()
	var toward := (point - hero.world_position()).slide(Vector3.UP).normalized()
	if _time < 4.8:
		var turn := lerpf(1.6, 0.0, smoothstep(1.2, 4.5, _time))
		_camera(toward.rotated(Vector3.UP, turn), 0.12)
		return

	if _stage == 0:
		_stage = 1
		_heading = forward
		_flight_target = route[0] + forward * 16.0 + Vector3.UP * 15.0
		var start := route[0] - forward * 21.0 + Vector3.UP * 77.0
		hero.global_position = WorldOrigin.to_local(start)
		hero.set_mode(&"Flight")
		hero.face_toward(forward, 1.0)
		print("[crime demo] approach frame ", Engine.get_process_frames())

	if _stage == 1:
		var look := (_flight_target - hero.world_position()).normalized()
		hero.input.aim = look
		hero.input.stick.y = -clampf(hero.world_position().distance_to(_flight_target) / 12.0, 0.0, 1.0)
		_camera(forward, -0.45)
		if call.phase == CrimeDispatch.Phase.PURSUIT and _time >= 8.6:
			_stage = 2
			game.use_free_camera(true)
			game.free_camera.set_process(false)
			print("[crime demo] pursuit frame ", Engine.get_process_frames())
		return

	if call.phase == CrimeDispatch.Phase.PURSUIT:
		var lead := dispatch.waypoint()
		var view := lead - _heading * 15.0 + Vector3.UP * 9.0
		game.free_camera.global_position = WorldOrigin.to_local(view)
		game.free_camera.look_at(WorldOrigin.to_local(lead + Vector3.UP), Vector3.UP)
		return

	if _stage < 3:
		_stage = 3
		var sidewalk: Vector3 = call.direction
		if sidewalk.dot(forward) < 0.0:
			sidewalk = -sidewalk
		_heading = sidewalk
		game.place_hero(point - sidewalk * 6.0 + Vector3.UP * 0.5, atan2(-sidewalk.x, -sidewalk.z))
		game.use_free_camera(false)
		print("[crime demo] fight frame ", Engine.get_process_frames())

	if call.phase == CrimeDispatch.Phase.STOPPED:
		if _cleared == 0.0:
			print("[crime demo] cleared frame ", Engine.get_process_frames())
		_cleared += delta
		_camera(_heading.rotated(Vector3.UP, _cleared * 0.13), -0.24)
		if _cleared > 6.0:
			print("[crime demo] finished frame ", Engine.get_process_frames())
			get_tree().quit()
		return

	_fight_time += delta
	var thug := game.encounters.nearest_thug(hero.world_position())
	if thug:
		var gap := (thug.global_position - hero.global_position).slide(Vector3.UP)
		hero.input.aim = gap.normalized()
		hero.input.move = hero.input.aim * clampf((gap.length() - 2.3) / 2.0, 0.0, 1.0)
		var can_punch := hero.is_on_floor() or hero.mode.name == &"Melee"
		hero.input.attack_held = _fight_time > 1.5 and can_punch and fmod(_fight_time, 0.37) < 0.15
		_heading = _heading.lerp(hero.input.aim, 1.0 - exp(-2.0 * delta)).normalized()
	_camera(_heading, -0.25)
	if _time > 42.0:
		push_error("[crime demo] Fight did not finish.")
		get_tree().quit(1)


func _camera(forward: Vector3, pitch: float) -> void:
	game.hero_camera.yaw = atan2(-forward.x, -forward.z)
	game.hero_camera.pitch = pitch
