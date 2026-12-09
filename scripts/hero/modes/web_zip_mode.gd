class_name WebZipMode
extends HeroMode
## Quick aimed web shot. A visible thug takes priority over a surface behind
## it. A surface shot reels the hero along a straight, collision-swept path.

## Surface range is limited to nearby streamed collision. Thugs are pulled from closer in.
const ZIP_RANGE := 95.0
const YANK_RANGE := 24.0
const COOLDOWN := 0.9
const YANK_LINE_TIME := 0.68
const HAND_HEIGHT := SwingMode.HAND_HEIGHT
const ZIP_SPEED := 72.0
## Space to leave between the capsule and a wall or roof on arrival.
const SURFACE_CLEARANCE := 1.15
const AIM_RADIUS := 0.65

enum Target { NONE, SURFACE, THUG }

var target := Target.NONE
var cooldown := 0.0
## World-space endpoint so a floating origin shift never jerks the web.
var line_world := Vector3.ZERO
var yank_time := 0.0
## Runner-side cooldown for requests from this hero’s peer.
var next_remote_yank_msec := 0

var _target_thug: Thug
var _yanked_thug: Thug
var _hit_point := Vector3.ZERO
var _destination_world := Vector3.ZERO
var _return_mode := &"OnFoot"
var _prev_held := false


## Called by Hero before advancing its current movement mode.
func tick(delta: float) -> void:
	var pressed := hero.input.web_shot_held and not _prev_held
	_prev_held = hero.input.web_shot_held
	cooldown = maxf(cooldown - delta, 0.0)
	yank_time = maxf(yank_time - delta, 0.0)
	if yank_time > 0.0 and is_instance_valid(_yanked_thug) and not _yanked_thug.is_down():
		line_world = WorldOrigin.to_world(_yanked_thug.body_center())
	else:
		yank_time = 0.0
		_yanked_thug = null

	target = Target.NONE
	_target_thug = null
	if hero.mode.name not in [&"OnFoot", &"Flight", &"Swing"] or hero.hurt_time > 0.0 or hero.is_in_water():
		return
	_aim()
	if not pressed or cooldown > 0.0:
		return
	match target:
		Target.THUG:
			if Combat.yank_thug(hero, _target_thug):
				hero.face_toward(_target_thug.global_position - hero.global_position)
				_yanked_thug = _target_thug
				line_world = WorldOrigin.to_world(_target_thug.body_center())
				yank_time = YANK_LINE_TIME
				cooldown = COOLDOWN
		Target.SURFACE:
			line_world = WorldOrigin.to_world(_hit_point)
			cooldown = COOLDOWN
			hero.set_mode(&"WebZip")


func _aim() -> void:
	var hand := hero.global_position + Vector3.UP * HAND_HEIGHT
	var origin := WorldOrigin.to_local(hero.input.aim_origin_world) if hero.input.aim_origin_world.is_finite() else hand
	var aim := hero.input.aim.normalized()
	if aim.is_zero_approx():
		return
	var hit := _ray(origin, origin + aim * (ZIP_RANGE + origin.distance_to(hand)))
	var depth := origin.distance_to(hit.position) if hit else INF
	for thug in Combat.thugs:
		if thug.is_down() or thug.frozen:
			continue
		var center := thug.body_center()
		var offset := center - origin
		var along := offset.dot(aim)
		if along <= 0.0 or along >= depth or hand.distance_squared_to(center) > YANK_RANGE * YANK_RANGE:
			continue
		if (offset - aim * along).length_squared() <= AIM_RADIUS * AIM_RADIUS and _ray(hand, center).is_empty():
			depth = along
			_target_thug = thug
	if _target_thug:
		target = Target.THUG
		return
	if hit.is_empty():
		return
	var point: Vector3 = hit.position
	var normal: Vector3 = hit.normal
	var body := hit.collider as StaticBody3D
	if not body or not (body.collision_layer & Hero.WORLD_LAYER) or normal.y < -0.35:
		return
	var shape := body.shape_owner_get_owner(body.shape_find_owner(hit.shape))
	if shape and shape.has_meta(&"street_surface"):
		return
	var distance := hand.distance_to(point)
	if distance > ZIP_RANGE or distance < 3.0 or not _ray(hand, point - hand.direction_to(point) * 0.12).is_empty():
		return
	_hit_point = point
	_destination_world = WorldOrigin.to_world(point + normal * SURFACE_CLEARANCE - Vector3.UP * 0.9)
	target = Target.SURFACE


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, hero.collision_mask)
	return hero.get_world_3d().direct_space_state.intersect_ray(query)


func enter(previous: StringName) -> void:
	_return_mode = &"Flight" if previous == &"Flight" else &"OnFoot"
	hero.slam_pending = false
	hero.velocity = Vector3.ZERO


func physics_update(delta: float) -> StringName:
	if hero.hurt_time > 0.0:
		return _return_mode
	if hero.input.fly_toggle_pressed:
		hero.velocity = Vector3.ZERO
		return &"OnFoot" if _return_mode == &"Flight" else &"Flight"
	var offset := WorldOrigin.to_local(_destination_world) - hero.global_position
	hero.velocity = offset.normalized() * ZIP_SPEED
	hero.face_toward(offset)
	# A swept capsule stops against new obstacles without sliding around them.
	var blocked := hero.move_and_collide(offset.limit_length(ZIP_SPEED * delta))
	if blocked or offset.length_squared() <= pow(ZIP_SPEED * delta, 2):
		hero.velocity = Vector3.ZERO
		return _return_mode
	return &""
