class_name CarriedObject
extends Node3D
## Something a hero picked up with super strength (see CarryManager): a car
## from traffic or parked at the curb, a piece of street furniture, or a
## knocked-out thug. It's lifted overhead, carried, and thrown, flies on a
## ballistic arc that knocks standing thugs down, then lies where it landed
## for a while and shrinks away (a prop then comes back where it stood).
##
## Cars and furniture are drawn as one instance of the city's own MultiMesh
## mesh and material (the shaders turn an instance to its yaw only, so a
## thrown car spins like a frisbee). A thug is the real Thug node, posed lying
## down; thrown, it's a ragdoll again and this object only follows its hips to
## find what it hits. Copies of what another player carries (`local` false) fly
## and land the same way but hit nothing: their game does the hitting.

signal finished

enum Kind { CAR, PROP, BODY }
enum State { HELD, FLYING, RESTING, SHRINKING }

## Per kind: how hard it's thrown (m/s), where its center is above its base
## (m, a guess for the thug), how far from its center it hits thugs (m), how
## many thugs it knocks down before it stops cold, and the radius of the
## blast where it lands (0: none).
const THROW_SPEED: Array[float] = [30.0, 36.0, 32.0]
const HIT_RADIUS: Array[float] = [2.6, 1.5, 1.5]
const PIERCE: Array[int] = [3, 1, 1]
const LAND_BLAST: Array[float] = [6.0, 3.5, 0.0]
## What a car, a prop and a body weigh on landing: camera shake 0..1.
const LAND_SHAKE: Array[float] = [0.8, 0.35, 0.0]
const GRAVITY := 22.0
## A thing that has landed lies this long (s), then shrinks away over SHRINK_TIME.
const REST_TIME := 9.0
const SHRINK_TIME := 1.0
## Flying this long without landing gives up (s).
const MAX_FLIGHT := 8.0
## Bounces lose this much speed, and slide a bit.
const RESTITUTION := 0.3
const FRICTION := 0.6
## A landed car is crushed to this share of its height.
const CRUSH := 0.8
## Where the held thing's base is above the hero's feet (m), by kind.
const HOLD_HEIGHT: Array[float] = [1.9, 2.1, 2.3]
## Held bodies are turned this far off the way the hero faces (radians), and
## pushed this far along the Thug node's own forward (m): the node's origin is
## at the feet and the death pose lies out along -Z.
const BODY_YAW := PI * 0.5
const BODY_SHIFT := Vector3(0.0, 0.0, 0.9)

var kind := Kind.CAR
var state := State.HELD
## Our game made it (we pick, hit and put it back); else it's a drawn copy.
var local := true
## Lifting: 0 at the spot it was picked from, 1 overhead (CarryManager sets it).
var lift := 0.0
## Where it was picked from (world position), and the yaw it had there.
var lift_from := Vector3.ZERO
var lift_yaw := 0.0
var velocity := Vector3.ZERO
var yaw := 0.0
var spin := 0.0
var label := "thing"
## The instance's size in meters (a car's length, height and again length; a
## prop's width, height, width), color and custom data (see city_props.gd).
var scale_size := Vector3.ONE
var color := Color.BLACK
var custom := Color.BLACK
## Mesh and material to draw with (not for bodies).
var mesh: Mesh
var material: Material
## A body: the thug (ours), or null for a copy (drawn as a plain shape).
var thug: Thug
## Called once it's gone, so a prop comes back where it stood.
var restore := Callable()
## Where it stood, in the world, for peers to find the same piece (props).
var source_type := -1

var _instance: MultiMeshInstance3D
var _multimesh: MultiMesh
var _own_material: ShaderMaterial
var _material_sync := 0.0
var _hits_left := 1
var _bounces := 0
var _landed_blast := false
var _flight_time := 0.0
var _rest_time := 0.0
var _roll := 0.0
var _crush := 1.0
var _shrink := 1.0
var _last_hips := Vector3.ZERO


## A car (a Traffic.take_car description, or a parked car's data).
static func make_car(description: Dictionary, car_material: Material) -> CarriedObject:
	var object := CarriedObject.new()
	object.kind = Kind.CAR
	object.label = "car"
	object.mesh = description.mesh
	object.material = car_material
	var model: int = description.model
	var size := PropMeshes.CAR_SIZES[model]
	object.scale_size = Vector3(description.length, size.z, description.length)
	object.color = Color(description.paint, 0.0, 0.0, 0.0)
	object.custom = Color(description.yaw, model, description.seed, 16.0)
	object.yaw = description.yaw
	return object


## A piece of street furniture or a parked car, from its instance data.
static func make_prop(multimesh: MultiMesh, instance_index: int, prop_label: String, prop_material: Material,
		is_car: bool) -> CarriedObject:
	var object := CarriedObject.new()
	object.kind = Kind.CAR if is_car else Kind.PROP
	object.label = prop_label
	object.mesh = multimesh.mesh
	object.material = prop_material
	var basis := multimesh.get_instance_transform(instance_index).basis
	object.scale_size = Vector3(basis.x.length(), basis.y.length(), basis.z.length())
	object.color = multimesh.get_instance_color(instance_index)
	object.custom = multimesh.get_instance_custom_data(instance_index)
	if is_car:
		object.color.g = 0.0
		object.custom.a = 16.0  # a moving car's shader parts
	object.yaw = object.custom.r
	return object


## A thug's body (ours to carry): the Thug node stays where it is in the scene.
static func make_body(downed: Thug) -> CarriedObject:
	var object := CarriedObject.new()
	object.kind = Kind.BODY
	object.label = "body"
	object.thug = downed
	object.scale_size = Vector3(0.6, 0.4, 1.8)
	return object


## What peers need to draw a copy: the instance's size, color and custom data.
func describe() -> PackedFloat32Array:
	return PackedFloat32Array([scale_size.x, scale_size.y, scale_size.z, color.r, color.g, color.b, color.a,
		custom.r, custom.g, custom.b, custom.a])


## A copy of another player's thing, drawn from a description.
static func from_description(thing_kind: int, data: PackedFloat32Array, thing_mesh: Mesh, thing_material: Material) -> CarriedObject:
	var object := CarriedObject.new()
	object.kind = clampi(thing_kind, 0, Kind.BODY) as Kind
	object.local = false
	if object.kind == Kind.BODY:
		object.scale_size = Vector3(0.6, 0.4, 1.8)
		return object
	object.mesh = thing_mesh
	object.material = thing_material
	object.scale_size = Vector3(data[0], data[1], data[2])
	object.color = Color(data[3], data[4], data[5], data[6])
	object.custom = Color(data[7], data[8], data[9], data[10])
	object.yaw = object.custom.r
	return object


func _ready() -> void:
	add_to_group("floating")
	_hits_left = PIERCE[kind]
	if kind == Kind.BODY:
		if thug:
			thug.begin_carried()
		else:
			_add_body_shape()
		return
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.use_custom_data = true
	_multimesh.mesh = mesh
	_multimesh.instance_count = 1
	# Its shader draws far past the node's own box: keep it from being culled.
	_instance = MultiMeshInstance3D.new()
	_instance.multimesh = _multimesh
	_instance.material_override = material
	if kind == Kind.CAR and material is ShaderMaterial:
		# A car draws a dark patch on the ground under it, which would hang in
		# the air: a copy of the material (same shader, so nothing compiles)
		# pushes it below the ground until the car lies down.
		_own_material = (material as ShaderMaterial).duplicate() as ShaderMaterial
		_instance.material_override = _own_material
		_sync_material()
	_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_instance.extra_cull_margin = 8.0
	add_child(_instance)
	_draw_instance()


## What peers see of a carried body: a plain dark shape lying across the shoulders.
func _add_body_shape() -> void:
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.22
	capsule.height = 1.7
	var shape := MeshInstance3D.new()
	shape.mesh = capsule
	shape.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	shape.position = Vector3(0.0, 0.0, 0.0)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.22, 0.25, 0.32)
	paint.roughness = 0.9
	shape.material_override = paint
	add_child(shape)


func _exit_tree() -> void:
	_put_back()


## The base point (on the ground, under the middle) of what's held, turned to
## `facing` (the hero's yaw), over `anchor` (the hero's feet, scene space).
func hold_at(anchor: Vector3, facing: float) -> void:
	var right := Vector3(cos(facing), 0.0, -sin(facing))
	var held_yaw := atan2(right.x, right.z)
	var overhead := anchor + Vector3.UP * HOLD_HEIGHT[kind]
	var t := smoothstep(0.0, 1.0, lift)
	var from := WorldOrigin.to_local(lift_from)
	global_position = from.lerp(overhead, t) + Vector3.UP * sin(t * PI) * 0.7
	yaw = lerp_angle(lift_yaw, held_yaw, t)
	if kind == Kind.BODY and thug:
		var turn := Basis(Vector3.UP, facing + BODY_YAW)
		thug.global_transform = Transform3D(turn, global_position + turn * BODY_SHIFT)
	_draw_instance()


## Let go of it with a velocity (and a spin about its height, rad/s).
func launch(throw_velocity: Vector3, throw_spin: float) -> void:
	state = State.FLYING
	velocity = throw_velocity
	spin = throw_spin
	_flight_time = 0.0
	_bounces = 0
	_hits_left = PIERCE[kind]
	_landed_blast = false
	if kind == Kind.BODY and thug:
		thug.end_carried(throw_velocity)
		_last_hips = _hips()
	_draw_instance()


func is_flying() -> bool:
	return state == State.FLYING


## A thing at rest can be picked up again.
func is_resting() -> bool:
	return state == State.RESTING


## Picked up again from where it lies.
func regrab() -> void:
	state = State.HELD
	_crush = 1.0
	_shrink = 1.0
	lift = 0.0
	lift_from = WorldOrigin.to_world(global_position)
	lift_yaw = yaw
	velocity = Vector3.ZERO


## Wherever it is, for aiming at and putting down: the middle of it.
func center() -> Vector3:
	return global_position + Vector3.UP * scale_size.y * 0.5


## Copies the city's car material's settings (the time of day changes them) into
## ours, apart from the shadow patch, which only shows once the car lies down.
func _sync_material() -> void:
	var source := material as ShaderMaterial
	for uniform: Dictionary in source.shader.get_shader_uniform_list():
		var uniform_name: String = uniform.name
		if uniform_name != "shadow_offset":
			_own_material.set_shader_parameter(uniform_name, source.get_shader_parameter(uniform_name))
	var resting := state == State.RESTING or state == State.SHRINKING
	_own_material.set_shader_parameter("shadow_offset", Vector3(0.03 if resting else -80.0, 0.002, 0.04))


func _process(delta: float) -> void:
	if _own_material:
		_material_sync -= delta
		if _material_sync <= 0.0:
			_material_sync = 0.5
			_sync_material()


func _physics_process(delta: float) -> void:
	match state:
		State.FLYING:
			if kind == Kind.BODY and thug:
				_follow_body(delta)
			else:
				_fly(delta)
		State.RESTING:
			_rest_time += delta
			if _rest_time >= REST_TIME:
				state = State.SHRINKING
		State.SHRINKING:
			_shrink -= delta / SHRINK_TIME
			if _shrink <= 0.0:
				finished.emit()
				queue_free()
			else:
				_draw_instance()


func _fly(delta: float) -> void:
	_flight_time += delta
	velocity.y -= GRAVITY * delta
	yaw += spin * delta
	_roll = fposmod(_roll + velocity.length() * delta * 0.6, TAU)
	var half := scale_size.y * 0.5
	var middle := global_position + Vector3.UP * half
	if local and _hits_left > 0 and velocity.length() > 8.0:
		var push := Vector3(velocity.x, 0.0, velocity.z).normalized() * 18.0 + Vector3.UP * 8.0
		var knocked := Combat.strike(middle, HIT_RADIUS[kind], 100.0, push, true)
		if knocked > 0:
			_hits_left -= 1
			GameAudio.play(&"punch_heavy", middle)
			if _hits_left <= 0:
				velocity = Vector3(velocity.x * 0.25, maxf(velocity.y, 0.0) * 0.3 + 3.0, velocity.z * 0.25)
	var step := velocity * delta
	var probe := minf(half + 0.2, 1.0)
	var length := step.length()
	var hit := {}
	if length > 0.0001:
		var space := get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(middle, middle + step.normalized() * (length + probe),
			CityStreamer.COLLISION_LAYER)
		hit = space.intersect_ray(query)
	if hit.is_empty():
		global_position += step
	else:
		_touch(hit, middle, probe)
	if _flight_time > MAX_FLIGHT:
		_settle(global_position)
	_draw_instance()


## Hit something solid: bounce off it, or lie down on it.
func _touch(hit: Dictionary, middle: Vector3, probe: float) -> void:
	var normal: Vector3 = hit.normal
	var point: Vector3 = hit.position
	var speed := velocity.length()
	global_position = point + normal * probe - Vector3.UP * scale_size.y * 0.5
	if not _landed_blast and speed > 6.0:
		_landed_blast = true
		_impact(point, speed)
	_bounces += 1
	var into := velocity.dot(normal)
	var tangent := velocity - normal * into
	velocity = tangent * FRICTION - normal * into * RESTITUTION
	spin *= 0.5
	if normal.y > 0.6 and (velocity.length() < 5.0 or _bounces >= 3):
		_settle(point)
	elif _bounces >= 6:
		_settle(point)


## Lies down at a ground point.
func _settle(ground: Vector3) -> void:
	state = State.RESTING
	velocity = Vector3.ZERO
	spin = 0.0
	_rest_time = 0.0
	var space := get_world_3d().direct_space_state
	var down := PhysicsRayQueryParameters3D.create(ground + Vector3.UP * 1.5, ground + Vector3.DOWN * 40.0,
		CityStreamer.COLLISION_LAYER)
	var floor_hit := space.intersect_ray(down)
	global_position = floor_hit.position if not floor_hit.is_empty() else ground
	if kind == Kind.CAR:
		_crush = CRUSH
		_material_sync = 0.0
	_draw_instance()


## The thing slams down: a shockwave that knocks thugs around it down (ours
## only), the sound, and the shake.
func _impact(point: Vector3, speed: float) -> void:
	GameAudio.play(&"slam" if kind == Kind.CAR else &"debris", point)
	if kind == Kind.CAR:
		GameAudio.play(&"debris", point)
	if not local:
		return
	var radius := LAND_BLAST[kind]
	var power := clampf(speed / 30.0, 0.4, 1.0)
	if radius > 0.0:
		Combat.shockwave(point, radius * lerpf(0.7, 1.0, power), 100.0, 14.0 * power)
	Combat.impact.emit(point, LAND_SHAKE[kind] * power)


## A thrown body is a ragdoll again: follow its hips, and hit thugs they pass.
func _follow_body(delta: float) -> void:
	_flight_time += delta
	var hips := _hips()
	var speed := (hips - _last_hips).length() / maxf(delta, 0.0001)
	_last_hips = hips
	global_position = hips
	if local and _hits_left > 0 and speed > 7.0:
		var along := Vector3(velocity.x, 0.0, velocity.z).normalized()
		var knocked := Combat.strike(hips, HIT_RADIUS[kind], 100.0, along * 16.0 + Vector3.UP * 7.0, true)
		if knocked > 0:
			_hits_left -= 1
			GameAudio.play(&"punch_heavy", hips)
	if _flight_time > 0.6 and speed < 2.0 or _flight_time > MAX_FLIGHT:
		finished.emit()
		queue_free()


func _hips() -> Vector3:
	if thug == null or not is_instance_valid(thug):
		return global_position
	return thug.ground_position() + Vector3.UP * 0.4


## Puts the prop it was taken from back (when it's gone).
func _put_back() -> void:
	if restore.is_valid():
		restore.call()
		restore = Callable()


func _draw_instance() -> void:
	if _multimesh == null:
		return
	var grow := _shrink * _shrink
	var size := Vector3(scale_size.x, scale_size.y * _crush, scale_size.z) * grow
	_multimesh.set_instance_transform(0, Transform3D(Basis.from_scale(size), Vector3.ZERO))
	_multimesh.set_instance_color(0, Color(color.r, color.g, fposmod(_roll, TAU) if kind == Kind.CAR else color.b, color.a))
	_multimesh.set_instance_custom_data(0, Color(wrapf(yaw, -PI, PI), custom.g, custom.b, custom.a))
