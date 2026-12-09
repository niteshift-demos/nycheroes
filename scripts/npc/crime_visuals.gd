class_name CrimeVisuals
extends Node3D
## Renders the active dispatch without collision. The pursuit uses the city's
## car mesh and material, with the lead car and its pursuer on a shared path.

const BEAM_HEIGHT := 155.0
const CAR_GAP := 8.0

var car_material: Material
var waypoint: Vector3

var _beacon := Node3D.new()
var _cars: MultiMeshInstance3D
var _flash: MeshInstance3D
var _flash_material: StandardMaterial3D
var _path := Curve3D.new()
var _last_route := PackedVector3Array()


func _ready() -> void:
	add_child(_beacon)
	var ring := TorusMesh.new()
	ring.inner_radius = 4.2
	ring.outer_radius = 4.65
	ring.rings = 24
	ring.ring_segments = 8
	_mesh(_beacon, ring, _light(Color("#ffc36b")), Vector3.UP * 0.12)
	for width: float in [0.37, 1.8]:
		var pillar := CylinderMesh.new()
		pillar.bottom_radius = width
		pillar.top_radius = width * 0.35
		pillar.height = BEAM_HEIGHT
		pillar.radial_segments = 12
		var color := Color(1.0, 0.65, 0.23, 0.48 if width < 1.0 else 0.13)
		_mesh(_beacon, pillar, _light(color), Vector3.UP * BEAM_HEIGHT * 0.5)
	hide()


func update_call(call: Dictionary, phase_time: float) -> void:
	waypoint = call.point
	visible = call.phase != CrimeDispatch.Phase.STOPPED
	if not visible:
		return
	var pursuit: bool = call.phase == CrimeDispatch.Phase.PURSUIT
	if pursuit:
		_show_pursuit(call.route, phase_time)
	elif _cars:
		_cars.hide()
		_flash.hide()
	_beacon.global_position = WorldOrigin.to_local(waypoint)
	var pulse := 1.0 + sin(phase_time * 3.5) * 0.12
	_beacon.scale = Vector3(pulse, 1.0, pulse)


func _show_pursuit(route: PackedVector3Array, phase_time: float) -> void:
	if not _cars:
		_make_cars()
	if route != _last_route:
		_last_route = route
		_path.clear_points()
		for point in route:
			_path.add_point(point)
	var length := _path.get_baked_length()
	var progress := smoothstep(0.0, CrimeDispatch.PURSUIT_SECONDS, phase_time)
	var front := lerpf(CAR_GAP, length - 2.5, progress)
	_cars.show()
	_flash.show()
	for k in 2:
		var distance := front - k * CAR_GAP
		var point := _path.sample_baked(distance)
		var forward := _path.sample_baked(minf(distance + 0.5, length)) - point
		var yaw := atan2(forward.x, forward.z)
		var dimensions := PropMeshes.CAR_SIZES[0]
		var layout := Basis.from_scale(Vector3(dimensions.x, dimensions.z, dimensions.x))
		var where := WorldOrigin.to_local(point)
		_cars.multimesh.set_instance_transform(k, Transform3D(layout, where))
		_cars.multimesh.set_instance_custom_data(k, Color(yaw, 0.0, 0.1, 16.0))
		_cars.multimesh.set_instance_color(k, Color(6.0 if k == 0 else 0.0, 3.0 if progress > 0.85 else 1.0, fmod(distance * 3.0, TAU)))
		if k == 0:
			waypoint = point
		else:
			_flash.position = where + Vector3.UP * 1.52
			_flash.rotation.y = yaw
			_flash_material.albedo_color = Color("#ff3c3c") if int(phase_time * 8.0) % 2 == 0 else Color("#4f94ff")


func _make_cars() -> void:
	_cars = MultiMeshInstance3D.new()
	_cars.material_override = car_material
	_cars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cars := MultiMesh.new()
	cars.transform_format = MultiMesh.TRANSFORM_3D
	cars.use_colors = true
	cars.use_custom_data = true
	cars.mesh = PropMeshes.car()
	cars.instance_count = 2
	_cars.multimesh = cars
	add_child(_cars)
	var bar := BoxMesh.new()
	bar.size = Vector3(1.04, 0.16, 0.25)
	_flash_material = _light(Color("#ff3c3c"))
	_flash = _mesh(self, bar, _flash_material, Vector3.ZERO)


static func _mesh(parent: Node3D, mesh: Mesh, material: Material, at: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


static func _light(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	return material
