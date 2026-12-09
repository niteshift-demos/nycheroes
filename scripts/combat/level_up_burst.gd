class_name LevelUpBurst
extends Node3D
## The gold burst when a hero levels up: two rings spreading out from the
## feet and sparks rising around them. It's a child of the hero, so it follows
## (and survives a floating origin shift). Players see our level-up on our
## hero's copy: PlayerSync plays it when the level it receives goes up.

const GOLD := Color(1.0, 0.8, 0.25)
const LIFETIME := 1.6

static var _ring_mesh: TorusMesh
static var _spark_mesh: QuadMesh
static var _ring_material: StandardMaterial3D
static var _spark_material: StandardMaterial3D


## Plays the burst on `hero`.
static func play(hero: Hero) -> void:
	var burst := LevelUpBurst.new()
	burst.name = "LevelUpBurst"
	hero.add_child(burst)


func _ready() -> void:
	if _ring_material == null:
		_make_resources()
	for ring in 2:
		var mesh := MeshInstance3D.new()
		mesh.mesh = _ring_mesh
		mesh.material_override = _ring_material.duplicate()
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.position = Vector3.UP * (0.15 + ring * 0.9)
		mesh.scale = Vector3.ONE * 0.5
		add_child(mesh)
		var tween := create_tween().set_parallel()
		tween.tween_property(mesh, "scale", Vector3.ONE * (5.0 + ring * 2.0), 0.9 + ring * 0.2) \
			.set_delay(ring * 0.18).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		tween.tween_property(mesh.material_override, "albedo_color:a", 0.0, 0.9) \
			.from(0.9).set_delay(ring * 0.18)
	var sparks := CPUParticles3D.new()
	sparks.mesh = _spark_mesh
	sparks.material_override = _spark_material
	sparks.one_shot = true
	sparks.amount = 40
	sparks.lifetime = 1.3
	sparks.explosiveness = 0.85
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 0.7
	sparks.direction = Vector3.UP
	sparks.spread = 30.0
	sparks.initial_velocity_min = 3.0
	sparks.initial_velocity_max = 8.0
	sparks.gravity = Vector3(0.0, -3.0, 0.0)
	sparks.scale_amount_min = 0.5
	sparks.scale_amount_max = 1.3
	sparks.position = Vector3.UP * 0.4
	add_child(sparks)
	sparks.emitting = true
	get_tree().create_timer(LIFETIME + 0.4).timeout.connect(queue_free)


static func _make_resources() -> void:
	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = 0.92
	_ring_mesh.outer_radius = 1.0
	_ring_mesh.rings = 24
	_ring_mesh.ring_segments = 6
	_spark_mesh = QuadMesh.new()
	_spark_mesh.size = Vector2(0.16, 0.16)
	_ring_material = StandardMaterial3D.new()
	_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_ring_material.albedo_color = GOLD
	_spark_material = _ring_material.duplicate()
	_spark_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
