class_name CrimeHud
extends Control
## A passive scanner card and waypoint. Existing keyboard, controller and
## touch movement and attack controls take the player through a dispatch.

const COMPASS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
const INK := Color("#101925")
const PAPER := Color("#f4f7ff")

var dispatch: CrimeDispatch
var game_hud: GameHud

var _font: Font
var _bold: Font
var _panel := StyleBoxFlat.new()
var _debug_label: Control


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_label = get_parent().get_node_or_null("DebugLabel") as Control
	_font = ThemeDB.fallback_font
	var variation := FontVariation.new()
	variation.base_font = _font
	variation.variation_embolden = 0.45
	_bold = variation
	_panel.bg_color = Color(INK, 0.96)
	_panel.border_color = Color("#516174")
	_panel.set_border_width_all(1)
	_panel.set_corner_radius_all(9)
	_panel.shadow_color = Color(0.0, 0.0, 0.0, 0.28)
	_panel.shadow_size = 4


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var call := dispatch.current
	var camera := get_viewport().get_camera_3d()
	if call.is_empty() or camera == null or size.x < 220.0 or size.y < 210.0:
		return
	var touch := game_hud.touch_controls if game_hud else null
	var insets := touch.safe_insets if touch else Vector4.ZERO
	var view := Rect2(Vector2(insets.x, insets.y), size - Vector2(insets.x + insets.z, insets.y + insets.w))
	var phase: int = call.phase
	var color: Color = CrimeDispatch.COLORS[phase]
	var stopped := phase == CrimeDispatch.Phase.STOPPED
	var waypoint := dispatch.waypoint()
	var offset := waypoint - dispatch.hero.world_position()
	var distance := roundi(offset.length())
	var bearing := posmod(roundi(atan2(offset.x, -offset.z) / (TAU / COMPASS.size())), COMPASS.size())
	var title := "Crime stopped" if stopped else str(CrimeSites.TITLES[call.kind])
	var heading := "SCANNER   /   %s" % ("CLEAR" if stopped else "%s  ·  %d m" % [COMPASS[bearing], distance])
	var instruction: String = [
		"Follow the amber beacon" if call.kind != CrimeSites.Kind.CHASE else "Intercept the pursuit",
		"Follow the fleeing car",
		"Defeat the thugs  ·  %d left" % int(call.remaining),
		"Dispatch cleared",
	][phase]
	var width := minf(340.0, view.size.x - 28.0)
	var inset_top := 94.0 if touch or (_debug_label and _debug_label.visible) else 50.0
	var card := Rect2(Vector2(view.get_center().x - width * 0.5, view.position.y + inset_top), Vector2(width, 99.0))
	draw_style_box(_panel, card)
	var top := card.position + Vector2(15.0, 20.0)
	draw_circle(top + Vector2(4.0, -4.0), 3.5, color, true, -1.0, true)
	_line(top + Vector2(15.0, 0.0), heading, 12, color, width - 42.0, _bold)
	_line(top + Vector2(0.0, 25.0), title, 21, PAPER, width - 30.0, _bold)
	_line(top + Vector2(0.0, 47.0), str(call.names), 15, PAPER, width - 30.0, _font)
	_line(top + Vector2(0.0, 67.0), instruction, 13, color, width - 30.0, _font)
	if not stopped:
		_waypoint(camera, WorldOrigin.to_local(waypoint) + Vector3.UP * 3.0, view, card, color, touch != null)


func _waypoint(camera: Camera3D, target: Vector3, view: Rect2, card: Rect2, color: Color, touch: bool) -> void:
	var bottom := 52.0 if not touch else minf(104.0, view.size.y * 0.23)
	var area := Rect2(view.position + Vector2(29.0, 28.0), view.size - Vector2(58.0 + (94.0 if touch else 0.0), 28.0 + bottom))
	if area.size.x < 40.0 or area.size.y < 70.0:
		return
	var in_front := not camera.is_position_behind(target)
	var projected := camera.unproject_position(target)
	var center := area.get_center()
	var direction := (projected - center) * (1.0 if in_front else -1.0)
	if not direction.is_finite() or direction.length_squared() < 0.01:
		direction = Vector2.DOWN
	direction = direction.normalized()
	var on_screen := in_front and area.has_point(projected)
	if not on_screen:
		var x_reach := area.size.x * 0.5 / maxf(absf(direction.x), 0.001)
		var y_reach := area.size.y * 0.5 / maxf(absf(direction.y), 0.001)
		projected = center + direction * minf(x_reach, y_reach)
	if card.grow(13.0).has_point(projected):
		projected.y = card.end.y + 16.0

	draw_circle(projected, 14.0, INK, true, -1.0, true)
	draw_arc(projected, 13.0, 0.0, TAU, 24, color, 1.5, true)
	if on_screen:
		draw_colored_polygon(PackedVector2Array([projected + Vector2.UP * 6.0, projected + Vector2.RIGHT * 6.0,
			projected + Vector2.DOWN * 6.0, projected + Vector2.LEFT * 6.0]), color)
	else:
		var side := Vector2(-direction.y, direction.x)
		draw_colored_polygon(PackedVector2Array([projected + direction * 8.0,
			projected - direction * 5.0 + side * 6.0, projected - direction * 5.0 - side * 6.0]), color)


func _line(at: Vector2, value: String, font_size: int, color: Color, width: float, font: Font) -> void:
	var clipped := TextLine.new()
	clipped.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	clipped.width = width
	clipped.add_string(value, font, font_size)
	clipped.draw(get_canvas_item(), at - Vector2(0.0, clipped.get_line_ascent()), color)
