class_name ControlsGuide
extends Control
## Local first-run hints. Watches the hero after physics so the lesson follows
## actions that the hero actually performed, including touch and gamepad play.

enum DeviceKind {KEYBOARD, TOUCH, GAMEPAD}
enum Step {MOVE, JUMP, FLY, PUNCH}

const SEEN_KEY := "controls_guide_seen"
const TITLES: Array[String] = ["Move and look", "Jump", "Fly", "Punch"]
const PROMPTS: Array[Array] = [
	["WASD to move. Click the game, then use the mouse to look.",
		"Tap Space to jump. Hold Space for a super jump.",
		"Press F to fly. Space goes up and C goes down.",
		"Land or press F to stop flying. On the ground, left-click to punch."],
	["Drag on the left to move. Drag on the right to look.",
		"Tap JUMP. Hold it for a super jump.",
		"Tap FLY. Use UP and DOWN to change height.",
		"Land or tap FLY to stop flying. On the ground, tap PUNCH."],
	["Left stick to move. Right stick to look.",
		"Tap A to jump. Hold A for a super jump.",
		"Press Y to fly. A goes up and B goes down.",
		"Land or press Y to stop flying. On the ground, press X to punch."],
]
const HELP_ROUTES: Array[String] = [
	"H for controls or to skip",
	"Gear menu, then Controls to skip",
	"Start, then Controls to skip",
]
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
	_update_visibility()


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
	if event is InputEventJoypadButton and event.pressed 			or event is InputEventJoypadMotion and absf(event.axis_value) > 0.35:
		_set_device(DeviceKind.GAMEPAD)
	elif event is InputEventScreenTouch and event.pressed and touch_controls:
		_set_device(DeviceKind.TOUCH)
	elif event is InputEventKey and event.pressed and not event.echo 			or event is InputEventMouseButton and event.pressed and not touch_controls:
		_set_device(DeviceKind.KEYBOARD)


func _set_device(kind: DeviceKind) -> void:
	if device_kind != kind:
		device_kind = kind
		_refresh()


func _refresh() -> void:
	if is_running():
		_heading.text = "%d / %d   %s" % [_step + 1, TITLES.size(), TITLES[_step]]
		_prompt.text = PROMPTS[device_kind][_step]
		_help.text = HELP_ROUTES[device_kind]
	_update_visibility()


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
	var top := safe.y + 88.0 if touch_controls else MARGIN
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
	style.set_content_margin_all(MARGIN)
	_card.add_theme_stylebox_override("panel", style)
	add_child(_card)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 4)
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
