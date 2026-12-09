class_name WallRunMode
extends HeroMode
## Redirects a sprint onto streamed building collision. Steering into the
## facade climbs, steering sideways traverses, and Jump kicks the hero away.

## Marked on individual tile shapes so roads and bridges can share their body.
const FACADE_META := &"wall_run_facade"
const MIN_ENTRY_SPEED := 8.0
const REATTACH_DELAY := 0.35
const MAX_WALL_SLOPE := 0.16
const CONTACT_REACH := 0.85
const ADHESION_SPEED := 3.0
## Carry the approach speed up the wall, with room to steer at full sprint.
const MIN_SPEED := 16.0
const MAX_SPEED := 48.0

## Unit vector pointing out of the facade, also used to draw other players.
var normal := Vector3.ZERO
## The brief hop across the roof edge uses a different pose from wall running.
var vaulting := false

var _entry_speed := 0.0
var _vault_time := 0.0
var _reattach_frame := 0
var _last_origin := Vector3.ZERO


## Reads this tick's actual contacts, including contacts made at super speed.
func try_start(approach: Vector3) -> bool:
	if not hero.input.sprint_held or hero.is_in_water() or hero.hurt_time > 0.0 			or Engine.get_physics_frames() < _reattach_frame:
		return false
	var horizontal := Vector3(approach.x, 0.0, approach.z)
	if horizontal.length_squared() < MIN_ENTRY_SPEED * MIN_ENTRY_SPEED or approach.y < -10.0:
		return false
	for index in hero.get_slide_collision_count():
		var contact := hero.get_slide_collision(index)
		var surface := contact.get_normal()
		if absf(surface.y) > MAX_WALL_SLOPE or horizontal.dot(surface) > -2.0 				or hero.input.move.dot(surface) > -0.12:
			continue
		if is_facade(contact.get_collider(), contact.get_collider_shape_index()):
			normal = _flat_normal(surface)
			_entry_speed = horizontal.length()
			return true
	return false


func enter(_previous: StringName) -> void:
	_last_origin = WorldOrigin.offset
	_vault_time = 0.0
	vaulting = false
	hero.velocity = _wall_velocity()
	_face_along_wall()


func exit() -> void:
	vaulting = false
	_reattach_frame = Engine.get_physics_frames() + ceili(REATTACH_DELAY * Engine.physics_ticks_per_second)


func physics_update(delta: float) -> StringName:
	if hero.input.fly_toggle_pressed:
		return &"Flight"
	if hero.hurt_time > 0.0 or hero.is_in_water():
		return &"OnFoot"
	if hero.attack_pressed:
		return &"Dive"
	if hero.web_pressed and (hero.get_mode(&"Swing") as SwingMode).try_attach():
		return &"Swing"
	if vaulting:
		_vault_time -= delta
		hero.velocity.y -= Hero.GRAVITY * delta
		hero.move_and_slide()
		return &"OnFoot" if _vault_time <= 0.0 or hero.is_on_floor() else &""

	if hero.jump_pressed:
		var sideways := hero.velocity.slide(normal)
		sideways.y = 0.0
		hero.velocity = normal * 15.0 + Vector3.UP * 13.0 + sideways * 0.55
		hero.face_toward(hero.velocity)
		hero.move_and_slide()
		return &"OnFoot"

	var wish := hero.input.move
	if not hero.input.sprint_held or wish.length_squared() < 0.04 or wish.dot(normal) > 0.3:
		return _drop()
	# Use waist contact for most of the wall, then keep climbing until the
	# feet are near the top. Losing a wall at a corner alone doesn't vault.
	var shifted := _last_origin != WorldOrigin.offset
	_last_origin = WorldOrigin.offset
	var surface := _wall_at(0.85)
	if surface == Vector3.ZERO and hero.velocity.y > 0.0:
		surface = _wall_at(0.15)
	if surface == Vector3.ZERO:
		if shifted:
			return &""  # moved tile bodies may not be queryable until the next tick
		if hero.velocity.y > 5.0 and wish.dot(normal) < -0.25 and _start_vault():
			hero.move_and_slide()
			return &""
		return _drop()

	normal = surface
	hero.velocity = _wall_velocity() - normal * ADHESION_SPEED
	_face_along_wall()
	hero.move_and_slide()
	return &""


func _wall_velocity() -> Vector3:
	var wish := hero.input.move.limit_length(1.0)
	var across := wish.slide(normal)
	# A small sideways component is common when aiming at angled city blocks.
	# Keep a mostly head-on approach climbing straight while allowing diagonals.
	var side_strength := smoothstep(0.32, 1.0, across.length())
	var up := maxf(-wish.dot(normal), 0.0)
	var speed := clampf(_entry_speed * 0.84, MIN_SPEED, MAX_SPEED)
	return across.normalized() * speed * side_strength + Vector3.UP * (3.5 + up * (speed - 3.5))


func _face_along_wall() -> void:
	var across := hero.velocity.slide(normal)
	across.y = 0.0
	# Facing into the wall pitches the sprint animation upward on a climb.
	hero.face_toward(across - normal * hero.velocity.y)


func _drop() -> StringName:
	hero.velocity = hero.velocity.slide(normal)
	hero.velocity.y = minf(hero.velocity.y, 5.0)
	return &"OnFoot"


func _wall_at(height: float) -> Vector3:
	var from := hero.global_position + Vector3.UP * height
	var hit := _ray(from, from - normal * CONTACT_REACH)
	if hit.is_empty() or not is_facade(hit.collider, hit.shape):
		return Vector3.ZERO
	var surface: Vector3 = hit.normal
	if absf(surface.y) > MAX_WALL_SLOPE or surface.dot(normal) < 0.85:
		return Vector3.ZERO
	return _flat_normal(surface)


func _start_vault() -> bool:
	if hero.global_position.y > WorldOrigin.CEILING - 2.0:
		return false
	var above_roof := hero.global_position - normal * 1.2
	var hit := _ray(above_roof + Vector3.UP * 0.5, above_roof + Vector3.DOWN * 0.9)
	if hit.is_empty() or not is_facade(hit.collider, hit.shape) or (hit.normal as Vector3).y < 0.8:
		return false
	var roof: Vector3 = hit.position
	var lift := Vector3.UP * maxf(roof.y - hero.global_position.y + 0.12, 0.0)
	var raised := hero.global_transform.translated(lift)
	if hero.test_move(hero.global_transform, lift) or hero.test_move(raised, -normal * 1.2):
		return false
	vaulting = true
	_vault_time = 0.22
	hero.velocity = -normal * 8.0 + Vector3.UP * 6.5
	hero.face_toward(-normal)
	return true


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, Hero.WORLD_LAYER)
	return hero.get_world_3d().direct_space_state.intersect_ray(query)


static func _flat_normal(surface: Vector3) -> Vector3:
	return Vector3(surface.x, 0.0, surface.z).normalized()


static func is_facade(collider: Object, shape_index: int) -> bool:
	var body := collider as StaticBody3D
	if body == null:
		return false
	var shape := body.shape_owner_get_owner(body.shape_find_owner(shape_index))
	return shape != null and shape.has_meta(FACADE_META)
