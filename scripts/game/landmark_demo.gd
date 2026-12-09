class_name LandmarkDemo
extends Node
## A repeatable flight through real token placements for the demo recording.
## Drives the hero's regular physics input once each shot's city is ready.

const STOPS: Array[String] = ["empire", "liberty", "brooklyn_tower"]
## Head toward the landmark with room for the spire or bridge in frame.
const HEADINGS: Array[float] = [-52.0, 45.0, 43.0]
const APPROACH := 32.0
const SHOT_TIME := 11.0

var game: Game
var _stop := -1
var _target := Vector3.ZERO
var _direction := Vector3.FORWARD
var _settle := 0.0
var _time := 0.0
var _picked_up := false


func _ready() -> void:
	process_physics_priority = -20
	game.hud.get_node("DebugLabel").hide()
	game.encounters.max_gangs = 0
	game.get_node("LandmarkHunt").picked_up.connect(_on_pickup)
	_next_stop()


func _physics_process(delta: float) -> void:
	var hero := game.hero
	hero.input.clear()
	hero.input.aim = _direction
	if _time == 0.0:
		if not game.city.covers(_target) or game.city.pending_count() > 0:
			return
		# At spire height low quality does not stream street-level collision.
		hero.frozen = false
	if _settle > 0.0:
		_settle -= delta
		return
	if _time == 0.0:
		print("[landmark demo] shot %s starts on frame %d" % [STOPS[_stop], Engine.get_process_frames()])
	if not _picked_up:
		hero.input.stick = Vector2(0.0, -0.23)
	else:
		game.hero_camera.pitch = move_toward(game.hero_camera.pitch, -0.28, 0.17 * delta)
	_time += delta
	if _time >= SHOT_TIME:
		print("[landmark demo] shot %s ends on frame %d" % [STOPS[_stop], Engine.get_process_frames()])
		if _stop + 1 == STOPS.size():
			set_physics_process(false)
			hero.input.clear()
			if OS.has_feature("movie"):
				get_tree().quit()
		else:
			_next_stop()


func _next_stop() -> void:
	_stop += 1
	_time = 0.0
	_settle = 1.2
	_picked_up = false
	_target = LandmarkCatalog.world_position(STOPS[_stop])
	var heading := deg_to_rad(HEADINGS[_stop])
	_direction = Vector3.FORWARD.rotated(Vector3.UP, heading)
	game.place_hero(_target - _direction * APPROACH - LandmarkHunt.HERO_CENTER, heading)
	game.hero.set_mode(&"Flight")
	game.hero_camera.pitch = -0.10


func _on_pickup(title: String, _fact: String) -> void:
	_picked_up = true
	print("[landmark demo] picked up %s" % title)
