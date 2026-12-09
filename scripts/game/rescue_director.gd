class_name RescueDirector
extends Node3D
## Civilian rescues. Every so often someone near the hero ends up on a rooftop
## ledge, about to slip: an alert and a marker appear (RescueHud), and the
## hero has a few seconds to get there. Reach them on the ledge, or catch them
## when they fall (flying, swinging or running into them), and they're carried
## in the hero's arms to the ambulance a few blocks away: hand them over
## for a cheer, a "Rescued!" toast, and some health back. A missed catch ends
## on the street ("Too late").
##
## No input of its own: coming close does it, so it works the same on
## keyboard, gamepad and touch. A knocked-out hero puts the civilian down,
## where they wait to be picked up again.
##
## Co-op: each player's game runs its own rescues for its own hero (the
## civilian's state is plain data: no hero state to sync). The rescuer's game
## sends the civilian's state 10 times a second to players near it, who show it
## on a puppet (RescueCivilian.puppet), and tells them when it's over
## ("Player 2 rescued a civilian!" and the cheer). Created by Game; node name
## and path must match in every game for the RPCs.
##
## ?rescue=0 turns it off; ?rescue=SECONDS starts the first one that soon and
## then one every that many seconds (for videos and testing).

enum Outcome { RESCUED, MISSED, LOST }

## How soon after starting, and how often, a rescue comes (s, random between).
const FIRST_DELAY := Vector2(25.0, 45.0)
const INTERVAL := Vector2(90.0, 150.0)
## How far from the hero the ledge is (m). Nearer than this isn't a chase.
const LEDGE_RANGE := Vector2(40.0, 120.0)
## A ledge has to be at least this high above the street, or the fall isn't
## scary (m), and at most this high.
const MIN_FALL := 16.0
const MAX_FALL := 160.0
## Roof samples tried per physics tick, and in all before giving up for a while.
const SAMPLES_PER_TICK := 3
const MAX_SAMPLES := 90
const RETRY_DELAY := 4.0
## Where it's a roof: a flat enough surface.
const ROOF_NORMAL_Y := 0.85
## Walking to a roof's edge to find it: step and furthest (m); an edge is where
## the roof ends in a drop of at least EDGE_DROP.
const EDGE_STEP := 1.0
const EDGE_REACH := 60.0
const EDGE_DROP := 5.0
## Something this high above the street under a ledge still counts as the
## street (an awning), m.
const MAX_AWNING := 3.5
## The civilian stands this far in from the edge (m).
const EDGE_INSET := 0.8
## Seconds on the ledge before the slip.
const LEDGE_TIME := 12.0
## The ambulance is this far from where the civilian is (world m).
const DROP_DISTANCE := Vector2(90.0, 260.0)
## A civilian that nobody is near gives up (m from the hero), and a put-down one
## waits this long (s).
const ABANDON_DISTANCE := 500.0
const WAIT_TIME := 45.0
## How long a cheering civilian and a toast stay.
const CHEER_TIME := 5.0
const TOAST_TIME := 4.0
## Health the hero gets back for a rescue.
const REWARD_HEALTH := 30.0
## Co-op: the civilian's state goes out this often (s), and a puppet nobody
## has heard of in PUPPET_TIMEOUT s goes.
const SEND_INTERVAL := 0.1
const PUPPET_TIMEOUT := 3.0

signal rescued(count: int)
signal ended(outcome: Outcome)
## Another player's game says they rescued someone near us.
signal peer_rescued(player: int)

@export var hero: Hero
@export var city: CityStreamer
## The HUD layer RescueHud is added to, and the game's HUD for notices.
@export var hud: CanvasLayer

var civilian: RescueCivilian
var drop_zone: RescueDropZone
var rescued_count := 0
## What the toast in the middle of the screen says, and the seconds (of game
## time, so a slow recording keeps it as long) it has left.
var toast := ""
var toast_color := Color.WHITE
var toast_left := 0.0
## Seconds left before a civilian on a ledge slips.
var ledge_left := 0.0
## For tests and videos: turned off, or a rescue every this many seconds (0: the usual).
var enabled := true
var interval_override := 0.0

var _cooldown := 0.0
var _search_left := 0
var _street_height := 0.0
var _outward := Vector3.ZERO
var _last_hero := Vector3.INF
var _wait_left := 0.0
var _cheer_left := 0.0
var _clear_after := 0.0
var _send_left := 0.0
var _hud: RescueHud
var _puppets := {}  # player number -> RescueCivilian (others' rescues, shown here)
var _puppet_seen := {}  # player number -> msec of the last update
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	process_physics_priority = 5  # after the hero's own
	if LaunchOptions.has("rescue"):
		var seconds := LaunchOptions.get_string("rescue").to_float()
		enabled = seconds > 0.0
		interval_override = maxf(seconds, 0.0)
	_cooldown = _next_delay(true)
	if hud:
		_hud = RescueHud.new()
		_hud.name = "RescueHud"
		_hud.director = self
		_hud.hero = hero
		hud.add_child(_hud)
		hud.move_child(_hud, 0)  # under every menu


## Starts a rescue as soon as a ledge is found (for tests and videos).
func trigger_now() -> void:
	_cooldown = 0.0
	enabled = true


## Whether a rescue is going on.
func is_active() -> bool:
	return civilian != null and is_instance_valid(civilian)


func _process(delta: float) -> void:
	toast_left = maxf(toast_left - delta, 0.0)


func _physics_process(delta: float) -> void:
	_prune_puppets()
	if hero == null or hero.frozen or hero.is_remote():
		return
	if not is_active():
		_search(delta)
		return
	var here := hero.world_position()
	if civilian.state == RescueCivilian.State.CHEERING:
		_cheer_left -= delta
		if _cheer_left <= 0.0:
			_clear()
		_send(delta)
		_last_hero = here
		return
	if civilian.state == RescueCivilian.State.FAILED:
		_cheer_left -= delta
		if _cheer_left <= 0.0:
			_clear()
		return
	if here.distance_to(civilian.world_position) > ABANDON_DISTANCE and civilian.state != RescueCivilian.State.CARRIED:
		_finish(Outcome.LOST)
		return
	match civilian.state:
		RescueCivilian.State.LEDGE:
			ledge_left -= delta
			if _reaches(here):
				_pick_up()
			elif ledge_left <= 0.0:
				_slip()
		RescueCivilian.State.FALLING:
			civilian.fall(delta, get_world_3d().direct_space_state)
			if _reaches(here):
				_pick_up()
		RescueCivilian.State.WAITING:
			_wait_left -= delta
			if _reaches(here):
				_pick_up()
			elif _wait_left <= 0.0:
				_finish(Outcome.LOST)
		RescueCivilian.State.CARRIED:
			_carry()
	_last_hero = here
	_send(delta)


## Whether the hero got to the civilian this tick: close to it now, or at any
## time between the last tick and now (heroes fly 2.5 m a tick).
func _reaches(here: Vector3) -> bool:
	if hero.mode.name == &"KnockedOut":
		return false
	var chest := Vector3.UP * 0.9
	var center := civilian.center()
	var from := (_last_hero if _last_hero != Vector3.INF else here) + chest
	var nearest := Geometry3D.get_closest_point_to_segment(center, from, here + chest)
	return nearest.distance_to(center) <= RescueCivilian.CATCH_RADIUS


# --- Finding a ledge ---------------------------------------------------------

## Counts down to the next rescue, then looks a few rooftops over per tick
## until a ledge turns up.
func _search(delta: float) -> void:
	if not enabled:
		return
	if _search_left <= 0:
		_cooldown -= delta
		if _cooldown > 0.0 or not _hero_can_be_asked():
			return
		_search_left = MAX_SAMPLES
	var space := get_world_3d().direct_space_state
	for i in SAMPLES_PER_TICK:
		_search_left -= 1
		var ledge := find_ledge(space, hero.global_position, _ahead(), _rng)
		if not ledge.is_empty():
			_search_left = 0
			_start(ledge)
			return
	if _search_left <= 0:
		_cooldown = RETRY_DELAY  # nothing suitable round here: try again soon


func _hero_can_be_asked() -> bool:
	if hero.mode.name == &"KnockedOut" or hero.is_in_water():
		return false
	if city and hero.world_position().y - _ground(hero.world_position()) > 150.0:
		return false  # (too high up to hear anyone)
	return true


func _ground(world: Vector3) -> float:
	var height := city.ground_height_at(world, 0.5)
	return 0.0 if is_nan(height) else height


## The horizontal way the camera looks (the hero's way when it doesn't).
func _ahead() -> Vector3:
	var aim := Vector3(hero.input.aim.x, 0.0, hero.input.aim.z)
	return aim.normalized() if aim.length() > 0.1 else hero.forward()


## Looks for a rooftop ledge `LEDGE_RANGE` away from `around` (scene space),
## mostly ahead: a random spot's roof, then walks toward `around` over the
## roof to its edge, which has to drop at least MIN_FALL to the street.
## Returns {feet: scene-space point inset from the edge, outward: level unit
## vector off the edge, street: height of the street below}, or {}.
static func find_ledge(space: PhysicsDirectSpaceState3D, around: Vector3, ahead: Vector3,
		rng: RandomNumberGenerator) -> Dictionary:
	var angle := atan2(ahead.x, -ahead.z) + rng.randf_range(-1.1, 1.1)
	var distance := rng.randf_range(LEDGE_RANGE.x, LEDGE_RANGE.y)
	var spot := around + Vector3(sin(angle), 0.0, -cos(angle)) * distance
	var top := clampf(around.y + 80.0, 400.0, WorldOrigin.CEILING)  # (above the tallest towers)
	var roof := _surface(space, Vector3(spot.x, top, spot.z), top + 100.0)
	if roof.is_empty() or roof.normal.y < ROOF_NORMAL_Y or roof.position.y < around.y - 250.0:
		return {}
	var toward := Vector3(around.x - spot.x, 0.0, around.z - spot.z).normalized()
	var at: Vector3 = roof.position
	var edge := Vector3.INF
	var street := 0.0
	var steps := int(EDGE_REACH / EDGE_STEP)
	for step in steps:
		var next := at + toward * EDGE_STEP
		var below := _surface(space, next + Vector3.UP * 1.0, 400.0)
		if below.is_empty():
			return {}  # (nothing loaded there)
		if below.position.y < roof.position.y - EDGE_DROP:
			edge = at
			street = below.position.y
			break
		if absf(below.position.y - roof.position.y) > 1.0 or below.normal.y < ROOF_NORMAL_Y:
			return {}  # a different roof, or a step: not a clean ledge
		at = Vector3(next.x, below.position.y, next.z)
	if edge == Vector3.INF:
		return {}
	# What's below: the street, with nothing in between to land on (a lower roof, a
	# setback, a bridge) except a low awning or so: the fall must be one the
	# hero can catch in the air.
	for out: float in [1.5, 3.0]:
		var from := edge + toward * out + Vector3.UP * 1.0
		var first := _surface(space, from, 600.0)
		var ground := _surface(space, from, 600.0, true)
		if first.is_empty() or ground.is_empty() or first.position.y - ground.position.y > MAX_AWNING:
			return {}
		street = ground.position.y
	var fall := edge.y - street
	if fall < MIN_FALL or fall > MAX_FALL:
		return {}
	# No parapet or sign in the way of the fall.
	var clear := PhysicsRayQueryParameters3D.create(edge + Vector3.UP * 1.0, edge + Vector3.UP * 1.0 + toward * 3.0,
		CityStreamer.COLLISION_LAYER)
	if not space.intersect_ray(clear).is_empty():
		return {}
	return {feet = edge - toward * EDGE_INSET, outward = toward, street = street}


## The first surface straight down from `from`, `length` m. With `lowest`, the
## last one in the way instead (past roofs, onto the ground).
static func _surface(space: PhysicsDirectSpaceState3D, from: Vector3, length: float, lowest := false) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * length, CityStreamer.COLLISION_LAYER)
	var hit := space.intersect_ray(query)
	if not lowest or hit.is_empty():
		return hit
	var last := hit
	for k in 6:
		query.from = hit.position + Vector3.DOWN * 0.05
		hit = space.intersect_ray(query)
		if hit.is_empty():
			break
		last = hit
	return last


# --- A rescue ----------------------------------------------------------------

func _start(ledge: Dictionary) -> void:
	var feet: Vector3 = WorldOrigin.to_world(ledge.feet)
	_outward = ledge.outward
	_street_height = ledge.street
	civilian = RescueCivilian.create(feet, atan2(-_outward.x, -_outward.z))
	add_child(civilian)
	civilian.landed.connect(_on_landed)
	ledge_left = LEDGE_TIME
	_last_hero = Vector3.INF
	_make_drop_zone(feet)
	_sound(&"scream", civilian.center())
	_notify("Someone is stuck on a rooftop ledge!")
	_send_left = 0.0


func _slip() -> void:
	_sound(&"scream", civilian.center(), 3.0)
	civilian.slip(_outward)


func _pick_up() -> void:
	civilian.set_state(RescueCivilian.State.CARRIED)
	civilian.carrier = hero
	_sound(&"powerup", civilian.center(), -4.0, 1.3)
	if drop_zone == null:
		_make_drop_zone(civilian.world_position)
	_notify("Got them! Take them to the ambulance")


## Lays the carried civilian across the hero's arms and checks for the ambulance.
func _carry() -> void:
	if hero.mode.name == &"KnockedOut":
		_put_down()
		return
	var feet := hero.get_visual_position() + Vector3.UP * RescueCivilian.CARRY_UP + hero.forward() * RescueCivilian.CARRY_FORWARD
	var head := hero.forward().cross(Vector3.UP)  # toward the hero's right
	civilian.hold_at(WorldOrigin.to_world(feet), head)
	if drop_zone and drop_zone.is_reached(hero.world_position()):
		_hand_over()


func _put_down() -> void:
	var feet := hero.world_position()
	var ground := _ground_below(feet)
	civilian.carrier = null
	civilian.world_position = Vector3(feet.x, ground, feet.z)
	civilian.set_state(RescueCivilian.State.WAITING)
	_wait_left = WAIT_TIME
	_notify("You dropped them! Pick them up again")


func _hand_over() -> void:
	rescued_count += 1
	civilian.carrier = null
	civilian.world_position = drop_zone.world_position
	civilian.tilt = Vector3.ZERO
	civilian.facing = hero.facing + PI
	civilian.set_state(RescueCivilian.State.CHEERING)
	_cheer_left = CHEER_TIME
	hero.health = minf(hero.health + REWARD_HEALTH, Hero.MAX_HEALTH)
	_burst(civilian.world_position)
	_sound(&"powerup", civilian.center())
	GameAudio.play_later(&"powerup", 0.35, civilian)
	_show_toast("RESCUED!", Color(0.45, 1.0, 0.55))
	rescued.emit(rescued_count)
	ended.emit(Outcome.RESCUED)
	_tell_ended(Outcome.RESCUED)
	_send_left = 0.0


func _on_landed(world_position: Vector3, speed: float) -> void:
	civilian.collapse(Vector3(civilian.velocity.x, -2.0, civilian.velocity.z) * 0.4)
	_cheer_left = 6.0
	_sound(&"body_fall", world_position)
	Combat.raise_danger(world_position, 35.0)
	_show_toast("TOO LATE!", Color(1.0, 0.45, 0.3))
	_notify("Missed them. The paramedics are on their way")
	_free_drop_zone()
	ended.emit(Outcome.MISSED)
	_tell_ended(Outcome.MISSED)


func _finish(outcome: Outcome) -> void:
	_notify("They found their own way down")
	ended.emit(outcome)
	_tell_ended(outcome)
	_clear()


## Removes the civilian and the ambulance, and schedules the next rescue.
func _clear() -> void:
	if is_active():
		civilian.queue_free()
	civilian = null
	_free_drop_zone()
	_cooldown = _next_delay(false)
	_search_left = 0
	_last_hero = Vector3.INF


func _free_drop_zone() -> void:
	if drop_zone and is_instance_valid(drop_zone):
		drop_zone.queue_free()
	drop_zone = null


func _next_delay(first: bool) -> float:
	if interval_override > 0.0:
		return interval_override * (0.4 if first else 1.0)
	var range_ := FIRST_DELAY if first else INTERVAL
	return _rng.randf_range(range_.x, range_.y)


# --- The ambulance -----------------------------------------------------------

## Puts the ambulance on a sidewalk 90-260 m from `near_world`.
func _make_drop_zone(near_world: Vector3) -> void:
	var site := _pick_drop_site(near_world)
	_free_drop_zone()
	drop_zone = RescueDropZone.create(site.position, site.yaw, site.ambulance)
	add_child(drop_zone)


## {position: world, yaw, ambulance: whether to draw one} for a drop zone
## near `near_world`: a sidewalk lane's point from the city's lanes, else a
## spot on the street's level found by looking down.
func _pick_drop_site(near_world: Vector3) -> Dictionary:
	if city:
		var lanes := city.lanes_near(near_world, DROP_DISTANCE.y)
		var best := {}
		var best_score := -INF
		for attempt in 24:
			if lanes.is_empty():
				break
			var lane: PackedVector3Array = lanes.pick_random()
			var k := _rng.randi() % (lane.size() - 1)
			var point := lane[k].lerp(lane[k + 1], _rng.randf())
			var away := Vector2(point.x - near_world.x, point.z - near_world.z).length()
			if away < DROP_DISTANCE.x or away > DROP_DISTANCE.y:
				continue
			var ground := city.ground_height_at(point, 1.5)
			if is_nan(ground) or absf(ground - point.y) > 1.0:
				continue  # (not loaded yet, or a roof)
			var score := -absf(away - 150.0) + _rng.randf() * 30.0
			if score > best_score:
				best_score = score
				var tangent := (lane[k + 1] - lane[k])
				best = {position = Vector3(point.x, ground, point.z), yaw = atan2(-tangent.x, -tangent.z), ambulance = true}
		if not best.is_empty():
			return best
	# Without lanes: somewhere level with the street below the ledge.
	var space := get_world_3d().direct_space_state
	for attempt in 40:
		var angle := _rng.randf() * TAU
		var distance := _rng.randf_range(DROP_DISTANCE.x, DROP_DISTANCE.y)
		var at := WorldOrigin.to_local(near_world) + Vector3(sin(angle), 0.0, -cos(angle)) * distance
		var hit := _surface(space, Vector3(at.x, _street_height + 4.0, at.z), 20.0)
		if not hit.is_empty() and absf(hit.position.y - _street_height) < 2.0:
			return {position = WorldOrigin.to_world(hit.position), yaw = angle, ambulance = false}
	var fallback := near_world + Vector3(DROP_DISTANCE.x, 0.0, 0.0)
	fallback.y = _street_height
	return {position = fallback, yaw = 0.0, ambulance = false}


## The ground height at a world position (the street, else where it is).
func _ground_below(world: Vector3) -> float:
	var from := WorldOrigin.to_local(world) + Vector3.UP * 1.0
	var hit := _surface(get_world_3d().direct_space_state, from, 6.0)
	return WorldOrigin.to_world(hit.position).y if not hit.is_empty() else world.y


# --- Feedback ----------------------------------------------------------------

## A sound at a world position.
func _sound(sound: StringName, world: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	GameAudio.play(sound, WorldOrigin.to_local(world), volume_db, pitch)


func _show_toast(text: String, color: Color) -> void:
	toast = text
	toast_color = color
	toast_left = TOAST_TIME


## A line at the top of the screen (the HUD's notices).
func _notify(text: String) -> void:
	var game_hud := _game_hud()
	if game_hud:
		game_hud.notify(text)


func _game_hud() -> GameHud:
	return hud.get_node_or_null("GameHud") as GameHud if hud else null


## Confetti where a civilian was handed over.
func _burst(world: Vector3) -> void:
	var particles := CPUParticles3D.new()
	particles.emitting = true
	particles.one_shot = true
	particles.amount = 60
	particles.lifetime = 2.2
	particles.explosiveness = 1.0
	particles.direction = Vector3.UP
	particles.spread = 50.0
	particles.initial_velocity_min = 6.0
	particles.initial_velocity_max = 11.0
	particles.gravity = Vector3(0.0, -9.0, 0.0)
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.18, 0.18)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mesh.material = material
	particles.mesh = mesh
	var colors := Gradient.new()
	colors.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	colors.colors = PackedColorArray([Color.hex(0xff4d4dff), Color.hex(0xffd23fff), Color.hex(0x4dff88ff),
		Color.hex(0x4da6ffff), Color.hex(0xd24dffff)])
	colors.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	particles.color_initial_ramp = colors
	particles.position = WorldOrigin.to_local(world) + Vector3.UP * 1.2
	var holder := Node3D.new()
	holder.add_to_group("floating")  # stays put through an origin shift
	add_child(holder)
	holder.position = particles.position
	particles.position = Vector3.ZERO
	holder.add_child(particles)
	get_tree().create_timer(3.0).timeout.connect(holder.queue_free)


# --- Co-op -------------------------------------------------------------------

## Sends the civilian's state to players near it (10 times a second).
func _send(delta: float) -> void:
	if not Net.is_online() or not is_active():
		return
	_send_left -= delta
	if _send_left > 0.0:
		return
	_send_left = SEND_INTERVAL
	var state := encode(civilian)
	for id in Combat.players_near(civilian.world_position):
		_civilian_state.rpc_id(id, state)


## What goes over the network for a civilian: [state, world position of its
## feet, facing, tilt].
static func encode(source: RescueCivilian) -> Array:
	return [int(source.state), source.world_position, source.facing, source.tilt]


## Puts a civilian where a state sent by `encode` says.
static func apply_state(target: RescueCivilian, state: Array) -> bool:
	if state.size() != 4 or typeof(state[0]) != TYPE_INT or typeof(state[1]) != TYPE_VECTOR3 \
			or typeof(state[3]) != TYPE_VECTOR3:
		return false
	var value: int = state[0]
	if value < 0 or value > RescueCivilian.State.FAILED:
		return false
	var feet: Vector3 = state[1]
	if not feet.is_finite() or not (state[3] as Vector3).is_finite():
		return false
	target.world_position = feet
	target.facing = float(state[2])
	target.tilt = state[3]
	if target.state != value:
		if value == RescueCivilian.State.FAILED:
			target.collapse(Vector3.ZERO)
		else:
			target.set_state(value as RescueCivilian.State)
	return true


@rpc("any_peer", "call_remote", "unreliable")
func _civilian_state(state: Array) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var puppet: RescueCivilian = _puppets.get(sender)
	if puppet == null or not is_instance_valid(puppet):
		if state.size() != 4 or typeof(state[1]) != TYPE_VECTOR3:
			return
		puppet = RescueCivilian.create(state[1], 0.0, true)
		puppet.name = "Puppet%d" % sender
		add_child(puppet)
		_puppets[sender] = puppet
	_puppet_seen[sender] = Time.get_ticks_msec()
	apply_state(puppet, state)


func _tell_ended(outcome: Outcome) -> void:
	if not Net.is_online() or not is_active():
		return
	for id in Combat.players_near(civilian.world_position):
		_rescue_ended.rpc_id(id, int(outcome), civilian.world_position)


## The game running a rescue says it's over.
@rpc("any_peer", "call_remote", "reliable")
func _rescue_ended(outcome: int, world_position: Vector3) -> void:
	var sender := multiplayer.get_remote_sender_id()
	var puppet: RescueCivilian = _puppets.get(sender)
	if outcome == Outcome.RESCUED:
		if puppet and is_instance_valid(puppet):
			apply_state(puppet, [int(RescueCivilian.State.CHEERING), world_position, puppet.facing, Vector3.ZERO])
		_burst(world_position)
		_sound(&"powerup", world_position, -2.0)
		_notify("%s rescued a civilian!" % Net.player_name(sender))
		peer_rescued.emit(sender)
		_forget_puppet_later(sender, CHEER_TIME)
	else:
		_forget_puppet_later(sender, 1.0)


func _forget_puppet_later(sender: int, seconds: float) -> void:
	_puppet_seen[sender] = Time.get_ticks_msec() + int(seconds * 1000.0) - int(PUPPET_TIMEOUT * 1000.0)



func _prune_puppets() -> void:
	if _puppets.is_empty():
		return
	var now := Time.get_ticks_msec()
	for id: int in _puppets.keys():
		var puppet: RescueCivilian = _puppets[id]
		if not is_instance_valid(puppet) or now - int(_puppet_seen.get(id, 0)) > int(PUPPET_TIMEOUT * 1000.0):
			if is_instance_valid(puppet):
				puppet.queue_free()
			_puppets.erase(id)
			_puppet_seen.erase(id)
