class_name CarryManager
extends Node
## Super strength, the world's side of it: finds what the hero can pick up
## (a car in traffic or parked at the curb, a hydrant, bench, trash can, bike
## rack or parking meter on the sidewalk, a knocked-out thug), takes it out of
## the city, holds it over the hero's head, and throws it along the aim. See
## CarryMode (the hero's side), CarriedObject (the thing itself and its flight)
## and CarryPrompt (what the HUD says).
##
## Taking a car out of traffic removes it from the sim (Traffic.take_car); a
## prop is hidden in its tile's MultiMesh by rewriting the buffer (CityProps
## keeps each tile's small furniture and parked cars as the "carry_props"
## meta of their MultiMeshInstance3D, because a MultiMesh can't be read back
## on every renderer). Whatever is thrown lies where it landed, can be picked
## up again, shrinks away after a while, and the prop it came from is back
## where it stood.
##
## Co-op: every game draws what the other players carry. When we pick
## something up, throw it or put it down, near players are told (reliably); in
## their games a CarriedObject copy is held over our hero's copy, then flies the
## same arc and lies where it lands. Only our game hits thugs with it (through
## Combat, which tells everyone about the hits). A copy of a thug's body is a
## plain shape: the real one (run by our game) is hidden there until it's
## thrown, when it's cleared away.
##
## ?carry_demo=1 plays a short scripted demo for recording (CarryDemo).

## Reach (m) of a grab: how far from the hero a car's footprint, a prop or a
## body may be.
const REACH := CarryMode.REACH
## Looks for the best thing to pick up this often (s) while on foot.
const SCAN_INTERVAL := 0.2
## Marked pieces (CityProps small furniture's type in custom data), and what
## they're called.
const PROP_NAMES := {5: "hydrant", 8: "bench", 11: "trash can", 12: "bike rack", 13: "parking meter"}
const PARKED_CAR := 15
const PROPS_META := &"carry_props"
## A tile's pieces grouped by where they stand (see _grid), and the cells' size (m).
const GRID_META := &"carry_grid"
const GRID_CELL := 6.0
const PROPS_STRIDE := CityProps.STRIDE
const SMALL_NAME := "SmallFurniture"
const CARS_NAME := "ParkedCars"
## A throw's upward lob (added to the aim), and the cone (degrees) around the
## aim inside which a standing thug within AIM_RANGE gets the throw's arc to
## land on it.
const LOB := 0.12
const AIM_ASSIST_DEGREES := 9.0
const AIM_RANGE := 45.0
## How many landed things stay (ours, and the copies of other players').
const MAX_DEBRIS := 6
## The trajectory preview: dots, and how far apart in time (s).
const PREVIEW_DOTS := 30
const PREVIEW_STEP := 0.07

@export var hero: Hero
@export var city: CityStreamer
@export var players: PlayerSync

var traffic: Traffic
## While a throw swings, the aim stops following the camera (it's been decided).
var preview_aim_locked := false
## What to tell the player: set every tick (CarryPrompt draws it).
var prompt := ""
var prompt_target := Vector3.INF
## The thing being held (ours).
var held: CarriedObject

var _carry: CarryMode
var _target := {}
var _scan := 0.0
var _debris: Array[CarriedObject] = []
var _proxies := {}  # player id -> CarriedObject they hold (a copy)
var _proxy_debris: Array[CarriedObject] = []
var _locked_aim := Vector3.ZERO
var _preview: MultiMeshInstance3D
var _preview_ring: MeshInstance3D
var _demo: Node


func _ready() -> void:
	add_to_group("carry_manager")
	_carry = hero.get_mode(&"Carry") as CarryMode
	_carry.manager = self
	traffic = get_node_or_null("../Traffic") as Traffic
	_make_preview()
	var hud := get_node_or_null("../HUD")
	if hud:
		var carry_prompt := CarryPrompt.new()
		carry_prompt.manager = self
		carry_prompt.hero = hero
		hud.add_child(carry_prompt)
	Net.player_left.connect(_on_player_left)
	if LaunchOptions.has("carry_demo"):
		_demo = CarryDemo.new()
		_demo.name = "CarryDemo"
		_demo.manager = self
		_demo.hero = hero
		add_child(_demo)


func _physics_process(delta: float) -> void:
	_scan -= delta
	if held != null and not is_instance_valid(held):
		held = null
	if held != null and held.state == CarriedObject.State.HELD:
		_update_preview()
		prompt = "carry"
		_target = {}
		prompt_target = Vector3.INF
	else:
		_hide_preview()
		if _carry != hero.mode and hero.mode.name == &"OnFoot" and hero.grounded() and not hero.frozen:
			if _scan <= 0.0:
				_scan = SCAN_INTERVAL
				_target = _find_target()
			prompt = String(_target.get("label", ""))
			prompt_target = _target.get("position", Vector3.INF)
		else:
			_target = {}
			prompt = ""
			prompt_target = Vector3.INF


func _process(delta: float) -> void:
	if is_instance_valid(held) and held.state == CarriedObject.State.HELD:
		_hold(held, hero.get_visual_position(), hero.facing)
	for id: int in _proxies.keys():
		var object: CarriedObject = _proxies[id]
		var copy: Hero = players.remote_heroes.get(id) if players else null
		if not is_instance_valid(object) or copy == null:
			_drop_proxy(id)
			continue
		object.lift = minf(object.lift + delta / CarryMode.LIFT_TIME, 1.0)
		_hold(object, copy.get_visual_position(), copy.facing)


## Whether something is within reach to pick up (touch controls show GRAB then).
func can_grab() -> bool:
	return not _target.is_empty()


## What we're holding is carried: positions it over a hero's feet.
func _hold(object: CarriedObject, feet: Vector3, facing: float) -> void:
	object.hold_at(feet, facing)


# --- Picking up ---------------------------------------------------------

## Picks up the best thing within reach (see _find_target), or returns null.
func grab_best() -> CarriedObject:
	_target = _find_target()
	if _target.is_empty():
		return null
	var object := _take(_target)
	_target = {}
	if object == null:
		return null
	object.local = true
	if object.is_resting():
		object.regrab()
	else:
		object.lift_from = WorldOrigin.to_world(object.global_position)
		object.lift_yaw = object.yaw
		object.lift = 0.0
	var to := WorldOrigin.to_local(object.lift_from) - hero.global_position
	hero.face_toward(to)
	GameAudio.play(&"creak", hero.global_position + Vector3.UP, 0.0, 0.8)
	GameAudio.play(&"hero_effort", hero.global_position + Vector3.UP)
	Combat.raise_danger(hero.world_position(), 18.0)
	held = object
	_tell_grab(object)
	return object


## Describes the best candidate near the hero: {kind: "car"|"prop"|"body"|
## "debris", label, position (scene), score, ...} or {}.
func _find_target() -> Dictionary:
	var feet := hero.global_position
	var world := hero.world_position()
	var forward := hero.forward()
	var best := {}
	var best_score := INF
	var candidates: Array[Dictionary] = []
	if traffic:
		var slot := traffic.car_near(world, REACH)
		if slot >= 0:
			candidates.append({source = &"traffic", slot = slot, label = "car", distance = 0.0,
				position = traffic._at[slot] - WorldOrigin.offset})
	for object in _debris:
		if is_instance_valid(object) and object.is_resting() and object.local:
			var along := object.global_position - feet
			along.y = 0.0
			var edge := maxf(along.length() - maxf(object.scale_size.x, object.scale_size.z) * 0.4, 0.0)
			if edge < REACH and absf(object.global_position.y - feet.y) < 3.0:
				candidates.append({source = &"debris", object = object, label = object.label,
					distance = edge, position = object.global_position})
	for thug in Combat.thugs:
		if thug.is_down() and not thug.puppet and not thug.carried:
			var lying := thug.ground_position() - feet
			if absf(lying.y) < 2.5 and Vector2(lying.x, lying.z).length() < REACH + 0.5:
				candidates.append({source = &"body", thug = thug, label = "knocked-out thug",
					distance = maxf(Vector2(lying.x, lying.z).length() - 1.2, 0.0), position = thug.ground_position()})
	if city:
		candidates.append_array(_scan_props(world, feet))
	for candidate in candidates:
		var at: Vector3 = candidate.get("position", Vector3.INF)
		var angle := 0.0
		if at != Vector3.INF:
			var toward := at - feet
			toward.y = 0.0
			if toward.length() > 0.5:
				angle = forward.angle_to(toward.normalized())
		# Mostly how far its edge is; a little how far its middle is, so a thug
		# or a bench underfoot wins over a car whose side you're touching.
		var middle := 0.0
		if at != Vector3.INF:
			middle = Vector2(at.x - feet.x, at.z - feet.z).length()
		var score: float = float(candidate.distance) + middle * 0.35 + angle * 0.8
		if score < best_score:
			best_score = score
			best = candidate
	return best


## Props near: the nearest hydrant, bench, bin, rack or meter and the nearest
## parked car in the tiles around the hero, as candidates.
func _scan_props(world: Vector3, feet: Vector3) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var best_small := {}
	var best_car := {}
	for tile in city.near_tile_nodes(world, REACH + 8.0):
		var transform := tile.global_transform
		var local := transform.affine_inverse() * feet
		for child in tile.get_children():
			var instance := child as MultiMeshInstance3D
			if instance == null or not instance.has_meta(PROPS_META):
				continue
			var is_car := instance.name == CARS_NAME
			var data: PackedFloat32Array = instance.get_meta(PROPS_META)
			# A parked car's middle can be half its length (6 m for a bus) off its footprint.
			var cells := 2 if is_car else 1
			var grid := _grid(instance, data)
			var cell := Vector2i(floori(local.x / GRID_CELL), floori(local.z / GRID_CELL))
			for gx in range(cell.x - cells, cell.x + cells + 1):
				for gz in range(cell.y - cells, cell.y + cells + 1):
					var members: PackedInt32Array = grid.get(Vector2i(gx, gz), PackedInt32Array())
					for i in members:
						var candidate := _prop_candidate(data, i, is_car, instance, transform, feet)
						if candidate.is_empty():
							continue
						if is_car:
							if best_car.is_empty() or float(candidate.distance) < float(best_car.distance):
								best_car = candidate
						elif best_small.is_empty() or float(candidate.distance) < float(best_small.distance):
							best_small = candidate
	if not best_small.is_empty():
		found.append(best_small)
	if not best_car.is_empty():
		found.append(best_car)
	return found


## Piece `i` of a tile's props as a candidate when it's within reach (and not
## hidden), else {}.
func _prop_candidate(data: PackedFloat32Array, i: int, is_car: bool, instance: MultiMeshInstance3D,
		transform: Transform3D, feet: Vector3) -> Dictionary:
	var b := i * PROPS_STRIDE
	if data[b] <= 0.01:
		return {}  # (hidden: picked up)
	var at := transform * Vector3(data[b + 3], data[b + 7], data[b + 11])
	var dx := at.x - feet.x
	var dz := at.z - feet.z
	if absf(at.y - feet.y) > 2.5:
		return {}
	var edge: float
	var type := int(data[b + 19] + 0.5)
	if is_car:
		# The oriented footprint: length data[b] along the yaw, width from the model.
		var model := clampi(int(data[b + 17] + 0.5), 0, PropMeshes.CAR_SIZES.size() - 1)
		var turned := Vector2(dx, dz).rotated(data[b + 16])
		var half := Vector2(PropMeshes.CAR_SIZES[model].y * 0.5, data[b] * 0.5)
		edge = Vector2(maxf(absf(turned.x) - half.x, 0.0), maxf(absf(turned.y) - half.y, 0.0)).length()
	else:
		if not PROP_NAMES.has(type):
			return {}
		edge = maxf(Vector2(dx, dz).length() - data[b] * 0.4, 0.0)
	if edge >= REACH:
		return {}
	return {source = &"prop", instance = instance, index = i, car = is_car, distance = edge, position = at,
		label = "parked car" if is_car else PROP_NAMES[type]}


## A tile's pieces by where they stand (cells of GRID_CELL meters, tile-local),
## made the first time the hero is near: scanning every piece of a tile's
## furniture and parked cars each time would take a few milliseconds.
func _grid(instance: MultiMeshInstance3D, data: PackedFloat32Array) -> Dictionary:
	if instance.has_meta(GRID_META):
		return instance.get_meta(GRID_META)
	var grid := {}
	for i in data.size() / PROPS_STRIDE:
		var b := i * PROPS_STRIDE
		var cell := Vector2i(floori(data[b + 3] / GRID_CELL), floori(data[b + 11] / GRID_CELL))
		var members: PackedInt32Array = grid.get(cell, PackedInt32Array())
		members.append(i)
		grid[cell] = members
	instance.set_meta(GRID_META, grid)
	return grid


## Takes the candidate out of the city and makes the object for it.
func _take(candidate: Dictionary) -> CarriedObject:
	match candidate.source:
		&"traffic":
			var description := traffic.take_car(candidate.slot)
			if description.is_empty():
				return null
			var object := CarriedObject.make_car(description, city.car_material)
			add_child(object)
			object.global_position = WorldOrigin.to_local(description.position)
			return object
		&"debris":
			var object: CarriedObject = candidate.object
			_debris.erase(object)
			return object
		&"body":
			var thug: Thug = candidate.thug
			var object := CarriedObject.make_body(thug)
			add_child(object)
			object.global_position = thug.ground_position()
			return object
		&"prop":
			var instance: MultiMeshInstance3D = candidate.instance
			if not is_instance_valid(instance):
				return null
			var is_car: bool = candidate.car
			var object := CarriedObject.make_prop(instance.multimesh, candidate.index, candidate.label,
				city.car_material if is_car else city.street_furniture_material, is_car)
			add_child(object)
			object.global_position = candidate.position
			object.source_type = 15 if is_car else int(object.custom.a + 0.5)
			object.restore = _hide_prop(instance, candidate.index)
			return object
	return null


## Hides one piece of a tile's props (scale to nothing). Returns the callable
## that puts it back.
func _hide_prop(instance: MultiMeshInstance3D, index: int) -> Callable:
	var data: PackedFloat32Array = instance.get_meta(PROPS_META)
	var b := index * PROPS_STRIDE
	var saved := Vector3(data[b], data[b + 5], data[b + 10])
	data[b] = 0.0
	data[b + 5] = 0.0
	data[b + 10] = 0.0
	instance.set_meta(PROPS_META, data)
	instance.multimesh.buffer = data
	return _show_prop.bind(instance, index, saved)


func _show_prop(instance: MultiMeshInstance3D, index: int, saved: Vector3) -> void:
	if not is_instance_valid(instance) or not instance.has_meta(PROPS_META):
		return
	var data: PackedFloat32Array = instance.get_meta(PROPS_META)
	var b := index * PROPS_STRIDE
	data[b] = saved.x
	data[b + 5] = saved.y
	data[b + 10] = saved.z
	instance.set_meta(PROPS_META, data)
	instance.multimesh.buffer = data


# --- Throwing -----------------------------------------------------------

## The direction a throw goes now: the camera's aim with a lob, and where a
## standing thug is nearly in line, the arc that lands on it.
func aim_direction() -> Vector3:
	if preview_aim_locked and _locked_aim != Vector3.ZERO:
		return _locked_aim
	var aim := hero.input.aim.normalized()
	var origin := _origin()
	var speed := CarriedObject.THROW_SPEED[held.kind] if is_instance_valid(held) else 30.0
	var direction := (aim + Vector3.UP * LOB).normalized()
	var best := deg_to_rad(AIM_ASSIST_DEGREES)
	for thug in Combat.thugs:
		if thug.is_down():
			continue
		var to := thug.body_center() - origin
		if to.length() > AIM_RANGE or to.length() < 3.0:
			continue
		var angle := aim.angle_to(to)
		if angle < best:
			var arc := solve_arc(origin, thug.body_center(), speed)
			if arc != Vector3.ZERO:
				best = angle
				direction = arc
	_locked_aim = direction if preview_aim_locked else Vector3.ZERO
	return direction


## The unit direction that throws at `speed` from one point onto another (the
## lower arc), or zero when it can't reach.
static func solve_arc(from: Vector3, to: Vector3, speed: float) -> Vector3:
	var flat := Vector3(to.x - from.x, 0.0, to.z - from.z)
	var distance := flat.length()
	var rise := to.y - from.y
	var g := CarriedObject.GRAVITY
	var inside := speed * speed * speed * speed - g * (g * distance * distance + 2.0 * rise * speed * speed)
	if inside < 0.0 or distance < 0.01:
		return Vector3.ZERO
	var tangent := (speed * speed - sqrt(inside)) / (g * distance)
	return (flat / distance + Vector3.UP * tangent).normalized()


## Where a throw starts: over the hero's head.
func _origin() -> Vector3:
	if is_instance_valid(held) and held.state == CarriedObject.State.HELD:
		return held.center()
	return hero.global_position + Vector3.UP * 2.4


## Throws what's held, along the aim.
func throw(object: CarriedObject) -> void:
	var direction := aim_direction()
	var speed := CarriedObject.THROW_SPEED[object.kind]
	_launch(object, direction * speed, TAU * 0.7 * (1.0 if randf() < 0.5 else -1.0))
	GameAudio.play(&"whoosh_heavy", object.global_position, 0.0, 0.8)
	GameAudio.play(&"hero_effort", hero.global_position + Vector3.UP)
	Combat.raise_danger(hero.world_position(), 25.0)
	Combat.impact.emit(hero.global_position, 0.25)
	preview_aim_locked = false


## Sets what's held down in front of the hero (dropped, not thrown).
func put_down(object: CarriedObject) -> void:
	if not is_instance_valid(object):
		return
	_launch(object, hero.forward() * 2.5 + Vector3.UP * 1.0, 0.0)
	GameAudio.play(&"debris", object.global_position, -8.0)


func _launch(object: CarriedObject, velocity: Vector3, spin: float) -> void:
	if object == held:
		held = null
	object.launch(velocity, spin)
	if object.kind != CarriedObject.Kind.BODY:
		_debris.append(object)
		while _debris.size() > MAX_DEBRIS:
			var oldest: CarriedObject = _debris.pop_front()
			if is_instance_valid(oldest) and oldest.state != CarriedObject.State.HELD:
				oldest.state = CarriedObject.State.SHRINKING
	object.finished.connect(func() -> void: _debris.erase(object))
	_tell_throw(object.global_position, velocity, spin)
	_scan = 0.0


# --- Trajectory preview -------------------------------------------------

func _make_preview() -> void:
	var dot := SphereMesh.new()
	dot.radius = 0.12
	dot.height = 0.24
	dot.radial_segments = 8
	dot.rings = 4
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = Color(1.0, 0.86, 0.3)
	paint.no_depth_test = true
	paint.render_priority = 10
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = dot
	multimesh.instance_count = PREVIEW_DOTS
	_preview = MultiMeshInstance3D.new()
	_preview.multimesh = multimesh
	_preview.material_override = paint
	_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview.extra_cull_margin = 200.0
	_preview.top_level = true
	_preview.visible = false
	add_child(_preview)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.9
	ring.outer_radius = 1.2
	ring.rings = 16
	ring.ring_segments = 6
	_preview_ring = MeshInstance3D.new()
	_preview_ring.mesh = ring
	_preview_ring.material_override = paint
	_preview_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview_ring.scale = Vector3(1.0, 0.1, 1.0)
	_preview_ring.top_level = true
	_preview_ring.visible = false
	add_child(_preview_ring)


func _hide_preview() -> void:
	_preview.visible = false
	_preview_ring.visible = false


## Draws the throw's arc and where it comes down, while holding something.
func _update_preview() -> void:
	var object := held
	if object.lift < 1.0:
		_hide_preview()
		return
	var velocity := aim_direction() * CarriedObject.THROW_SPEED[object.kind]
	var position := object.center()
	var space := hero.get_world_3d().direct_space_state
	var multimesh := _preview.multimesh
	var landed := false
	var landing := position
	for i in PREVIEW_DOTS:
		var shown := 1.0
		if landed:
			shown = 0.0
		else:
			var next_velocity := velocity + Vector3.DOWN * CarriedObject.GRAVITY * PREVIEW_STEP
			var next := position + next_velocity * PREVIEW_STEP
			var query := PhysicsRayQueryParameters3D.create(position, next, CityStreamer.COLLISION_LAYER)
			var hit := space.intersect_ray(query)
			if hit.is_empty():
				position = next
				velocity = next_velocity
			else:
				position = hit.position
				landing = hit.position
				landed = true
				shown = 0.0
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * shown), position))
	_preview.global_transform = Transform3D.IDENTITY
	_preview.visible = true
	_preview_ring.visible = landed
	if landed:
		_preview_ring.global_position = landing + Vector3.UP * 0.08


# --- Co-op ----------------------------------------------------------------

func _near_players() -> Array[int]:
	if not Net.is_online():
		return []
	return Combat.players_near(hero.world_position())


func _tell_grab(object: CarriedObject) -> void:
	var body_id := object.thug.net_id if object.thug else 0
	for id in _near_players():
		_net_grab.rpc_id(id, object.kind, object.describe(), object.lift_from, object.source_type, body_id)


func _tell_throw_to(position: Vector3, velocity: Vector3, spin: float) -> void:
	for id in _near_players():
		_net_throw.rpc_id(id, WorldOrigin.to_world(position), velocity, spin)


func _tell_throw(position: Vector3, velocity: Vector3, spin: float) -> void:
	_tell_throw_to(position, velocity, spin)


## Another player picked something up. data: the instance's size, color and custom data.
@rpc("any_peer", "call_remote", "reliable")
func _net_grab(kind: int, data: PackedFloat32Array, source: Vector3, source_type: int, body_id: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var copy: Hero = players.remote_heroes.get(sender) if players else null
	if copy == null or data.size() != 11 or not source.is_finite():
		return
	_drop_proxy(sender)
	_clear_proxy_debris_near(source)
	var is_car := kind == CarriedObject.Kind.CAR
	var mesh: Mesh = PropMeshes.car() if is_car else _small_mesh()
	var material: Material = city.car_material if is_car else city.street_furniture_material
	var object := CarriedObject.from_description(kind, data, mesh, material)
	object.label = "thing"
	object.lift_from = source
	object.lift_yaw = object.yaw
	add_child(object)
	object.global_position = WorldOrigin.to_local(source)
	if kind == CarriedObject.Kind.PROP and PROP_NAMES.has(source_type):
		object.restore = _hide_near(source, false)
	elif kind == CarriedObject.Kind.CAR and source_type == PARKED_CAR:
		object.restore = _hide_near(source, true)
	if kind == CarriedObject.Kind.BODY:
		var thug := Combat.thug_by_id(body_id)
		if thug and thug.puppet and thug.run_by == sender:
			thug.visible = false
			object.set_meta(&"puppet", thug)
	_proxies[sender] = object


## The other player threw (or put down) what they held.
@rpc("any_peer", "call_remote", "reliable")
func _net_throw(world_position: Vector3, velocity: Vector3, spin: float) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var object: CarriedObject = _proxies.get(sender)
	if object == null or not is_instance_valid(object) or not world_position.is_finite() or not velocity.is_finite():
		return
	_proxies.erase(sender)
	if object.has_meta(&"puppet"):
		var puppet: Thug = object.get_meta(&"puppet")
		if is_instance_valid(puppet):
			puppet.queue_free()
	object.global_position = WorldOrigin.to_local(world_position)
	object.launch(velocity.limit_length(80.0), clampf(spin, -10.0, 10.0))
	if object.kind != CarriedObject.Kind.BODY:
		_proxy_debris.append(object)
		while _proxy_debris.size() > MAX_DEBRIS * 2:
			var oldest: CarriedObject = _proxy_debris.pop_front()
			if is_instance_valid(oldest):
				oldest.queue_free()
	var thrown := velocity.length() > 5.0
	if thrown:
		(players.remote_heroes[sender].get_mode(&"Carry") as CarryMode).begin_swing()
		GameAudio.play(&"whoosh_heavy", object.global_position, 0.0, 0.8)


func _drop_proxy(id: int) -> void:
	var object: CarriedObject = _proxies.get(id)
	_proxies.erase(id)
	if is_instance_valid(object):
		if object.has_meta(&"puppet"):
			var puppet: Thug = object.get_meta(&"puppet")
			if is_instance_valid(puppet):
				puppet.visible = true
		object.queue_free()


func _on_player_left(id: int) -> void:
	_drop_proxy(id)


## A copy lying near a spot is gone: someone picked it up again.
func _clear_proxy_debris_near(source: Vector3) -> void:
	for object in _proxy_debris.duplicate():
		if is_instance_valid(object) and WorldOrigin.to_world(object.global_position).distance_to(source) < 1.5:
			_proxy_debris.erase(object)
			object.restore = Callable()
			object.queue_free()


## Hides the piece (small furniture or a parked car) standing at a world
## position in our tiles, so a copy of it carried by someone else isn't there
## twice. Returns what puts it back.
func _hide_near(world: Vector3, cars: bool) -> Callable:
	if city == null:
		return Callable()
	for tile in city.near_tile_nodes(world, 2.0):
		for child in tile.get_children():
			var instance := child as MultiMeshInstance3D
			if instance == null or not instance.has_meta(PROPS_META) or (instance.name == CARS_NAME) != cars:
				continue
			var data: PackedFloat32Array = instance.get_meta(PROPS_META)
			var transform := tile.global_transform
			for i in data.size() / PROPS_STRIDE:
				var b := i * PROPS_STRIDE
				if data[b] <= 0.01:
					continue
				var at := transform * Vector3(data[b + 3], data[b + 7], data[b + 11])
				if at.distance_to(WorldOrigin.to_local(world)) < 0.6:
					return _hide_prop(instance, i)
	return Callable()


static var _small: ArrayMesh


func _small_mesh() -> ArrayMesh:
	if _small == null:
		_small = PropMeshes.street_furniture_small()
	return _small
