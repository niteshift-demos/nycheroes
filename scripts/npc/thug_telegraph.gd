class_name ThugTelegraph
extends Node3D
## The "spidey-sense" cue over a thug's head. A punch winding up shows a red
## "!" inside a ring that closes in on it: the punch lands when the ring has
## shrunk onto the mark. A thug left reeling by a parry or dodge shows
## "COUNTER!" in gold. The cue is a shape and a word, never colour alone, and
## is drawn on top of everything so a thug behind a car still warns you.

const HEIGHT := 2.6
const WARN_COLOR := Color(1.0, 0.18, 0.12)
const STUN_COLOR := Color(1.0, 0.82, 0.2)
## The ring starts this many times its final size.
const RING_START := 2.6
const RING_SIZE := 1.2

static var _ring_texture: GradientTexture2D

var _mark: Label3D
var _ring: MeshInstance3D
var _ring_material: StandardMaterial3D
var _warn_total := 0.0
var _warn_left := 0.0
var _stun_left := 0.0


func _ready() -> void:
	position = Vector3.UP * HEIGHT
	_mark = Label3D.new()
	_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_mark.no_depth_test = true
	_mark.pixel_size = 0.008
	_mark.outline_size = 24
	_mark.outline_modulate = Color.BLACK
	_mark.render_priority = 2
	_mark.outline_render_priority = 1
	_mark.shaded = false
	add_child(_mark)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * RING_SIZE
	_ring_material = StandardMaterial3D.new()
	_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_ring_material.no_depth_test = true
	_ring_material.albedo_texture = _ring_gradient()
	quad.material = _ring_material
	_ring = MeshInstance3D.new()
	_ring.mesh = quad
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	_hide()


## A punch is winding up and lands in `seconds`.
func warn(seconds: float) -> void:
	_warn_total = maxf(seconds, 0.05)
	_warn_left = _warn_total
	_stun_left = 0.0
	_mark.text = "!"
	_mark.font_size = 96
	_mark.modulate = WARN_COLOR
	_ring_material.albedo_color = WARN_COLOR
	_show()


## The thug is reeling for `seconds`: open for a counter.
func stun(seconds: float) -> void:
	_warn_left = 0.0
	_stun_left = seconds
	_mark.text = "COUNTER!"
	_mark.font_size = 52
	_mark.modulate = STUN_COLOR
	_ring_material.albedo_color = STUN_COLOR
	_show()


## Hides the cue (the punch was interrupted, or the thug went down).
func clear() -> void:
	_warn_left = 0.0
	_stun_left = 0.0
	_hide()


func is_warning() -> bool:
	return _warn_left > 0.0


func is_stunned() -> bool:
	return _stun_left > 0.0


func _process(delta: float) -> void:
	if _warn_left > 0.0:
		_warn_left -= delta
		if _warn_left <= 0.0:
			_hide()
			return
		# The ring closes in on the mark; the mark throbs faster as it lands.
		var closing := _warn_left / _warn_total
		_ring.scale = Vector3.ONE * lerpf(1.0, RING_START, closing)
		_mark.scale = Vector3.ONE * (1.0 + 0.18 * sin((1.0 - closing) * 28.0))
	elif _stun_left > 0.0:
		_stun_left -= delta
		if _stun_left <= 0.0:
			_hide()
			return
		_ring.scale = Vector3.ONE * (1.0 + 0.12 * sin(_stun_left * 12.0))
		_mark.scale = Vector3.ONE


func _show() -> void:
	_mark.visible = true
	_ring.visible = true
	set_process(true)


func _hide() -> void:
	_mark.visible = false
	_ring.visible = false
	set_process(false)


## A soft ring (clear in the middle and outside) shared by every cue.
static func _ring_gradient() -> GradientTexture2D:
	if _ring_texture == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.62, 0.72, 0.84, 1.0])
		gradient.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color(1, 1, 1, 1),
			Color(1, 1, 1, 0.9), Color(1, 1, 1, 0)])
		_ring_texture = GradientTexture2D.new()
		_ring_texture.gradient = gradient
		_ring_texture.fill = GradientTexture2D.FILL_RADIAL
		_ring_texture.fill_from = Vector2(0.5, 0.5)
		_ring_texture.fill_to = Vector2(1.0, 0.5)
		_ring_texture.width = 128
		_ring_texture.height = 128
	return _ring_texture
