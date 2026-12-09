class_name ControlsGuide
extends Control
## Local first-run hints. Watches the hero after physics so the lesson follows
## actions that the hero actually performed, including touch and gamepad play.

enum DeviceKind {KEYBOARD, TOUCH, GAMEPAD}
enum Step {MOVE, JUMP, FLY, PUNCH}

const SEEN_KEY := "controls_guide_seen"
const TITLES: Array[String] = ["Move and look", "Jump", "Fly", "Punch"]
const TOUCH_PROMPTS: Array[String] = [
	"Drag on the left to move. Drag on the right to look.",
	"Tap JUMP. Hold it for a super jump.",
	"Tap FLY. Use UP and DOWN to change height.",
	"Land or tap FLY to stop flying. On the ground, tap PUNCH.",
]
const MOVE_ACTIONS: Array[StringName] = [&"move_forward", &"move_left", &"move_back", &"move_right"]
const LOOK_ACTIONS: Array[StringName] = [&"look_up", &"look_left", &"look_down", &"look_right"]
const STICK_DIRECTIONS := ["up", "left", "down", "right"]
const PAD_BUTTONS := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "Back", JOY_BUTTON_GUIDE: "Guide", JOY_BUTTON_START: "Start",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_LEFT_SHOULDER: "Left bumper", JOY_BUTTON_RIGHT_SHOULDER: "Right bumper",
	JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down",
	JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right",
}
const PAD_AXES := {
	JOY_AXIS_LEFT_X: ["Left stick left", "Left stick right"],
	JOY_AXIS_LEFT_Y: ["Left stick up", "Left stick down"],
	JOY_AXIS_RIGHT_X: ["Right stick left", "Right stick right"],
	JOY_AXIS_RIGHT_Y: ["Right stick up", "Right stick down"],
	JOY_AXIS_TRIGGER_LEFT: ["Left trigger", "Left trigger"],
	JOY_AXIS_TRIGGER_RIGHT: ["Right trigger", "Right trigger"],
}
## Switch the hints only after a clear stick deflection or a button press.
const GAMEPAD_INTENT := 0.6
const CARD_WIDTH := 350.0
const MARGIN := 12.0
## The touch action buttons reach this far in from the right edge.
const TOUCH_CLEARANCE := 188.0

var hero: Hero
var touch_controls: TouchControls
## Headless runs, camera shots and scripted tours skip the automatic lesson.
var auto_start := true
var device_kind := DeviceKind.KEYBOARD

var _available := false
var _has_landed := false
var _step := -1
var _card: PanelContainer
var _heading: Label
var _prompt: Label
var _help: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = 10  # after the local Hero consumes HeroInput
	_build()
	resized.connect(_fit)
	# The wrapped labels recalculate their minimum height after layout.
	_card.minimum_size_changed.connect(func() -> void: _fit.call_deferred())
	if auto_start and not bool(Settings.get_value(SEEN_KEY, false)):
		replay()
	_refresh()


func use_touch_controls(controls: TouchControls) -> void:
	touch_controls = controls
	_set_device(DeviceKind.TOUCH)
	_fit()


func set_available(available: bool) -> void:
	_available = available
	_refresh()


func is_running() -> bool:
	return _step >= 0


func replay() -> void:
	_step = Step.MOVE
	_refresh()


func finish() -> void:
	_step = -1
	_update_visibility()
	Settings.set_value(SEEN_KEY, true)


func _physics_process(_delta: float) -> void:
	if not _available or hero.frozen or get_tree().paused:
		return
	if not _has_landed and hero.is_on_floor():
		_has_landed = true
		_update_visibility()
	if not _has_landed or not is_running():
		return
	var advanced := false
	match _step:
		Step.MOVE:
			advanced = hero.input.stick.length_squared() > 0.04
		Step.JUMP:
			advanced = hero.mode.name == &"OnFoot" and not hero.is_on_floor() and hero.velocity.y > 5.0
		Step.FLY:
			advanced = hero.mode.name == &"Flight"
		Step.PUNCH:
			if hero.attack_pressed and hero.mode.name == &"Melee":
				finish()
	if advanced:
		_step += 1
		_refresh()


func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		finish()
		get_viewport().set_input_as_handled()
		return
	if ((event is InputEventJoypadButton and event.pressed)
			or (event is InputEventJoypadMotion and absf(event.axis_value) > GAMEPAD_INTENT)):
		_set_device(DeviceKind.GAMEPAD)
	elif event is InputEventScreenTouch and event.pressed and touch_controls:
		_set_device(DeviceKind.TOUCH)
	elif ((event is InputEventKey and event.pressed and not event.echo)
			or (event is InputEventMouseButton and event.pressed and not touch_controls)):
		_set_device(DeviceKind.KEYBOARD)


func _set_device(kind: DeviceKind) -> void:
	if device_kind != kind:
		device_kind = kind
		_refresh()


func _refresh() -> void:
	if is_running():
		_heading.text = "%d / %d   %s" % [_step + 1, TITLES.size(), TITLES[_step]]
		_prompt.text = _step_prompt()
		match device_kind:
			DeviceKind.KEYBOARD:
				_help.text = "%s for controls. Esc to skip." % binding_label(&"controls_help", device_kind, "H")
			DeviceKind.TOUCH:
				_help.text = "Gear menu, then Controls to skip"
			DeviceKind.GAMEPAD:
				_help.text = "%s, then Controls to skip" % binding_label(&"options_menu", device_kind, "Start")
	_update_visibility()


func _step_prompt() -> String:
	if device_kind == DeviceKind.TOUCH:
		return TOUCH_PROMPTS[_step]
	var gamepad := device_kind == DeviceKind.GAMEPAD
	match _step:
		Step.MOVE:
			var move := movement_label(device_kind)
			var look := look_label(device_kind)
			if gamepad or look != "Mouse":
				return "%s to move. %s to look." % [move, look]
			return "%s to move. Click the game, then use the mouse to look." % move
		Step.JUMP:
			var jump := binding_label(&"jump", device_kind, "A" if gamepad else "Space")
			return "%s to jump. Hold for a super jump." % jump
		Step.FLY:
			var fly := binding_label(&"fly_toggle", device_kind, "Y" if gamepad else "F")
			var up := binding_label(&"jump", device_kind, "A" if gamepad else "Space")
			var down := binding_label(&"descend", device_kind, "B" if gamepad else "C")
			return "%s to fly. %s goes up and %s goes down." % [fly, up, down]
		Step.PUNCH:
			var fly := binding_label(&"fly_toggle", device_kind, "Y" if gamepad else "F")
			var punch := binding_label(&"attack", device_kind, "X" if gamepad else "Left mouse")
			return "Land or use %s to stop flying. On the ground, use %s to punch." % [fly, punch]
	return ""


## Summarize a standard stick as one label and spell out individually bound directions.
static func movement_label(kind: DeviceKind) -> String:
	return _direction_label(MOVE_ACTIONS, kind, ["W", "A", "S", "D"], "Left stick")


static func look_label(kind: DeviceKind) -> String:
	if kind == DeviceKind.GAMEPAD:
		return _direction_label(LOOK_ACTIONS, kind, [], "Right stick")
	var keys := _direction_label(LOOK_ACTIONS, kind, [], "")
	return "Mouse" if keys.is_empty() else "Mouse / " + keys


static func _direction_label(actions: Array[StringName], kind: DeviceKind,
		keys: Array[String], stick: String) -> String:
	var labels := PackedStringArray()
	for i in actions.size():
		var fallback := ""
		if kind == DeviceKind.GAMEPAD:
			fallback = "%s %s" % [stick, STICK_DIRECTIONS[i]]
		elif i < keys.size():
			fallback = keys[i]
		var label := binding_label(actions[i], kind, fallback)
		if not label.is_empty():
			labels.append(label)
	if kind == DeviceKind.GAMEPAD and labels.size() == actions.size():
		for standard: String in ["Left stick", "Right stick"]:
			var directions := PackedStringArray()
			for direction: String in STICK_DIRECTIONS:
				directions.append("%s %s" % [standard, direction])
			if labels == directions:
				return standard
	return " / ".join(labels) if kind == DeviceKind.GAMEPAD else " ".join(labels)


## Read bindings when the card or a reference is shown so it follows InputMap remaps.
static func binding_label(action: StringName, kind: DeviceKind, fallback: String, alternates := false) -> String:
	if not InputMap.has_action(action):
		return fallback
	var labels := PackedStringArray()
	for event in InputMap.action_get_events(action):
		var label := _event_label(event, kind)
		if label.is_empty() or label in labels:
			continue
		if not alternates:
			return label
		labels.append(label)
	return fallback if labels.is_empty() else " / ".join(labels)


static func _event_label(event: InputEvent, kind: DeviceKind) -> String:
	if kind == DeviceKind.KEYBOARD:
		if event is InputEventKey:
			var keyboard := event as InputEventKey
			var key := keyboard.get_keycode_with_modifiers()
			if keyboard.keycode == KEY_NONE:
				key = keyboard.get_physical_keycode_with_modifiers()
			return OS.get_keycode_string(key)
		if event is InputEventMouseButton:
			match event.button_index:
				MOUSE_BUTTON_LEFT:
					return "Left mouse"
				MOUSE_BUTTON_RIGHT:
					return "Right mouse"
				MOUSE_BUTTON_MIDDLE:
					return "Middle mouse"
			return event.as_text()
	elif kind == DeviceKind.GAMEPAD:
		if event is InputEventJoypadButton:
			return PAD_BUTTONS.get(event.button_index, event.as_text())
		if event is InputEventJoypadMotion and PAD_AXES.has(event.axis):
			return PAD_AXES[event.axis][int(event.axis_value > 0.0)]
	return ""


func _update_visibility() -> void:
	visible = _available and _has_landed and is_running()
	if visible:
		_fit()


func _fit() -> void:
	var safe := touch_controls.safe_insets if touch_controls else Vector4.ZERO
	var left := safe.x + MARGIN
	var right := size.x - safe.z - MARGIN
	var edge := right - TOUCH_CLEARANCE if touch_controls else right
	var width := minf(CARD_WIDTH, maxf(0.0, edge - left))
	_card.size = Vector2(width, 0.0)
	# Below the top controls on phones and clear of the action buttons.
	var top := safe.y + 58.0 if touch_controls else MARGIN
	var centered := (left + right - width) * 0.5
	_card.position = Vector2(floorf(minf(centered, edge - width)), top)


func _build() -> void:
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#111622")
	style.border_color = Color("#54647d")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(10.0)
	_card.add_theme_stylebox_override("panel", style)
	add_child(_card)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 2)
	_card.add_child(column)
	_heading = _label(16, Color("#ffdf9e"))
	_prompt = _label(16, Color.WHITE)
	_help = _label(14, Color("#cbd5e5"))
	for label in [_heading, _prompt, _help]:
		column.add_child(label)


func _label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
