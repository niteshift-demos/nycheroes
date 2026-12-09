class_name LandmarkToken
extends Node3D
## A floating enamel jewel, or the short-lived ring and sparks when picked
## up. Small emissive meshes keep both effects visible in Compatibility.

const BURST_TIME := 0.85

var burst := false
var _age := 0.0
var _art := Node3D.new()
var _ring: MeshInstance3D
var _sparks: Array[MeshInstance3D] = []
var _gold: StandardMaterial3D
var _light: StandardMaterial3D


func _ready() -> void:
	add_to_group("floating")
	add_child(_art)
	_gold = _material(Color("#ffaa37"), 1.1)
	_light = _material(Color("#fff0a1"), 1.8)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.82
	ring.outer_radius = 0.89
	ring.rings = 24
	ring.ring_segments = 6
	_ring = _mesh(ring, _gold)
	var bead := BoxMesh.new()
	bead.size = Vector3.ONE * (0.16 if burst else 0.11)
	for i in (12 if burst else 3):
		var spark := _mesh(bead, _light)
		spark.rotation.z = PI * 0.25
		_sparks.append(spark)
	if not burst:
		var jewel := PrismMesh.new()
		jewel.size = Vector3(0.76, 1.23, 0.27)
		var top := _mesh(jewel, _light)
		top.position.y = 0.30
		top.scale.y = 0.5
		var bottom := _mesh(jewel, _gold)
		bottom.position.y = -0.30
		bottom.scale.y = 0.5
		bottom.rotation.z = PI


func _process(delta: float) -> void:
	_age += delta
	if burst:
		var progress := clampf(_age / BURST_TIME, 0.0, 1.0)
		if progress == 1.0:
			queue_free()
			return
		var spread := 1.0 - pow(1.0 - progress, 2.0)
		_ring.scale = Vector3.ONE * lerpf(0.6, 5.0, spread)
		for i in _sparks.size():
			var angle := TAU * float(i) / _sparks.size()
			_sparks[i].position = Vector3(cos(angle), 0.3 + 0.45 * sin(angle * 5.0), sin(angle)) * (0.7 + 5.6 * spread)
			_sparks[i].rotation.x += delta * 7.0
		_art.scale.y = 0.6 + spread * 0.4
		_gold.albedo_color.a = 1.0 - progress
		_light.albedo_color.a = 1.0 - progress
		return

	_art.position.y = sin(_age * 2.7) * 0.17
	_art.rotation.y = _age * 1.6
	_ring.rotation.z = 0.25 + 0.12 * sin(_age * 3.0)
	_light.emission_energy_multiplier = 1.0 + 0.65 * (0.5 + 0.5 * sin(_age * 5.0))
	for i in _sparks.size():
		var angle := _age * -1.65 + TAU * float(i) / _sparks.size()
		_sparks[i].position = Vector3(cos(angle), 0.6 * sin(angle * 2.0), sin(angle)) * 1.05
		_sparks[i].scale = Vector3.ONE * (0.75 + 0.45 * sin(angle * 2.0))


func _material(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	if burst:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func _mesh(mesh: Mesh, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_art.add_child(instance)
	return instance
