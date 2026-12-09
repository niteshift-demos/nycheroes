class_name CarryPrompt
extends Control
## What the HUD says about super strength: "Grab the car" with a marker over
## whatever is within reach, and while holding something how to throw it.
## Drawn over the game's HUD (CarryManager makes it).

const COLOR := Color(1.0, 0.9, 0.45)
const MARKER_SIZE := 11.0

var manager: CarryManager
var hero: Hero

var _font: Font


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if manager == null or hero == null or hero.frozen:
		return
	var touch := _touch_controls()
	var line := ""
	if manager.prompt == "carry":
		var holding := manager.held
		var what := holding.label if is_instance_valid(holding) else "it"
		if touch:
			line = "Holding the %s  -  tap PUNCH to throw, JUMP to put down" % what
		else:
			line = "%s overhead  -  %s throw, %s put down" % [what.capitalize(), _key("attack"), _key("jump")]
	elif manager.prompt != "":
		if touch:
			line = "Tap GRAB to pick up the %s" % manager.prompt
		else:
			line = "%s: pick up the %s" % [_key("grab"), manager.prompt]
		_marker()
	if line == "":
		return
	var size_px := 20
	var width := _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size_px).x
	var at := Vector2((size.x - width) * 0.5, size.y * 0.78)
	draw_string_outline(_font, at, line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size_px, 5, Color.BLACK)
	draw_string(_font, at, line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size_px, COLOR)


## A chevron floating above what a grab would pick up.
func _marker() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or manager.prompt_target == Vector3.INF:
		return
	var above := manager.prompt_target + Vector3.UP * 2.6
	if camera.is_position_behind(above):
		return
	var at := camera.unproject_position(above) + Vector2(0.0, sin(Time.get_ticks_msec() / 160.0) * 4.0)
	var points := PackedVector2Array([at + Vector2(-MARKER_SIZE, -MARKER_SIZE), at + Vector2(MARKER_SIZE, -MARKER_SIZE),
		at + Vector2(0.0, MARKER_SIZE * 0.4)])
	draw_colored_polygon(points, COLOR)
	draw_polyline(PackedVector2Array([points[0], points[1], points[2], points[0]]), Color.BLACK, 2.0, true)


func _touch_controls() -> bool:
	var hud := get_parent().get_node_or_null("GameHud") as GameHud
	return hud != null and hud.touch_controls != null


## What to press, in words: the keyboard's key, or the gamepad's button when
## one is connected.
func _key(action: String) -> String:
	if not Input.get_connected_joypads().is_empty():
		match action:
			"grab":
				return "RB"
			"attack":
				return "X"
			"jump":
				return "A"
	match action:
		"attack":
			return "Click"
		"jump":
			return "Space"
	for event in InputMap.action_get_events(action):
		var key := event as InputEventKey
		if key:
			return OS.get_keycode_string(key.physical_keycode)
	return action
