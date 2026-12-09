class_name RescueDropZone
extends Node3D
## Where a rescued civilian is handed over: an ambulance on the street with
## flashing lights, and a green beacon over a ring on the sidewalk beside it.
## Built from plain boxes and unshaded materials (no new assets, no shaders).
## Its position is kept in world space (feet) and turned into scene space every
## frame, so it survives a floating-origin shift.

## The hero hands someone over within this far (level) of the middle (m).
const RADIUS := 5.0
## ... and no higher above it than this (m), so a flyby hands them over too.
const REACH_UP := 14.0
const BEACON_HEIGHT := 45.0
const FLASH_RATE := 4.0
const BEACON_COLOR := Color(0.25, 1.0, 0.45)

## The middle of the ring on the ground, in world space.
var world_position := Vector3.ZERO
## The way the ambulance points (yaw, radians).
var yaw := 0.0
## Put the ambulance beside the ring, `side` m to the right of the way it points.
var ambulance_offset := Vector3.ZERO

var _beacon: MeshInstance3D
var _ring: MeshInstance3D
var _lights: Array[MeshInstance3D] = []
var _light_materials: Array[StandardMaterial3D] = []
var _beacon_material: StandardMaterial3D
var _time := randf() * 10.0


static func create(feet: Vector3, facing: float, with_ambulance := true) -> RescueDropZone:
	var zone := RescueDropZone.new()
	zone.name = "RescueDropZone"
	zone.world_position = feet
	zone.yaw = facing
	if with_ambulance:
		zone.ambulance_offset = Vector3(4.2, 0.0, 0.0).rotated(Vector3.UP, facing)
	return zone


func _ready() -> void:
	_beacon_material = _unshaded(Color(BEACON_COLOR, 0.28), true)
	_beacon = _mesh(_cylinder(RADIUS * 0.55, BEACON_HEIGHT), _beacon_material)
	_beacon.position = Vector3.UP * BEACON_HEIGHT * 0.5
	_ring = _mesh(_cylinder(RADIUS, 0.12), _unshaded(Color(BEACON_COLOR, 0.35), true))
	_ring.position = Vector3.UP * 0.08
	if ambulance_offset != Vector3.ZERO:
		_build_ambulance()
	WorldOrigin.shifted.connect(func(_delta: Vector3) -> void: _place())
	_place()


## Whether a hero at `world_hero` is close enough to hand someone over.
func is_reached(world_hero: Vector3) -> bool:
	var offset := world_hero - world_position
	var level := Vector2(offset.x, offset.z).length()
	return level <= RADIUS and offset.y >= -3.0 and offset.y <= REACH_UP


func _process(delta: float) -> void:
	_time += delta
	_place()
	_beacon_material.albedo_color.a = 0.2 + 0.1 * sin(_time * 3.0)
	_ring.scale = Vector3.ONE * (1.0 + 0.05 * sin(_time * 3.0))
	var red_on := fmod(_time * FLASH_RATE, 2.0) < 1.0
	for i in _light_materials.size():
		var on := red_on == (i % 2 == 0)
		var color := Color(1.0, 0.1, 0.08) if i % 2 == 0 else Color(0.15, 0.35, 1.0)
		_light_materials[i].albedo_color = color if on else color.darkened(0.7)


func _place() -> void:
	position = WorldOrigin.to_local(world_position)


func _build_ambulance() -> void:
	var body := Node3D.new()
	body.name = "Ambulance"
	body.position = ambulance_offset
	body.rotation.y = yaw
	add_child(body)
	var white := _lit(Color(0.92, 0.92, 0.9))
	var red := _lit(Color(0.8, 0.08, 0.08))
	var glass := _lit(Color(0.08, 0.12, 0.18))
	var dark := _lit(Color(0.06, 0.06, 0.07))
	_box(body, Vector3(2.0, 1.9, 3.8), Vector3(0.0, 1.45, 0.9), white)  # the box
	_box(body, Vector3(2.0, 1.2, 1.5), Vector3(0.0, 1.05, -1.75), white)  # the cab
	_box(body, Vector3(1.9, 0.55, 0.1), Vector3(0.0, 1.45, -2.45), glass)  # windscreen
	_box(body, Vector3(2.04, 0.22, 4.0), Vector3(0.0, 1.0, 0.8), red)  # stripe
	_box(body, Vector3(2.02, 0.9, 0.08), Vector3(0.0, 1.4, 2.82), red)  # (back doors' cross)
	for side in [-1.0, 1.0]:
		_box(body, Vector3(0.1, 0.9, 0.3), Vector3(1.02 * side, 1.7, 0.9), red)  # cross
		_box(body, Vector3(0.1, 0.3, 0.9), Vector3(1.02 * side, 1.7, 0.9), red)
		for z in [-1.4, 2.0]:
			_box(body, Vector3(0.3, 0.7, 0.7), Vector3(1.0 * side, 0.45, z), dark)  # wheels
	for i in 2:
		var material := _unshaded(Color(1.0, 0.1, 0.08) if i == 0 else Color(0.15, 0.35, 1.0), false)
		_light_materials.append(material)
		_lights.append(_box(body, Vector3(0.5, 0.18, 0.3), Vector3(-0.45 + 0.9 * i, 2.5, -1.7), material))


func _box(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


func _mesh(mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return instance


func _cylinder(radius: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 24
	mesh.rings = 1
	return mesh


func _lit(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.6
	return material


## An unlit material; `glow` makes it see-through and added to what's behind it.
func _unshaded(color: Color, glow: bool) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	if glow:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
