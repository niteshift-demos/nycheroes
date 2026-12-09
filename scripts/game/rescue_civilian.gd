class_name RescueCivilian
extends Node3D
## A civilian in trouble (see RescueDirector): standing on a rooftop ledge about
## to slip, tumbling through the air, carried in the hero's arms, safe and
## cheering, or (a missed catch) a heap on the street.
##
## It is the same mannequin and clothes as a Pedestrian, but not a Pedestrian:
## it follows no lane. Its position is kept in world space (feet) and turned
## into scene space every frame, so it survives a floating-origin shift without
## being in the "floating" group (its ragdoll, when it has one, is moved by
## hand like a Thug's). In co-op each player's game runs its own rescues; other
## players see a `puppet` of it that RescueDirector places from what the
## rescuer's game sends (state, position, tilt).

enum State { LEDGE, FALLING, CARRIED, WAITING, CHEERING, FAILED }

const MODEL_SCENE := preload("res://assets/characters/mannequin/mannequin.glb")
## Height of the body's center above its feet: the tumble and the lying
## carry turn about it.
const CENTER_HEIGHT := 0.9
const GRAVITY := 22.0
## A slipped civilian falls no faster than this (m/s): fast enough to be
## scary, slow enough to be caught by a hero flying in from a block away.
const TERMINAL_SPEED := 22.0
## How fast it slides off the ledge (m/s), and for how long (s) it falls
## through the roof's own edge before landing counts: it starts standing on
## the roof, a little way in from the edge.
const SLIP_PUSH := 3.5
const SLIP_GRACE := 0.35
const SLIP_DRAG := 2.5
## The hero catches or picks up anyone this close to the body's center (m).
const CATCH_RADIUS := 3.0
## Where it lies in the carrier's arms, from the carrier's feet: up and forward (m).
const CARRY_UP := 1.15
const CARRY_FORWARD := 0.45

signal landed(world_position: Vector3, speed: float)

var state := State.LEDGE
## Where its feet are, in world space.
var world_position := Vector3.ZERO
var velocity := Vector3.ZERO
## Another player's game owns it: only shows what it's told.
var puppet := false
## Tilt of the body about its center (radians; yaw is the way it faces).
var tilt := Vector3.ZERO
## The way it faces (yaw, radians).
var facing := 0.0
## While carried, the hero holding it: it is drawn in that hero's arms at the
## hero's smoothed (drawn) position rather than where the last physics tick was.
var carrier: Hero

var _pivot: Node3D
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _warmup: SkinWarmup
var _ragdoll: PhysicalBoneSimulator3D
var _bone_offsets: Array[Vector3] = []
var _tumble_rate := Vector3.ZERO
var _shown := -1
var _grace := 0.0
## For a puppet: where it is drawn, easing toward `world_position`, which only
## changes as often as the network says.
var _drawn := Vector3.INF


static func create(feet: Vector3, yaw: float, is_puppet := false) -> RescueCivilian:
	var civilian := RescueCivilian.new()
	civilian.name = "RescueCivilian"
	civilian.puppet = is_puppet
	civilian.world_position = feet
	civilian.facing = yaw
	return civilian


func _ready() -> void:
	_pivot = Node3D.new()
	_pivot.name = "Pivot"
	_pivot.position = Vector3.UP * CENTER_HEIGHT
	add_child(_pivot)
	var model := Node3D.new()
	model.name = "Model"
	model.position = Vector3.DOWN * CENTER_HEIGHT
	_pivot.add_child(model)
	var character := MODEL_SCENE.instantiate() as Node3D
	character.transform = Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)  # like pedestrian.tscn
	model.add_child(character)
	NpcLook.paint_pedestrian(model)
	_player = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_skeleton = model.find_child("Skeleton3D", true, false) as Skeleton3D
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		(mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_warmup = SkinWarmup.add_to(model, &"Idle")
	WorldOrigin.shifted.connect(_on_origin_shifted)
	_pivot.rotation = Vector3(0.0, facing, 0.0)
	_show(state)
	_place()


## Where the body's center is, in world space.
func center() -> Vector3:
	return world_position + Vector3.UP * CENTER_HEIGHT


## Whether it still needs saving (on a ledge, falling, or put down).
func is_helpless() -> bool:
	return state == State.LEDGE or state == State.FALLING or state == State.WAITING


## Switches state (and the animation that goes with it).
func set_state(value: State) -> void:
	state = value
	if is_inside_tree():
		_show(value)


## Falls off the ledge, pushed `outward` (level, unit).
func slip(outward: Vector3) -> void:
	velocity = outward * SLIP_PUSH
	_grace = SLIP_GRACE
	_tumble_rate = Vector3(randf_range(1.0, 2.2), 0.0, randf_range(-1.0, 1.0))
	set_state(State.FALLING)


## Moves it for one physics tick of falling (gravity up to TERMINAL_SPEED),
## stopping on whatever it hits, which it reports with `landed`.
func fall(delta: float, space: PhysicsDirectSpaceState3D) -> void:
	velocity.y = maxf(velocity.y - GRAVITY * delta, -TERMINAL_SPEED)
	var drag := exp(-SLIP_DRAG * delta)  # the push off the ledge dies away: they fall straight down
	velocity.x *= drag
	velocity.z *= drag
	var from := WorldOrigin.to_local(world_position)
	var to := from + velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 0.5, to + Vector3.DOWN * 0.1, CityStreamer.COLLISION_LAYER)
	_grace = maxf(_grace - delta, 0.0)
	var hit := space.intersect_ray(query) if _grace <= 0.0 else {}
	if hit:
		world_position = WorldOrigin.to_world(hit.position)
		landed.emit(world_position, -velocity.y)
		return
	world_position = WorldOrigin.to_world(to)
	tilt += _tumble_rate * delta


## Makes it a heap on the ground: a ragdoll thrown by `launch`.
func collapse(launch: Vector3) -> void:
	set_state(State.FAILED)
	if _player:
		_player.pause()
	_ragdoll = Ragdoll.start(_skeleton, launch)


## Cradled in the hero's arms: its center at `center_world`, lying face up
## across them with its head toward `head_dir` (level, unit).
func hold_at(center_world: Vector3, head_dir: Vector3) -> void:
	world_position = center_world - Vector3.UP * CENTER_HEIGHT
	facing = atan2(head_dir.x, head_dir.z)
	tilt = Vector3(PI * 0.5, 0.0, 0.0)


func _process(delta: float) -> void:
	if state == State.FAILED:
		return
	if state == State.CARRIED and is_instance_valid(carrier):
		var forward := carrier.forward()
		var arms := carrier.get_visual_position() + Vector3.UP * CARRY_UP + forward * CARRY_FORWARD
		hold_at(WorldOrigin.to_world(arms), forward.cross(Vector3.UP))
	if state == State.WAITING or state == State.LEDGE or state == State.CHEERING:
		tilt = tilt.lerp(Vector3.ZERO, 1.0 - exp(-8.0 * delta))
	_pivot.rotation = Vector3(tilt.x, facing + tilt.y, tilt.z)
	_place()


func _place() -> void:
	if puppet:
		if _drawn == Vector3.INF or _drawn.distance_to(world_position) > 12.0:
			_drawn = world_position
		_drawn = _drawn.lerp(world_position, 1.0 - exp(-14.0 * get_process_delta_time()))
		position = WorldOrigin.to_local(_drawn)
	else:
		position = WorldOrigin.to_local(world_position)


func _show(value: State) -> void:
	if _player == null or _shown == value:
		return
	_shown = value
	match value:
		State.LEDGE:
			_play(&"Idle_Talking", 2.2)  # waving, frightened
		State.FALLING:
			_play(&"Jump", 2.5)  # arms flailing
		State.CARRIED, State.WAITING:
			_play(&"Idle", 0.6)
		State.CHEERING:
			_play(&"Dance", 1.0)


func _play(animation: StringName, speed: float) -> void:
	if _player.assigned_animation != animation:
		_player.play(animation, 0.2)
	_player.speed_scale = speed


func _physics_process(_delta: float) -> void:
	if state != State.FAILED or _ragdoll == null:
		return
	_bone_offsets.clear()
	for bone in _ragdoll.get_children():
		_bone_offsets.append((bone as Node3D).global_position - global_position)


func _on_origin_shifted(delta: Vector3) -> void:
	# Ragdoll bodies are simulated in world space and don't follow the node.
	if _ragdoll == null:
		return
	position -= delta
	var bones := _ragdoll.get_children()
	for i in mini(bones.size(), _bone_offsets.size()):
		var body := bones[i] as PhysicalBone3D
		if (body.global_position - global_position).distance_to(_bone_offsets[i]) > delta.length() * 0.5:
			body.global_position -= delta
