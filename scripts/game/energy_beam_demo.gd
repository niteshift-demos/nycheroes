class_name EnergyBeamDemo
extends Node
## Scripted recording on Sixth Avenue. Uses normal HeroInput, damage,
## recharge and HUD. Only the demo's camera and gang placement are staged.

const START := Vector3(420.0, 30.0, -220.0)
const AVENUE := Vector3(0.485, 0.0, -0.875)
const DURATION := 23.0

var game: Game
var _hero: Hero
var _camera: ThirdPersonCamera
var _thug: Thug
var _caption: Label
var _time := 0.0
var _settle := 0.7
var _finished := false


func _ready() -> void:
	process_physics_priority = -20
	_hero = game.hero
	_camera = game.hero_camera
	game.use_free_camera(false)
	game.place_hero(START, atan2(-AVENUE.x, -AVENUE.z), true)
	game.encounters.max_gangs = 0
	_camera.yaw = _hero.facing
	_camera.pitch = -0.08
	_camera.shoulder_offset = 0.9
	_caption = Label.new()
	_caption.add_theme_font_size_override("font_size", 26)
	_caption.add_theme_color_override("font_outline_color", Color.BLACK)
	_caption.add_theme_constant_override("outline_size", 7)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game.hud.add_child(_caption)
	_caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_caption.position.y = 70.0
	_caption.grow_horizontal = Control.GROW_DIRECTION_BOTH


func _physics_process(delta: float) -> void:
	if _finished or _hero.frozen or game.city.pending_count() > 0:
		return
	if _settle > 0.0:
		_settle -= delta
		if _settle <= 0.0:
			_place_thug(13.0)
			print("[energy beam demo] start")
		return
	_time += delta
	_hero.input.clear()
	var aim := AVENUE
	if _time < 4.5:
		_caption.text = "Hold Q  •  Energy Beam"
		if not _thug.is_down():
			aim = _toward_thug()
			_hero.input.beam_held = _time >= 1.0
		else:
			aim = (AVENUE + Vector3.DOWN * 0.13).normalized()
	elif _time < 9.0:
		_caption.text = "Sweep the pavement  •  Scorch marks fade"
		aim = (AVENUE + Vector3.DOWN * 0.27 + Vector3.RIGHT * sin(_time * 1.8) * 0.14).normalized()
		_hero.input.beam_held = _time < 6.7
	elif _time < 14.5:
		_caption.text = "Hold until empty  •  Release to rearm"
		aim = (AVENUE + Vector3.DOWN * 0.19).normalized()
		_hero.input.beam_held = _time < 12.0
	else:
		if _time - delta < 14.5:
			_place_thug(16.0)
		_caption.text = "Recharge  •  Fire again"
		if not _thug.is_down():
			aim = _toward_thug()
			_hero.input.beam_held = _time >= 16.0
		else:
			aim = (AVENUE + Vector3.DOWN * 0.12).normalized()
	_hero.input.aim = aim
	_camera.yaw = atan2(-aim.x, -aim.z)
	_camera.pitch = asin(aim.y) - 0.08
	if _time >= DURATION:
		print("[energy beam demo] finished. Thugs down: ", Combat.defeated_count)
		_finished = true
		if OS.has_feature("movie"):
			get_tree().quit()


func _place_thug(distance: float) -> void:
	_thug = game.encounters.spawn_gang(_hero.world_position() + AVENUE * distance, 1, Vector3.RIGHT)[0]


func _toward_thug() -> Vector3:
	var eye := _hero.global_position + Vector3.UP * EnergyBeam.EYE_HEIGHT
	return (_thug.body_center() - eye).normalized()
