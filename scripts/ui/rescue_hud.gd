class_name RescueHud
extends Control
## The HUD of civilian rescues (see RescueDirector): an alert banner with what
## to do next and the seconds left, a marker pointing at the civilian (red) or,
## once they're in the hero's arms, at the ambulance (green), the big
## "RESCUED!" toast, and the count of people rescued. Markers sit at the screen
## edge when what they point at is off screen, and keep clear of the touch
## buttons. Drawn under the menus.

const EDGE_MARGIN := 48.0
const TOUCH_BUTTONS_WIDTH := 100.0
const DANGER_COLOR := Color(1.0, 0.35, 0.25)
const SAFE_COLOR := Color(0.4, 1.0, 0.5)
## Markers for what is on screen and this near are not drawn (m): the person
## is plain to see.
const NEAR_ENOUGH := 8.0

var director: RescueDirector
var hero: Hero

var _font: Font


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if director == null or hero == null:
		return
	var touch := _touch()
	var insets := touch.safe_insets if touch else Vector4.ZERO
	_draw_count(touch, insets)
	var civilian := director.civilian
	if is_instance_valid(civilian):
		var title := ""
		var detail := ""
		var color := DANGER_COLOR
		match civilian.state:
			RescueCivilian.State.LEDGE:
				title = "CIVILIAN IN DANGER"
				detail = "About to fall: reach them! %d s" % ceili(maxf(director.ledge_left, 0.0))
			RescueCivilian.State.FALLING:
				title = "CATCH THEM!"
				detail = "Fly or swing into them"
			RescueCivilian.State.WAITING:
				title = "CIVILIAN WAITING"
				detail = "Pick them up again"
			RescueCivilian.State.CARRIED:
				title = "SAFE IN YOUR ARMS"
				detail = "Take them to the ambulance"
				color = SAFE_COLOR
		if title != "":
			_banner(title, detail, color, insets)
		match civilian.state:
			RescueCivilian.State.LEDGE, RescueCivilian.State.FALLING, RescueCivilian.State.WAITING:
				_marker(WorldOrigin.to_local(civilian.center()) + Vector3.UP * 1.4, "CIVILIAN", DANGER_COLOR, NEAR_ENOUGH, touch)
			RescueCivilian.State.CARRIED:
				if is_instance_valid(director.drop_zone):
					_marker(WorldOrigin.to_local(director.drop_zone.world_position) + Vector3.UP * 3.0, "AMBULANCE",
						SAFE_COLOR, RescueDropZone.RADIUS * 2.0, touch)
	if Time.get_ticks_msec() < director.toast_until_msec:
		var left := float(director.toast_until_msec - Time.get_ticks_msec()) / (RescueDirector.TOAST_TIME * 1000.0)
		var alpha := clampf(left * 3.0, 0.0, 1.0)
		var grow := 1.0 + 0.25 * clampf((left - 0.85) / 0.15, 0.0, 1.0)  # pops in
		var color := Color(director.toast_color, alpha)
		var font_size := int(round(54.0 * grow))
		var width := _font.get_string_size(director.toast, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
		_text(Vector2((size.x - width) * 0.5, size.y * 0.42), director.toast, font_size, color, 6)


## "Rescued: N", next to the thug count (which GameHud draws at the bottom
## left, or the top left on touch screens).
func _draw_count(touch: TouchControls, insets: Vector4) -> void:
	var bar := Rect2(24.0, size.y - 44.0, 260.0, 18.0)
	if touch:
		bar = Rect2(insets.x + 20.0, insets.y + 32.0, 180.0, 14.0)
	_text(Vector2(bar.end.x + 24.0 + 170.0, bar.end.y - 2.0), "Rescued: %d" % director.rescued_count, 18)


func _banner(title: String, detail: String, color: Color, insets: Vector4) -> void:
	var pulse := 0.8 + 0.2 * sin(Time.get_ticks_msec() * 0.012) if title == "CIVILIAN IN DANGER" or title == "CATCH THEM!" else 1.0
	var y := maxf(size.y * 0.08, insets.y + 56.0)
	var width := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 30).x
	_text(Vector2((size.x - width) * 0.5, y), title, 30, Color(color, pulse), 5)
	width = _font.get_string_size(detail, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 18).x
	_text(Vector2((size.x - width) * 0.5, y + 28.0), detail, 18)


## A marker pointing at a scene position, labeled with its distance (see GameHud).
func _marker(target: Vector3, label: String, color: Color, near_enough: float, touch: TouchControls) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or size.x < EDGE_MARGIN * 3.0 or size.y < EDGE_MARGIN * 3.0:
		return
	var distance := target.distance_to(hero.global_position)
	var behind := camera.is_position_behind(target)
	var point := camera.unproject_position(target)
	var area := Rect2(Vector2.ZERO, size).grow(-EDGE_MARGIN)
	if touch:
		var insets := touch.safe_insets + Vector4(0.0, 0.0, TOUCH_BUTTONS_WIDTH, 0.0)
		area = Rect2(area.position + Vector2(insets.x, insets.y), area.size - Vector2(insets.x + insets.z, insets.y + insets.w))
	var on_screen := not behind and area.has_point(point)
	if on_screen and distance < near_enough:
		return
	var center := area.get_center()
	var direction := (point - center).normalized()
	if behind:
		direction = -direction
	if not on_screen:
		var reach := minf(
			absf((area.size.x * 0.5) / direction.x) if absf(direction.x) > 0.001 else INF,
			absf((area.size.y * 0.5) / direction.y) if absf(direction.y) > 0.001 else INF)
		point = center + direction * reach
	var side := Vector2(-direction.y, direction.x)
	var tip := point + direction * 14.0
	var label_at := point + Vector2(-34.0, 30.0) - direction * 10.0
	if on_screen:  # an arrow above the target, pointing down at it
		direction = Vector2.DOWN
		side = Vector2.RIGHT
		tip = point
		point = tip - direction * 22.0
		label_at = point + Vector2(-34.0, -14.0)
	draw_colored_polygon(PackedVector2Array([tip, point - direction * 6.0 + side * 10.0, point - direction * 6.0 - side * 10.0]), color)
	_text(label_at, "%s %d m" % [label, distance], 15, color)


func _touch() -> TouchControls:
	var game_hud := get_parent().get_node_or_null("GameHud") as GameHud
	return game_hud.touch_controls if game_hud else null


func _text(at: Vector2, text: String, font_size: int, color := Color.WHITE, outline := 4) -> void:
	draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, outline, Color(0.0, 0.0, 0.0, color.a))
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
