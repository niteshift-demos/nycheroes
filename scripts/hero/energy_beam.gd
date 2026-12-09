class_name EnergyBeam
extends Node3D
## A held eye beam. Only the local hero raycasts and spends energy. Remote
## heroes draw their sampled beam state and use the same impact visuals.

const RANGE := 42.0
## A full meter fires for 2.5 seconds. Empty beams need a release and a
## quarter charge before they can restart.
const DRAIN := 0.4
const RECHARGE := 0.38
const RECHARGE_DELAY := 0.65
const RESTART_ENERGY := 0.25
## Discrete hits make knockback readable and limit co-op combat messages.
const HIT_INTERVAL := 0.24
const HIT_DAMAGE := 26.0
const MASK := Combat.WORLD_LAYER | Combat.NPC_LAYER | Trains.COLLISION_LAYER
const EYE_HEIGHT := 1.63
const EYE_DEPTH := 0.15
const SURFACE_OFFSET := 0.025
const SCORCH_TIME := 2.2
const SCORCH_INTERVAL := 0.14
const SCORCH_LIMIT := 12
const BEAM_SHADER := preload("res://shaders/energy_beam.gdshader")
const SCORCH_SHADER := preload("res://shaders/energy_scorch.gdshader")

var energy := 1.0
var depleted := false
var active := false
## Sent with the hero snapshot. A zero normal means there is no contact.
var world_end := Vector3.ZERO
var impact_normal := Vector3.ZERO
var scorch_surface := false

var _recharge_delay := 0.0
var _release_required := false
var _hit_cooldown := 0.0
var _scorch_cooldown := 0.0
var _last_scorch := Vector3.INF
var _hero: Hero
var _ray := PhysicsRayQueryParameters3D.new()
var _core: MeshInstance3D
var _halo: MeshInstance3D
var _flare: MeshInstance3D
var _scorches: Array[MeshInstance3D] = []
var _scorch_ages := PackedFloat32Array()
var _next_scorch := 0


func setup(hero: Hero) -> void:
	_hero = hero
	_ray.collision_mask = MASK
	_ray.hit_from_inside = true
	set_process(false)


func can_fire() -> bool:
	return not _hero.frozen and _hero.hurt_time <= 0.0 and not _hero.is_in_water() \
		and _hero.mode.name in [&"OnFoot", &"Flight"]


func tick(delta: float) -> void:
	_hit_cooldown = maxf(_hit_cooldown - delta, 0.0)
	var held := _hero.input.beam_held
	if not held:
		_release_required = false
	if depleted and energy >= RESTART_ENERGY and not _release_required:
		depleted = false
	if held and can_fire() and not depleted:
		_fire(delta)
		return
	active = false
	_recharge_delay = maxf(_recharge_delay - delta, 0.0)
	if _recharge_delay <= 0.0:
		energy = minf(energy + RECHARGE * delta, 1.0)


func _fire(delta: float) -> void:
	var aim := _hero.input.aim.normalized()
	var eye := _hero.global_position + Vector3.UP * EYE_HEIGHT
	var muzzle := eye + aim * EYE_DEPTH
	var aim_from := _hero.input.beam_camera_world
	var target := muzzle + aim * RANGE
	# Aim at the screen center, then raycast again from the hero. The camera
	# can see around a corner, but the beam still stops at the corner.
	if aim_from.is_finite():
		var view_origin := WorldOrigin.to_local(aim_from)
		var view_end := view_origin + aim * (RANGE + view_origin.distance_to(muzzle))
		var view_hit := _cast(view_origin, view_end)
		target = view_hit.get("position", view_end)
	var to_target := target - muzzle
	if to_target.dot(aim) <= 0.0:
		to_target = aim * 0.05
	var end := muzzle + (to_target + to_target.normalized() * 0.06).limit_length(RANGE)
	var hit := _cast(eye, end)
	var thug := hit.get("collider") as Thug
	var normal: Vector3 = hit.get("normal", Vector3.ZERO)
	var body := hit.get("collider") as CollisionObject3D
	_hero.face_toward(aim)
	apply_visual(true, WorldOrigin.to_world(hit.get("position", end)), normal,
		body != null and body.collision_layer & Combat.WORLD_LAYER != 0)
	if thug and _hit_cooldown <= 0.0:
		var push := Vector3(aim.x, 0.0, aim.z).normalized() * 7.5 + Vector3.UP * 0.8
		Combat.beam_hit(thug, HIT_DAMAGE, push)
		_hit_cooldown = HIT_INTERVAL
	energy = maxf(energy - DRAIN * delta, 0.0)
	_recharge_delay = RECHARGE_DELAY
	if energy <= 0.0001:
		energy = 0.0
		depleted = true
		_release_required = true


func _cast(from: Vector3, to: Vector3) -> Dictionary:
	_ray.from = from
	_ray.to = to
	# The mask excludes the hero, pedestrians and ragdolls.
	return get_world_3d().direct_space_state.intersect_ray(_ray)


## Applies presentation only. Remote copies never do damage or spend energy.
func apply_visual(firing: bool, endpoint := Vector3.ZERO, normal := Vector3.ZERO, leaves_mark := false) -> void:
	if firing and not active:
		GameAudio.play(&"powerup", _hero.global_position, -4.0, 1.28)
	active = firing
	world_end = endpoint
	impact_normal = normal
	scorch_surface = leaves_mark
	if firing:
		set_process(true)


func _process(delta: float) -> void:
	if active:
		_draw_beam()
	elif _core:
		_core.hide()
		_halo.hide()
		_flare.hide()
	_scorch_cooldown -= delta
	if active and scorch_surface and not impact_normal.is_zero_approx() and _scorch_cooldown <= 0.0:
		if world_end.distance_squared_to(_last_scorch) > 0.25 or _scorch_cooldown <= -SCORCH_TIME:
			_add_scorch()
	var visible_marks := false
	for i in _scorches.size():
		_scorch_ages[i] += delta
		var alpha := 1.0 - smoothstep(0.45, SCORCH_TIME, _scorch_ages[i])
		_scorches[i].visible = alpha > 0.0
		if alpha > 0.0:
			(_scorches[i].material_override as ShaderMaterial).set_shader_parameter("scorch_opacity", alpha)
			visible_marks = true
	if not active and not visible_marks:
		_last_scorch = Vector3.INF
		set_process(false)


func _draw_beam() -> void:
	if not _core:
		var tube := CylinderMesh.new()
		tube.height = 1.0
		tube.top_radius = 1.0
		tube.bottom_radius = 1.0
		tube.radial_segments = 8
		tube.rings = 0
		_core = _make_mesh(tube, BEAM_SHADER, Color(1.0, 0.9, 0.67), 1.0)
		_halo = _make_mesh(tube, BEAM_SHADER, Color(1.0, 0.18, 0.035), 0.40)
		var spark := SphereMesh.new()
		spark.radial_segments = 8
		spark.rings = 4
		_flare = _make_mesh(spark, BEAM_SHADER, Color(1.0, 0.47, 0.08), 0.88)
	var end := WorldOrigin.to_local(world_end)
	var eye := _hero.get_visual_position() + Vector3.UP * EYE_HEIGHT
	var ray := end - eye
	var length := ray.length()
	if length <= EYE_DEPTH:
		_core.hide()
		_halo.hide()
	else:
		var direction := ray / length
		var tube_basis := Basis.looking_at(direction, _up_hint(direction)) * Basis(Vector3.RIGHT, PI * 0.5)
		var center := eye + direction * (length + EYE_DEPTH) * 0.5
		_draw_tube(_core, tube_basis, center, length - EYE_DEPTH, 0.045)
		_draw_tube(_halo, tube_basis, center, length - EYE_DEPTH, 0.13)
	_flare.visible = not impact_normal.is_zero_approx()
	if _flare.visible:
		_flare.global_position = end + impact_normal * 0.08
		_flare.scale = Vector3.ONE * (0.42 + 0.16 * sin(Time.get_ticks_msec() * 0.023))


func _draw_tube(mesh: MeshInstance3D, basis: Basis, center: Vector3, length: float, radius: float) -> void:
	mesh.global_transform = Transform3D(basis * Basis.from_scale(Vector3(radius, length, radius)), center)
	mesh.show()


func _add_scorch() -> void:
	var slot := _next_scorch
	_next_scorch = (_next_scorch + 1) % SCORCH_LIMIT
	if slot == _scorches.size():
		var quad := QuadMesh.new()
		quad.size = Vector2(0.95, 0.95)
		var mark := _make_mesh(quad, SCORCH_SHADER, Color.WHITE, 1.0)
		mark.add_to_group("floating")
		_scorches.append(mark)
		_scorch_ages.append(0.0)
	_scorches[slot].global_transform = Transform3D(
		Basis.looking_at(-impact_normal, _up_hint(impact_normal)),
		WorldOrigin.to_local(world_end) + impact_normal * SURFACE_OFFSET)
	_scorch_ages[slot] = 0.0
	_last_scorch = world_end
	_scorch_cooldown = SCORCH_INTERVAL


func _make_mesh(geometry: Mesh, shader: Shader, tint: Color, opacity: float) -> MeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = shader
	if shader == BEAM_SHADER:
		material.set_shader_parameter("beam_tint", tint)
		material.set_shader_parameter("beam_strength", opacity)
	var mesh := MeshInstance3D.new()
	mesh.top_level = true
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.mesh = geometry
	mesh.material_override = material
	add_child(mesh)
	return mesh


static func _up_hint(direction: Vector3) -> Vector3:
	return Vector3.RIGHT if absf(direction.y) > 0.95 else Vector3.UP
