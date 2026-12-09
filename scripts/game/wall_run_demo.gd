class_name WallRunDemo
extends Node
## Two takes on a Times Square facade. Only the take reset places the hero.
## The sprint, traverse, kick and rooftop landing all use regular HeroInput.

const START := Vector3(20.0, 15.0, -45.0)
const INTO_WALL := Vector3.LEFT
const WALL_YAW := PI * 0.5
const TAKE_LENGTH := 11.0
## Re-aim before the kick to leave the wall toward the open plaza.
const TRAVERSE_START := 0.61
const TRAVERSE_END := 1.23
const KICK_TIME := 1.34

var game: Game
var _hero: Hero
var _camera: ThirdPersonCamera
var _caption: Label
var _time := 0.0
var _on_wall := 0.0
var _take := 0
var _phase := ""
var _vault_seen := false
var _landed_at := 0.0
var _wall_seen := false


func _ready() -> void:
	process_physics_priority = -20
	_hero = game.hero
	_camera = game.hero_camera
	game.encounters.max_gangs = 0
	_reset_take()
	var overlay := CanvasLayer.new()
	add_child(overlay)
	_caption = Label.new()
	_caption.position = Vector2(28.0, 26.0)
	_caption.add_theme_font_size_override("font_size", 29)
	_caption.add_theme_color_override("font_outline_color", Color.BLACK)
	_caption.add_theme_constant_override("outline_size", 9)
	overlay.add_child(_caption)


func _physics_process(delta: float) -> void:
	_hero.input.clear()
	if _take >= 2 or _hero.frozen or (_time == 0.0 and game.city.pending_count() > 0):
		return
	_time += delta
	if _time >= TAKE_LENGTH:
		_take += 1
		if _take < 2:
			_reset_take()
		else:
			print("[wall run demo] finished at frame ", Engine.get_process_frames())
		return
	if _time < 1.5:
		_show("Times Square  /  Wall run", "take %d" % (_take + 1))
		return

	var wall := _hero.mode as WallRunMode
	if wall:
		if not _wall_seen:
			print("[wall run demo] facade normal ", wall.normal)
		_wall_seen = true
		_on_wall += delta
	if _take == 0:
		_climb(wall)
	else:
		_traverse(wall)


func _climb(wall: WallRunMode) -> void:
	if wall and wall.vaulting:
		_vault_seen = true
		_show("Vault onto the roof", "vault")
	elif _vault_seen:
		if _hero.is_on_floor() and _landed_at == 0.0:
			_landed_at = _time
			_show("Rooftop landing", "landed")
	else:
		_hero.input.sprint_held = true
		_hero.input.move = -wall.normal if wall else INTO_WALL
		if _wall_seen:
			_show("Hold toward the wall to climb", "climb")
		else:
			_show("Sprint into the facade", "approach")
	var weight := smoothstep(0.0, 3.2, _on_wall)
	var reveal := smoothstep(0.0, 3.6, _time - _landed_at) if _landed_at > 0.0 else 0.0
	_camera.yaw = WALL_YAW + lerpf(0.64, 1.20, weight) + reveal * 2.0
	_camera.pitch = lerpf(lerpf(-0.16, -0.26, weight), -0.11, reveal)


func _traverse(wall: WallRunMode) -> void:
	if not _wall_seen or wall:
		_hero.input.sprint_held = true
		if wall:
			_hero.input.move = Vector3.UP.cross(wall.normal) \
				if _on_wall > TRAVERSE_START and _on_wall < TRAVERSE_END else -wall.normal
		else:
			_hero.input.move = INTO_WALL
		_hero.input.jump_held = _on_wall > KICK_TIME
		if _hero.input.jump_held:
			_show("Jump to kick away", "kick")
		elif _on_wall > TRAVERSE_START:
			_show("Steer sideways to run along", "traverse")
		else:
			_show("Sprint into the facade", "approach")
	elif _phase == "kick":
		_show("Jump to kick away", "airborne")
	elif _phase == "airborne" and _hero.is_on_floor():
		_show("Back on the street", "street")
	# Look across the facade before the kick, with the spring arm out of the
	# next section of the building when the hero clears the billboard.
	_camera.yaw = WALL_YAW + lerpf(0.64, 0.36, smoothstep(0.35, KICK_TIME, _on_wall))
	if _phase == "airborne":
		_camera.pitch = lerpf(_camera.pitch, -0.29, 0.035)


func _reset_take() -> void:
	_time = 0.0
	_on_wall = 0.0
	_wall_seen = false
	game.place_hero(START, WALL_YAW, true)
	_camera.yaw = WALL_YAW + 0.64
	_camera.pitch = -0.16


func _show(caption: String, phase: String) -> void:
	if _phase == phase:
		return
	_phase = phase
	_caption.text = caption
	print("[wall run demo] %s | frame %d | position %s | mode %s" % [
		phase, Engine.get_process_frames(), _hero.world_position(), _hero.mode.name])
