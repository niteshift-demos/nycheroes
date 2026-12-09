class_name WebYankZipDemo
extends Node
## A short Midtown tour for Movie Maker. The camera and staged foe make shots
## repeatable, while HeroInput, collision and combat run as in ordinary play.

const START := Vector3(420.0, 30.0, -220.0)
const AVENUE := Vector3(0.485, 0.0, -0.875)
const ACROSS := Vector3(-AVENUE.z, 0.0, AVENUE.x)
const SHOT_TIMES := [3.5, 11.0, 19.5]
const CAPTIONS := [
	"Web Yank   |   Pull a thug into melee range",
	"Web Zip   |   Aim high and reel straight to the wall",
	"Rooftop Zip   |   Pick a landing across the gap",
]

var game: Game
var _label: Label
var _hero: Hero
var _camera: ThirdPersonCamera
var _thug: Thug
var _wall := {}
var _aim_world := Vector3.INF
var _roof_start := Vector3.ZERO
var _roof := Vector3.ZERO
var _time := 0.0
var _settle := 1.0
var _beat := -1
var _fired := false
var _shot_seen := false
var _started := false


func _ready() -> void:
	process_physics_priority = -20
	_hero = game.hero
	_camera = game.hero_camera
	game.encounters.max_gangs = 0
	(game.hud.get_node("DebugLabel") as DebugHud).hide()
	game.place_hero(START, atan2(-AVENUE.x, -AVENUE.z), true)
	_label = Label.new()
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_label.anchor_top = 0.12
	_label.anchor_bottom = 0.12
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 27)
	_label.add_theme_constant_override("outline_size", 8)
	_label.add_theme_color_override("font_outline_color", Color("#111b26"))
	game.hud.add_child(_label)


func _physics_process(delta: float) -> void:
	_hero.input.clear()
	if _beat < 0:
		if _hero.frozen or game.city.pending_count() > 0:
			return
		_settle -= delta
		if _settle > 0.0:
			return
		_prepare()
		_begin(0)
		return
	if _beat >= SHOT_TIMES.size():
		return

	_time += delta
	if _beat == 0 and is_instance_valid(_thug):
		_aim_world = WorldOrigin.to_world(_thug.body_center())
	if not _hero.frozen and _beat == 2 and _hero.mode.name == &"OnFoot":
		_hero.set_mode(&"Flight")
	_aim(delta)
	if not _started and _time >= 0.9:
		_started = true
		print("[web demo] start frame=%d" % Engine.get_frames_drawn())
	if not _fired and _time >= SHOT_TIMES[_beat]:
		_fired = true
		if _beat == 0:
			_thug.set_physics_process(true)
		_hero.input.web_shot_held = true
	if _fired and not _shot_seen and (_hero.mode.name == &"WebZip" or _hero.web_zip.yank_time > 0.0):
		_shot_seen = true
		print("[web demo] shot %d frame=%d anchor=%s" % [_beat + 1, Engine.get_frames_drawn(), _hero.web_zip.line_world])

	if _beat == 0 and _time > 4.15 and _time < 5.4:
		_hero.input.move = AVENUE
		_hero.input.attack_held = fmod(_time, 0.26) < 0.13
	if _beat == 1 and _time > 12.35 and _time < 12.5 and _hero.mode.name == &"OnFoot":
		_hero.input.fly_toggle_pressed = true
	if (_beat == 0 and _time >= 7.5) or (_beat == 1 and _time >= 15.5):
		_begin(_beat + 1)
	elif _time >= 23.5:
		_beat = SHOT_TIMES.size()
		print("[web demo] finished frame=%d" % Engine.get_frames_drawn())
		if OS.has_feature("movie"):
			get_tree().quit()


func _prepare() -> void:
	var street := _hero.world_position()
	_thug = game.encounters.spawn_gang(street + AVENUE * 16.0, 1, ACROSS)[0]
	_thug.set_physics_process(false)
	var hand := _hero.global_position + Vector3.UP * WebZipMode.HAND_HEIGHT
	var space := _hero.get_world_3d().direct_space_state
	for side: Vector3 in [-ACROSS, ACROSS, AVENUE.rotated(Vector3.UP, 0.45), AVENUE.rotated(Vector3.UP, -0.45)]:
		for rise: float in [0.65, 0.42, 0.92, 0.22]:
			var ray := PhysicsRayQueryParameters3D.create(hand, hand + (side + Vector3.UP * rise).normalized() * 85.0, Hero.WORLD_LAYER)
			var hit := space.intersect_ray(ray)
			if hit.is_empty() or absf(hit.normal.y) > 0.3 or hit.position.y - hand.y < 7.0:
				continue
			var normal: Vector3 = hit.normal
			var roof := WorldOrigin.to_world(hit.position as Vector3) - normal * 7.0
			roof.y = game.city.ground_height_at(roof)
			if is_nan(roof.y) or roof.y < hit.position.y + 2.0:
				continue
			var roof_start := roof + normal * 31.0 + Vector3.UP * 21.0
			if game.city.ground_height_at(roof_start) >= roof_start.y - 4.0:
				continue
			_wall = hit
			_roof_start = roof_start
			_roof = roof
			return
	push_error("Web demo could not find a wall and rooftop near 6th Avenue.")


func _begin(beat: int) -> void:
	_beat = beat
	_fired = false
	_shot_seen = false
	_label.text = CAPTIONS[beat]
	if beat == 1 and _wall:
		var toward: Vector3 = _wall.position - _hero.global_position
		game.place_hero(START, atan2(-toward.x, -toward.z), true)
		_aim_world = WorldOrigin.to_world(_wall.position)
	elif beat == 2 and _wall:
		var toward := _roof - _roof_start
		game.place_hero(_roof_start, atan2(-toward.x, -toward.z))
		_aim_world = _roof


func _aim(delta: float) -> void:
	if not _aim_world.is_finite():
		return
	var target := WorldOrigin.to_local(_aim_world)
	var direction := _camera.camera.global_position.direction_to(target)
	var yaw := atan2(-direction.x, -direction.z)
	_camera.yaw = lerp_angle(_camera.yaw, yaw, minf(1.0, 7.0 * delta))
	_camera.pitch = lerpf(_camera.pitch, asin(direction.y), minf(1.0, 7.0 * delta))
	_hero.input.aim = _camera.aim_direction()
	_hero.input.aim_origin_world = WorldOrigin.to_world(_camera.camera.global_position)
