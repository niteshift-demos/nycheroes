class_name TouchControls
extends Control
## On-screen controls for touch screens; Game adds them when Device says so.
##
## A floating stick on the left: it appears where the thumb lands in the left
## part of the screen, and follows a thumb that slides past its rim. Dragging
## anywhere else turns the camera. Buttons on the right (the options menu's
## "Left-handed layout" swaps the two sides; "Button size" and "Button
## opacity" change how big and how solid they are; each button has a small
## drawn icon as well as its word, and FLY and SPEED show a tick when on):
##   PUNCH  attack (a dive attack in the air: the label then says DIVE)
##   JUMP   jump (hold for a super jump); while flying it's UP
##   DOWN   descend, while flying (it takes WEB's place)
##   WEB    web (hold to swing), not while flying
##   FLY    fly_toggle (lit while flying)
##   SPEED  super speed as a toggle (lit while on): it stays on until tapped
##          again or the stick has been let go for a moment
##   CO-OP  the co-op menu, a full screen button where the browser can, and
##          a speaker that switches the sound off and on (GameAudio); a gear
##          in the corner opens the options menu (OptionsPanel)
## A finger holding WEB or JUMP that slides also turns the camera, at the
## options menu's look speed (look_touch; up and down swapped with invert_y).
##
## Buttons press the same input actions as the keyboard (Input.action_press),
## so PlayerInput and the hero can't tell the difference; any number of
## fingers work at once. A quick tap stays pressed until PlayerInput has seen
## it (this node's physics step runs after PlayerInput's).
## While the co-op or options menu is open, the first finger on the screen
## works it like a mouse instead (and these controls keep running while the
## options menu pauses the game). Godot's own touch-to-mouse emulation is
## off: it would press the attack action (left mouse button) with every touch.

const STICK_RADIUS := 58.0
const KNOB_RADIUS := 26.0
## Share of the screen's width, from the left, where a touch grabs the stick.
const STICK_ZONE := 0.42
## Camera turn per UI pixel of drag (radians). UI pixels are CSS pixels on
## touch screens, about the same size on every phone: a drag across half of a
## phone held sideways (400) turns about 60 degrees, up and down a little less
## (LOOK_PITCH_SHARE). The options menu's look speed scales it.
const LOOK_SPEED := 0.0025
const LOOK_PITCH_SHARE := 0.8
## A finger on WEB or JUMP that slides this far also turns the camera.
const BUTTON_LOOK_SLOP := 14.0
## Taps count this far outside a button's circle (the nearest button wins).
const HIT_SLOP := 12.0
## SPEED switches itself off once the stick has been let go this long (s).
const SPEED_IDLE_OFF := 0.8
## The airborne label (DIVE) shows after this long off the ground (s).
const AIR_LABEL_DELAY := 0.15
## How often to check the page for full screen and safe area changes (s).
const PAGE_POLL_INTERVAL := 0.5
const MARGIN := 14.0
## ThirdPersonCamera's pitch limits.
const MIN_PITCH := -1.4
const MAX_PITCH := 1.2

## Dark enough to read white labels over a bright daytime sky.
const FILL := Color(0.0, 0.0, 0.0, 0.5)
const FILL_PRESSED := Color(1.0, 1.0, 1.0, 0.38)
## GameHud.MARKER_COLOR, for buttons that are switched on.
const FILL_ON := Color(1.0, 0.35, 0.25, 0.6)
const RING := Color(1.0, 1.0, 1.0, 0.75)

## The layout settings (OptionsPanel's Controls page): button size (times the
## usual) and opacity, and the mirrored layout for left-handed players.
const SCALE_MIN := 0.8
const SCALE_MAX := 1.4
const OPACITY_MIN := 0.3
## No button is drawn smaller than this scale, whatever the screen: the
## smallest round button is then 46 UI (CSS) pixels across, a finger's width.
const FLOOR_SCALE := 0.75
## Where the layout's buttons reach from the bottom corner, at scale 1: the
## top of FLY, and (across) JUMP's far edge, in UI pixels. They set how far
## the buttons can grow on a small screen before they'd touch the top bar,
## or the stick.
const REACH_UP := 257.0
const REACH_ACROSS := 184.0
## When the top bar can't fit beside GameHud's health bar (a phone held
## upright, or a small one with notches) it drops HEALTH_ROW below it.
const HEALTH_ROW := 52.0
const BAR_GAP := 10.0
const BAR_MARGIN := 12.0
## How long the "drag to look" hint stays up the first time (s).
const HINT_TIME := 10.0
const HINT_SETTING := "touch_hint_seen"


class TouchButton:
	var id: StringName
	var label := ""
	var action: StringName
	## SPEED: each tap switches it on or off.
	var toggle := false
	## Sliding the finger also turns the camera.
	var drag_looks := false
	var center := Vector2.ZERO
	var radius := 30.0
	## Pill-shaped (co-op, full screen) instead of round.
	var rect := Rect2()
	var shown := true
	var on := false
	var touch := -1
	var touch_start := Vector2.ZERO

	func is_round() -> bool:
		return rect.size == Vector2.ZERO

	func distance_to(point: Vector2) -> float:
		if is_round():
			return point.distance_to(center) - radius
		var outside := Vector2(maxf(maxf(rect.position.x - point.x, point.x - rect.end.x), 0.0),
			maxf(maxf(rect.position.y - point.y, point.y - rect.end.y), 0.0))
		return outside.length() if outside != Vector2.ZERO else -1.0


var hero: Hero
var camera_rig: ThirdPersonCamera
var coop_panel: CoopPanel
var options_panel: OptionsPanel
## Turned on by a touch: Godot's mouse emulation stays on until that first
## finger lifts, so the mouse press it made is released too.
var started_by_touch := false
## The screen's notches and rounded corners, in UI pixels (left, top, right,
## bottom): the buttons and GameHud keep clear of them.
var safe_insets := Vector4.ZERO
## Where the top bar (speaker, full screen, CO-OP, gear) ends: GameHud's
## notices go under it.
var top_bar_bottom := 54.0
## The top bar is on a row of its own, below the health bar (GameHud then puts
## "Thugs down" beside the bar, not under it).
var top_bar_dropped := false

var _font: Font
var _buttons: Array[TouchButton] = []
var _by_id := {}
var _by_touch := {}  # touch index -> TouchButton
var _to_release: Array[TouchButton] = []
var _stick_touch := -1
var _stick_center := Vector2.ZERO
var _stick_knob := Vector2.ZERO
var _stick_home := Vector2.ZERO
var _stick_idle := 0.0
var _look_touch := -1
var _menu_touch := -1
var _mode := &""
var _airborne := false
var _air_time := 0.0
var _can_fullscreen := false
var _fullscreen := false
var _page_poll := 0.0
var _portrait := false
var _pill_style: StyleBoxFlat
var _pill_style_pressed: StyleBoxFlat
var _pill_style_on: StyleBoxFlat
## The sound is off (the speaker button shows it crossed out).
var _muted := false
## The options menu's look speed, and -1 with up and down swapped.
var _look_scale := 1.0
var _look_y := 1.0
## The layout settings, and the scale the buttons really get on this screen.
var _left_handed := false
var _setting_scale := 1.0
var _scale := 1.0
var _hint_left := 0.0


func _ready() -> void:
	resized.connect(_layout)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_physics_priority = -5  # after PlayerInput (-10) has read the input
	process_mode = Node.PROCESS_MODE_ALWAYS  # (the options menu pauses the game)
	_font = ThemeDB.fallback_font
	_pill_style = _pill(FILL)
	_pill_style_pressed = _pill(FILL_PRESSED)
	_pill_style_on = _pill(FILL_ON)
	_muted = GameAudio.is_muted()
	_add(&"punch", "PUNCH", &"attack")
	_add(&"jump", "JUMP", &"jump", false, true)
	_add(&"down", "DOWN", &"descend")
	_add(&"web", "WEB", &"web", false, true)
	_add(&"fly", "FLY", &"fly_toggle")
	_add(&"speed", "SPEED", &"sprint", true)
	_add(&"coop", "CO-OP", &"")
	_add(&"fullscreen", "", &"")
	_add(&"sound", "", &"")
	_add(&"options", "", &"")
	if not started_by_touch:
		Input.emulate_mouse_from_touch = false
	coop_panel.toggled.connect(_on_menu_toggled)
	if options_panel:
		options_panel.toggled.connect(_on_menu_toggled)
	_read_look_settings()
	_read_layout_settings()
	_hint_left = 0.0 if bool(Settings.get_value(HINT_SETTING, false)) else HINT_TIME
	Settings.changed.connect(func(key: String) -> void:
		if key in ["look_touch", "invert_y"]:
			_read_look_settings()
		elif key in ["touch_left_handed", "touch_scale", "touch_opacity"]:
			_read_layout_settings()
			_layout())
	_can_fullscreen = Device.can_fullscreen()
	_poll_page()
	_update_hero_state(0.0)
	_layout()


func _notification(what: int) -> void:
	# Fingers that lift while the page is in the background never tell us.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_release_all()


func _input(event: InputEvent) -> void:
	var touch := event as InputEventScreenTouch
	if touch:
		if touch.pressed:
			_touch_down(touch.index, touch.position)
		else:
			_touch_up(touch.index, touch.position)
		get_viewport().set_input_as_handled()
		return
	var drag := event as InputEventScreenDrag
	if drag:
		_touch_drag(drag.index, drag.position, drag.relative)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_update_hero_state(delta)
	var speed: TouchButton = _by_id[&"speed"]
	if _hint_left > 0.0 and not _is_loading():
		_hint_left -= delta
		if _hint_left <= 0.0:
			Settings.set_value(HINT_SETTING, true)
		queue_redraw()
	_stick_idle = _stick_idle + delta if _stick_touch == -1 else 0.0
	if speed.on and _stick_idle > SPEED_IDLE_OFF:
		_set_toggle(speed, false)
	if _muted != GameAudio.is_muted():  # (N on a keyboard switches it too)
		_muted = GameAudio.is_muted()
		queue_redraw()
	_page_poll -= delta
	if _page_poll <= 0.0:
		_page_poll = PAGE_POLL_INTERVAL
		_poll_page()


func _physics_process(_delta: float) -> void:
	for button in _to_release:
		if button.touch == -1:
			Input.action_release(button.action)
	_to_release.clear()


func _touch_down(index: int, at: Vector2) -> void:
	if _menu_open():
		if _menu_touch == -1:
			_menu_touch = index
			_send_mouse_motion(at, Vector2.ZERO)
			_send_mouse_button(at, true)
		return
	var button := _button_at(at)
	if button:
		_press(button, index, at)
	elif _in_stick_zone(at) and _stick_touch == -1:
		_stick_touch = index
		_stick_center = _clamp_to_safe_area(at)
		_move_stick(at)
	elif _look_touch == -1:
		_look_touch = index


func _touch_up(index: int, at: Vector2) -> void:
	if started_by_touch:
		started_by_touch = false
		Input.emulate_mouse_from_touch = false
	if index == _menu_touch:
		_menu_touch = -1
		_send_mouse_button(at, false)
	if index == _stick_touch:
		_stick_touch = -1
		_set_stick(Vector2.ZERO)
		queue_redraw()
	if index == _look_touch:
		_look_touch = -1
	var button: TouchButton = _by_touch.get(index)
	if button:
		_release(button)


func _touch_drag(index: int, at: Vector2, relative: Vector2) -> void:
	if index == _menu_touch:
		_send_mouse_motion(at, relative)
	elif index == _stick_touch:
		_move_stick(at)
	elif index == _look_touch:
		_look(relative)
	elif _look_touch == -1 and _by_touch.has(index):
		var button: TouchButton = _by_touch[index]
		if button.drag_looks and at.distance_to(button.touch_start) > BUTTON_LOOK_SLOP:
			_look_touch = index


## The side of the screen that grabs the stick (the other turns the camera).
## The loading screen (a sibling in the HUD) hasn't left yet: the hint waits.
func _is_loading() -> bool:
	return get_parent() != null and get_parent().has_node("LoadingScreen")


func _in_stick_zone(at: Vector2) -> bool:
	return at.x > size.x * (1.0 - STICK_ZONE) if _left_handed else at.x < size.x * STICK_ZONE


## Where the stick's center may be: its ring wholly inside the safe area.
func _clamp_to_safe_area(point: Vector2) -> Vector2:
	var reach := STICK_RADIUS + 6.0
	return Vector2(clampf(point.x, safe_insets.x + reach, size.x - safe_insets.z - reach),
		clampf(point.y, safe_insets.y + reach, size.y - safe_insets.w - reach))


func _look(relative: Vector2) -> void:
	_hint_left = 0.0
	if not bool(Settings.get_value(HINT_SETTING, false)):
		Settings.set_value(HINT_SETTING, true)  # (it's learned)
	var turn := LOOK_SPEED * _look_scale
	camera_rig.yaw -= relative.x * turn
	camera_rig.pitch = clampf(camera_rig.pitch - relative.y * turn * LOOK_PITCH_SHARE * _look_y, MIN_PITCH, MAX_PITCH)


func _read_layout_settings() -> void:
	_left_handed = bool(Settings.get_value("touch_left_handed", false))
	_setting_scale = clampf(float(Settings.get_value("touch_scale", 1.0)), SCALE_MIN, SCALE_MAX)
	self_modulate.a = clampf(float(Settings.get_value("touch_opacity", 1.0)), OPACITY_MIN, 1.0)


func _read_look_settings() -> void:
	_look_scale = ThirdPersonCamera.look_speed(true)
	_look_y = ThirdPersonCamera.look_y_sign()


func _move_stick(at: Vector2) -> void:
	var radius := STICK_RADIUS
	var offset := at - _stick_center
	if offset.length() > radius:
		# The stick follows a thumb that slides past its rim, but stays whole
		# on the screen, clear of notches: the thumb may go on into them.
		_stick_center = _clamp_to_safe_area(at - offset.normalized() * radius)
		offset = at - _stick_center
	var pushed := offset.limit_length(radius)
	_stick_knob = _stick_center + pushed  # (drawn inside the ring)
	_set_stick(pushed / radius)
	queue_redraw()


## Presses the movement actions like an analog stick (x right, y down/back).
func _set_stick(value: Vector2) -> void:
	_axis(&"move_left", &"move_right", value.x)
	_axis(&"move_forward", &"move_back", value.y)


func _axis(negative: StringName, positive: StringName, value: float) -> void:
	if value > 0.0:
		Input.action_press(positive, value)
		Input.action_release(negative)
	elif value < 0.0:
		Input.action_press(negative, -value)
		Input.action_release(positive)
	else:
		Input.action_release(negative)
		Input.action_release(positive)


func _press(button: TouchButton, index: int, at: Vector2) -> void:
	button.touch = index
	button.touch_start = at
	_by_touch[index] = button
	Input.vibrate_handheld(12)  # (a tick under the thumb, where the phone can)
	match button.id:
		&"coop":
			_send_action(&"coop_menu")
		&"fullscreen":
			Device.request_fullscreen()
		&"sound":
			GameAudio.toggle_mute()
			_muted = GameAudio.is_muted()
		&"options":
			if options_panel:
				coop_panel.close()
				options_panel.open()
		_:
			if button.toggle:
				_set_toggle(button, not button.on)
			else:
				Input.action_press(button.action)
	queue_redraw()


func _release(button: TouchButton) -> void:
	_by_touch.erase(button.touch)
	button.touch = -1
	if button.action != &"" and not button.toggle:
		_to_release.append(button)
	queue_redraw()


func _set_toggle(button: TouchButton, on: bool) -> void:
	button.on = on
	if on:
		Input.action_press(button.action)
	else:
		Input.action_release(button.action)
	queue_redraw()


## Lets go of everything (the co-op menu opened, or a button disappeared).
func _release_all() -> void:
	for button in _buttons:
		if button.touch != -1:
			_release(button)
		if button.on:
			_set_toggle(button, false)
	if _stick_touch != -1:
		_stick_touch = -1
		_set_stick(Vector2.ZERO)
	_look_touch = -1
	queue_redraw()


## Sends an action the way a key press would (Game opens the co-op menu on it).
func _send_action(action: StringName) -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)


func _send_mouse_button(at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.position = at
	event.global_position = at
	# Straight to the menu: Input would also press the attack action.
	get_viewport().push_input.call_deferred(event, true)


func _send_mouse_motion(at: Vector2, relative: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.position = at
	event.global_position = at
	event.relative = relative
	get_viewport().push_input.call_deferred(event, true)


func _on_menu_toggled(open: bool) -> void:
	if open:
		_release_all()
	visible = not _menu_open()


func _menu_open() -> bool:
	return coop_panel.visible or (options_panel != null and options_panel.visible)


## Labels and which buttons show follow what the hero is doing.
func _update_hero_state(delta: float) -> void:
	var mode: StringName = hero.mode.name if hero.mode else &""
	_air_time = 0.0 if hero.is_on_floor() or hero.is_in_water() else _air_time + delta
	var airborne := _air_time > AIR_LABEL_DELAY and mode != &"Melee"
	if mode == _mode and airborne == _airborne:
		return
	_mode = mode
	_airborne = airborne
	var flying := mode == &"Flight"
	(_by_id[&"punch"] as TouchButton).label = "DIVE" if airborne or flying else "PUNCH"
	(_by_id[&"jump"] as TouchButton).label = "UP" if flying else "JUMP"
	(_by_id[&"fly"] as TouchButton).on = flying
	_show(&"down", flying)
	_show(&"web", not flying)
	queue_redraw()


func _show(id: StringName, shown: bool) -> void:
	var button: TouchButton = _by_id[id]
	if button.shown and not shown and button.touch != -1:
		_release(button)
	button.shown = shown


func _poll_page() -> void:
	var insets := Device.safe_area_css() * (Device.pixel_ratio() / get_window().content_scale_factor)
	var fullscreen := Device.is_fullscreen()
	if insets != safe_insets or fullscreen != _fullscreen:
		safe_insets = insets
		_fullscreen = fullscreen
		_layout()


func _layout() -> void:
	if _buttons.is_empty():
		return  # resized before _ready made them
	var portrait := size.y > size.x
	if portrait != _portrait:
		# Turned: fingers that lifted over the page's "turn your phone"
		# overlay never reached the game.
		_portrait = portrait
		_release_all()
	# The top bar (speaker, full screen, CO-OP, gear) sits right of GameHud's
	# health bar; where that room is too narrow even for plain 44 px buttons,
	# it drops to a row of its own below the health bar.
	var edge_right := size.x - safe_insets.z - BAR_MARGIN
	var room := edge_right - (safe_insets.x + GameHud.TOUCH_HUD_RIGHT) - 8.0
	var show_fullscreen := _can_fullscreen and not _fullscreen
	var bar := 44.0 * clampf(_setting_scale, 1.0, 1.3)
	if _bar_width(bar, show_fullscreen) > room:
		bar = 44.0
	top_bar_dropped = _bar_width(bar, show_fullscreen) > room
	var top := safe_insets.y + 10.0
	if top_bar_dropped:
		top += HEALTH_ROW
	# The buttons grow with the setting, but not so far that FLY would reach
	# the top bar or JUMP the stick on a small screen.
	var bottom := size.y - safe_insets.w - MARGIN
	var stick_width := 2.0 * STICK_RADIUS + 30.0 + MARGIN
	var fit_up := (bottom - top - bar - 8.0) / REACH_UP
	var fit_across := (size.x - safe_insets.x - safe_insets.z - 2.0 * MARGIN - stick_width) / REACH_ACROSS
	_scale = maxf(minf(_setting_scale, minf(fit_up, fit_across)), FLOOR_SCALE)
	# Right-handed: the buttons' arc in the bottom right corner, the stick on
	# the left. Left-handed mirrors them: `mirror` flips an offset from PUNCH.
	var mirror := -1.0 if _left_handed else 1.0
	var edge := safe_insets.x + MARGIN if _left_handed else size.x - safe_insets.z - MARGIN
	var punch := Vector2(edge - mirror * 44.0 * _scale, bottom - 44.0 * _scale)
	_place(&"punch", punch, 44.0)
	_place(&"jump", punch + _arc(-104.0, 8.0, mirror), 36.0)
	# DOWN takes WEB's place while flying (only one of them shows).
	_place(&"down", punch + _arc(6.0, -100.0, mirror), 36.0)
	_place(&"web", punch + _arc(6.0, -100.0, mirror), 36.0)
	_place(&"speed", punch + _arc(-88.0, -84.0, mirror), 31.0)
	_place(&"fly", punch + _arc(-14.0, -182.0, mirror), 31.0)
	# The gear in the top right corner, co-op to its left, then full screen
	# and the speaker (they stay on the right for either hand: the stick and
	# GameHud's notices own the left).
	var bar_scale := bar / 44.0
	var gap := BAR_GAP
	var options := Rect2(edge_right - bar, top, bar, bar)
	(_by_id[&"options"] as TouchButton).rect = options
	var coop := Rect2(options.position.x - gap - 84.0 * bar_scale, top, 84.0 * bar_scale, bar)
	(_by_id[&"coop"] as TouchButton).rect = coop
	var fullscreen: TouchButton = _by_id[&"fullscreen"]
	fullscreen.rect = Rect2(coop.position.x - gap - bar, top, bar, bar)
	fullscreen.shown = show_fullscreen
	var left_of := fullscreen.rect.position.x if fullscreen.shown else coop.position.x
	(_by_id[&"sound"] as TouchButton).rect = Rect2(left_of - gap - bar, top, bar, bar)
	var stick_x := safe_insets.x + MARGIN + 30.0 + STICK_RADIUS
	if _left_handed:
		stick_x = size.x - safe_insets.z - MARGIN - 30.0 - STICK_RADIUS
	_stick_home = Vector2(stick_x, bottom - 20.0 - STICK_RADIUS)
	top_bar_bottom = top + bar
	queue_redraw()


## The top bar's width with buttons `bar` px high: the gear, CO-OP (a pill
## 84/44 of that wide), the speaker, and full screen where the page can.
func _bar_width(bar: float, with_fullscreen: bool) -> float:
	var buttons := 3 if with_fullscreen else 2
	return buttons * (bar + BAR_GAP) + 84.0 * bar / 44.0


## An offset from PUNCH along the thumb's arc, scaled, and flipped for the
## left hand.
func _arc(x: float, y: float, mirror: float) -> Vector2:
	return Vector2(x * mirror, y) * _scale


func _place(id: StringName, center: Vector2, radius: float) -> void:
	var button: TouchButton = _by_id[id]
	button.center = center
	button.radius = radius * _scale


func _add(id: StringName, label: String, action: StringName, toggle := false, drag_looks := false) -> void:
	var button := TouchButton.new()
	button.id = id
	button.label = label
	button.action = action
	button.toggle = toggle
	button.drag_looks = drag_looks
	_buttons.append(button)
	_by_id[id] = button


func _button_at(at: Vector2) -> TouchButton:
	var best: TouchButton = null
	var best_distance := HIT_SLOP
	for button in _buttons:
		if not button.shown or button.touch != -1:
			continue
		var distance := button.distance_to(at)
		if distance < best_distance:
			best = button
			best_distance = distance
	return best


func _draw() -> void:
	_draw_stick()
	_draw_look_hint()
	for button in _buttons:
		if button.shown:
			_draw_button(button)


func _draw_stick() -> void:
	if _stick_touch == -1:
		# Where the stick usually goes, faintly, and what it's for.
		draw_arc(_stick_home, STICK_RADIUS, 0.0, TAU, 48, Color(1.0, 1.0, 1.0, 0.35), 2.0, true)
		draw_circle(_stick_home, KNOB_RADIUS * 0.8, Color(1.0, 1.0, 1.0, 0.18), true, -1.0, true)
		_draw_text("MOVE", _stick_home + Vector2(0.0, -STICK_RADIUS - 8.0), 12, Color(1.0, 1.0, 1.0, 0.7))
		return
	draw_circle(_stick_center, STICK_RADIUS, Color(0.0, 0.0, 0.0, 0.25), true, -1.0, true)
	draw_arc(_stick_center, STICK_RADIUS, 0.0, TAU, 48, Color(1.0, 1.0, 1.0, 0.45), 2.5, true)
	draw_circle(_stick_knob, KNOB_RADIUS, Color(1.0, 1.0, 1.0, 0.55), true, -1.0, true)


## The first visits' reminder that a drag anywhere else turns the camera: it
## fades out on the first turn, or after HINT_TIME.
func _draw_look_hint() -> void:
	if _hint_left <= 0.0 or _is_loading():
		return
	var alpha := clampf(_hint_left, 0.0, 1.0) * 0.9
	var text := "Drag here to look around"
	var at := Vector2(size.x * (0.35 if _left_handed else 0.65), size.y * 0.3)
	_draw_text(text, at, 16, Color(1.0, 1.0, 1.0, alpha))
	# A little arrow either way.
	for side in [-1.0, 1.0]:
		var tip: Vector2 = at + Vector2(side * 110.0, 18.0)
		_stroke(PackedVector2Array([tip + Vector2(-side * 8.0, -7.0), tip, tip + Vector2(-side * 8.0, 7.0)]), alpha, 2.0)


func _draw_button(button: TouchButton) -> void:
	var pressed := button.touch != -1
	var center := button.center
	if button.is_round():
		var fill := FILL_PRESSED if pressed else (FILL_ON if button.on else FILL)
		draw_circle(center, button.radius, fill, true, -1.0, true)
		draw_arc(center, button.radius - 1.0, 0.0, TAU, 40, RING, 3.0 if button.on else 2.5, true)
		if button.on:
			# Not by colour alone: a second ring and a tick.
			draw_arc(center, button.radius - 6.0, 0.0, TAU, 40, Color.WHITE, 2.0, true)
			_draw_tick(center + Vector2(0.7, -0.7) * button.radius)
	else:
		var muted := button.id == &"sound" and _muted
		draw_style_box(_pill_style_pressed if pressed else (_pill_style_on if muted else _pill_style), button.rect)
		center = button.rect.get_center()
	if button.id == &"fullscreen":
		_draw_fullscreen_icon(center)
		return
	if button.id == &"sound":
		_draw_speaker_icon(center, _muted)
		return
	if button.id == &"options":
		_draw_gear_icon(center)
		return
	if button.is_round():
		# An icon above the word.
		var unit := button.radius * 0.26
		_draw_glyph(button, center + Vector2(0.0, -button.radius * 0.28), unit)
		var font_size := roundi((16.0 if button.radius >= 40.0 * _scale else 14.0) * clampf(_scale, 0.9, 1.25))
		_draw_text(button.label, center + Vector2(0.0, button.radius * 0.5), font_size, Color.WHITE)
	else:
		_draw_text(button.label, center + Vector2(0.0, 5.0), 14, Color.WHITE)


## Text centred on `at` (its middle line), outlined to read over the city.
func _draw_text(text: String, at: Vector2, font_size: int, color: Color) -> void:
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	var origin := at + Vector2(-width * 0.5, font_size * 0.36)
	draw_string_outline(_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, 3, Color(0.0, 0.0, 0.0, color.a))
	draw_string(_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)


## A white stroke with a dark edge under it, so it reads on any background.
func _stroke(points: PackedVector2Array, alpha := 1.0, width := 2.5) -> void:
	draw_polyline(points, Color(0.0, 0.0, 0.0, alpha * 0.7), width + 2.0, true)
	draw_polyline(points, Color(1.0, 1.0, 1.0, alpha), width, true)


## The small picture over a button's word: JUMP and UP a chevron up, DOWN one
## down, PUNCH a burst (a down arrow as DIVE), WEB a web, FLY wings, SPEED a
## bolt. `unit` is its half size.
func _draw_glyph(button: TouchButton, c: Vector2, unit: float) -> void:
	var u := unit
	match button.id:
		&"jump":
			_stroke(PackedVector2Array([c + Vector2(-u, u * 0.5), c + Vector2(0.0, -u * 0.6), c + Vector2(u, u * 0.5)]))
			if button.label == "JUMP":
				_stroke(PackedVector2Array([c + Vector2(-u, u * 1.3), c + Vector2(0.0, u * 0.2), c + Vector2(u, u * 1.3)]))
		&"down":
			_stroke(PackedVector2Array([c + Vector2(-u, -u * 0.5), c + Vector2(0.0, u * 0.6), c + Vector2(u, -u * 0.5)]))
		&"punch":
			if button.label == "DIVE":
				_stroke(PackedVector2Array([c + Vector2(0.0, -u), c + Vector2(0.0, u)]))
				_stroke(PackedVector2Array([c + Vector2(-u * 0.8, u * 0.2), c + Vector2(0.0, u), c + Vector2(u * 0.8, u * 0.2)]))
			else:
				var burst := PackedVector2Array()
				for i in 17:
					burst.append(c + Vector2.from_angle(TAU * i / 16.0 - PI * 0.5) * (u * 1.2 if i % 2 == 0 else u * 0.55))
				_stroke(burst, 1.0, 2.0)
		&"web":
			for i in 3:
				var spoke := Vector2.from_angle(PI * i / 3.0) * u * 1.2
				_stroke(PackedVector2Array([c - spoke, c + spoke]), 1.0, 1.8)
			draw_arc(c, u * 0.7, 0.0, TAU, 12, Color(1.0, 1.0, 1.0, 0.95), 1.8, true)
		&"fly":
			# Wings spread, from the body out and back.
			_stroke(PackedVector2Array([c + Vector2(-u * 1.5, u * 0.4), c + Vector2(-u * 0.5, -u * 0.4), c + Vector2(0.0, u * 0.1),
				c + Vector2(u * 0.5, -u * 0.4), c + Vector2(u * 1.5, u * 0.4)]))
		&"speed":
			_stroke(PackedVector2Array([c + Vector2(u * 0.4, -u * 1.2), c + Vector2(-u * 0.6, u * 0.1), c + Vector2(u * 0.3, u * 0.1),
				c + Vector2(-u * 0.4, u * 1.2)]))


## A tick on a dark dot at the top right of a button that's switched on.
func _draw_tick(at: Vector2) -> void:
	draw_circle(at, 9.0, Color(0.0, 0.0, 0.0, 0.85), true, -1.0, true)
	draw_arc(at, 9.0, 0.0, TAU, 20, Color.WHITE, 1.5, true)
	draw_polyline(PackedVector2Array([at + Vector2(-4.0, 0.5), at + Vector2(-1.0, 3.5), at + Vector2(4.5, -3.0)]), Color.WHITE, 2.0, true)


## Four corner brackets.
func _draw_fullscreen_icon(center: Vector2) -> void:
	var r := 9.0
	var arm := 6.0
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var tip: Vector2 = center + corner * r
		draw_polyline(PackedVector2Array([tip - Vector2(corner.x * arm, 0.0), tip, tip - Vector2(0.0, corner.y * arm)]),
			Color.WHITE, 2.5, true)


## A gear: a ring with eight teeth.
func _draw_gear_icon(center: Vector2) -> void:
	var outline := PackedVector2Array()
	for i in 32:
		var angle := TAU * i / 32.0
		var tooth := (i + 1) % 4 < 2  # two points out, two in, eight times round
		outline.append(center + Vector2.from_angle(angle) * (10.5 if tooth else 7.5))
	draw_colored_polygon(outline, Color.WHITE)
	draw_circle(center, 3.6, Color(0.1, 0.1, 0.1), true, -1.0, true)


## A speaker with sound waves, or crossed out when the sound is off.
func _draw_speaker_icon(center: Vector2, muted: bool) -> void:
	var c := center + Vector2(-4.0, 0.0)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-7.0, -4.0), c + Vector2(-3.0, -4.0), c + Vector2(3.0, -9.0),
		c + Vector2(3.0, 9.0), c + Vector2(-3.0, 4.0), c + Vector2(-7.0, 4.0)]), Color.WHITE)
	if muted:
		draw_line(c + Vector2(7.0, -5.0), c + Vector2(15.0, 5.0), Color.WHITE, 2.5, true)
		draw_line(c + Vector2(7.0, 5.0), c + Vector2(15.0, -5.0), Color.WHITE, 2.5, true)
		return
	draw_arc(c + Vector2(3.0, 0.0), 6.0, -0.9, 0.9, 10, Color.WHITE, 2.0, true)
	draw_arc(c + Vector2(3.0, 0.0), 11.0, -0.9, 0.9, 14, Color.WHITE, 2.0, true)


static func _pill(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(22)
	box.border_color = RING
	box.set_border_width_all(2)
	box.anti_aliasing = true
	return box
