extends Node
## Headless check of the touch controls' layout settings (TouchControls and
## the options menu's rows for them), in the world scene without waiting for
## the city:
## - Right-handed (the default): the buttons are in the right half, the stick
##   zone and its faint home on the left, the top bar on the right.
## - "Left-handed layout" mirrors the buttons and the stick (and the zone that
##   grabs it), saved as touch_left_handed; the top bar stays on the right.
## - "Button size" grows the buttons, but never past the top bar or the stick
##   on a small screen, and never under 44 UI (CSS) pixels across at the
##   smallest setting; every button stays on screen, clear of the safe area.
## - "Button opacity" fades the controls (touch_opacity).
## - DOWN sits where WEB does (only one shows at a time).
## - The options menu has the three rows on its touch Controls page, and they
##   write the settings.
## Uses a settings file of its own, not the player's.
## Run: godot --headless --path . res://tests/touch_controls_test.tscn

const SETTINGS_FILE := "user://touch_controls_test_settings.cfg"

var _world: Game
var _touch: TouchControls
var _options: OptionsPanel
var _coop: CoopPanel
var _checks: Array[String] = []
var _failed := 0


func _ready() -> void:
	_run()


func _run() -> void:
	Settings.use_file(SETTINGS_FILE)
	_world = load("res://scenes/world.tscn").instantiate()
	add_child(_world)
	_world.get_node("Encounters").process_mode = Node.PROCESS_MODE_DISABLED
	await _wait(0.5)
	_world._add_touch_controls(false)
	_touch = _world.get_node("HUD/TouchControls")
	_options = _world.get_node("HUD/OptionsPanel")
	_coop = _world.get_node("HUD/CoopPanel")
	await _wait(0.2)
	_check_layouts()
	_check_sizes()
	_check_opacity()
	_check_stick()
	_check_options_rows()
	await _check_panels()
	_finish()


func _button(id: StringName) -> TouchControls.TouchButton:
	return _touch._by_id[id]


func _fit(size: Vector2, insets := Vector4.ZERO) -> void:
	_touch.safe_insets = insets
	_touch.size = size
	_touch._layout()


func _check_layouts() -> void:
	_fit(Vector2(844.0, 390.0))
	var punch := _button(&"punch")
	_check(punch.center.x > 844.0 * 0.5 and _touch._stick_home.x < 844.0 * 0.5, "right-handed: PUNCH right, stick left")
	_check(_touch._in_stick_zone(Vector2(100.0, 200.0)) and not _touch._in_stick_zone(Vector2(700.0, 200.0)),
		"right-handed: the left of the screen grabs the stick")
	var jump := _button(&"jump")
	_check(jump.center.x < punch.center.x, "right-handed: JUMP is left of PUNCH")
	var options_right := (_button(&"options") as TouchControls.TouchButton).rect.get_center().x
	_check(options_right > 844.0 * 0.5, "the gear is on the right")
	var punch_right := punch.center
	var jump_right := jump.center
	Settings.set_value("touch_left_handed", true)
	_check(punch.center.x < 844.0 * 0.5 and _touch._stick_home.x > 844.0 * 0.5, "left-handed: PUNCH left, stick right")
	_check(_touch._in_stick_zone(Vector2(700.0, 200.0)) and not _touch._in_stick_zone(Vector2(100.0, 200.0)),
		"left-handed: the right of the screen grabs the stick")
	_check(jump.center.x > punch.center.x, "left-handed: JUMP is right of PUNCH")
	_check(is_equal_approx(punch.center.x, 844.0 - punch_right.x) and is_equal_approx(jump.center.x, 844.0 - jump_right.x),
		"the buttons are an exact mirror")
	_check(is_equal_approx(punch.center.y, punch_right.y), "at the same height")
	_check((_button(&"options") as TouchControls.TouchButton).rect.get_center().x > 844.0 * 0.5, "and the gear stays on the right")
	_check(_button(&"down").center == _button(&"web").center, "DOWN sits where WEB does")
	Settings.set_value("touch_left_handed", false)


func _check_sizes() -> void:
	_fit(Vector2(844.0, 390.0))
	var base := _button(&"punch").radius
	Settings.set_value("touch_scale", 1.2)
	_check(_button(&"punch").radius > base, "Button size 120%% makes PUNCH bigger (%.0f to %.0f)" % [base, _button(&"punch").radius])
	Settings.set_value("touch_scale", 0.8)
	_check(_button(&"punch").radius < base, "80% makes it smaller")
	Settings.set_value("touch_scale", 0.0)  # (out of range: held to the lowest)
	for round_id: StringName in [&"punch", &"jump", &"down", &"web", &"speed", &"fly"]:
		var diameter := _button(round_id).radius * 2.0
		_check(diameter >= 44.0, "%s is at least 44 UI pixels across at the smallest size (%.0f)" % [round_id, diameter])
	for bar_id: StringName in [&"coop", &"options", &"sound", &"fullscreen"]:
		var rect: Rect2 = _button(bar_id).rect
		_check(rect.size.x >= 44.0 and rect.size.y >= 44.0, "%s on the top bar is at least 44 pixels (%s)" % [bar_id, rect.size])
	Settings.set_value("touch_scale", 1.4)
	for screen: Vector2 in [Vector2(844.0, 390.0), Vector2(667.0, 375.0), Vector2(640.0, 360.0), Vector2(393.0, 852.0), Vector2(390.0, 844.0), Vector2(360.0, 640.0)]:
		var insets := Vector4(44.0, 0.0, 44.0, 21.0) if screen.x > screen.y else Vector4(0.0, 47.0, 0.0, 34.0)
		for left in [false, true]:
			Settings.set_value("touch_left_handed", left)
			_fit(screen, insets)
			var label := "%dx%d%s at 140%%" % [screen.x, screen.y, ", left-handed" if left else ""]
			var inside := Rect2(Vector2(insets.x, insets.y), screen - Vector2(insets.x + insets.z, insets.y + insets.w))
			var ok := true
			var overlaps := false
			var rounds: Array[TouchControls.TouchButton] = []
			for id: StringName in [&"punch", &"jump", &"web", &"speed", &"fly"]:
				var button := _button(id)
				rounds.append(button)
				var box := Rect2(button.center - Vector2.ONE * button.radius, Vector2.ONE * button.radius * 2.0)
				ok = ok and inside.encloses(box)
			for i in rounds.size():
				for j in range(i + 1, rounds.size()):
					overlaps = overlaps or rounds[i].center.distance_to(rounds[j].center) < rounds[i].radius + rounds[j].radius
			_check(ok, "%s: the buttons stay on screen, inside the safe area" % label)
			_check(not overlaps, "%s: no two buttons overlap" % label)
			var stick_rect := Rect2(_touch._stick_home - Vector2.ONE * TouchControls.STICK_RADIUS, Vector2.ONE * TouchControls.STICK_RADIUS * 2.0)
			var hits_stick := false
			for id: StringName in [&"punch", &"jump", &"web", &"speed", &"fly"]:
				var button := _button(id)
				hits_stick = hits_stick or Rect2(button.center - Vector2.ONE * button.radius, Vector2.ONE * button.radius * 2.0).intersects(stick_rect)
			_check(not hits_stick, "%s: none covers the stick's home" % label)
			var bar_bottom: float = (_button(&"options") as TouchControls.TouchButton).rect.end.y
			var fly := _button(&"fly")
			var bar_left: float = (_button(&"sound") as TouchControls.TouchButton).rect.position.x
			_check(fly.center.y - fly.radius >= bar_bottom or fly.center.x + fly.radius <= bar_left,
				"%s: FLY clears the top bar" % label)
			var sound_rect: Rect2 = (_button(&"sound") as TouchControls.TouchButton).rect
			var gear_rect: Rect2 = (_button(&"options") as TouchControls.TouchButton).rect
			if _touch.top_bar_dropped:
				_check(sound_rect.position.y >= insets.y + TouchControls.HEALTH_ROW,
					"%s: the top bar sits below GameHud's health bar" % label)
			else:
				_check(sound_rect.position.x >= insets.x + GameHud.TOUCH_HUD_RIGHT,
					"%s: the top bar is right of GameHud's health bar and \"Thugs down\"" % label)
			_check(gear_rect.end.x <= screen.x - insets.z and sound_rect.position.x >= insets.x and gear_rect.position.y >= insets.y,
				"%s: the top bar is inside the safe area" % label)
			_check(is_equal_approx(_touch.top_bar_bottom, bar_bottom), "%s: top_bar_bottom follows the bar" % label)
	Settings.set_value("touch_left_handed", false)
	Settings.set_value("touch_scale", 1.0)
	_fit(Vector2(844.0, 390.0))


## The stick's drawn ring and knob stay on the safe screen, however far the
## thumb is dragged (into a notch, off the screen's edge), in both layouts.
func _check_stick() -> void:
	var insets := Vector4(44.0, 0.0, 44.0, 21.0)
	_touch.started_by_touch = false
	for left in [false, true]:
		Settings.set_value("touch_left_handed", left)
		_fit(Vector2(667.0, 375.0), insets)
		var start := Vector2(60.0, 300.0) if not left else Vector2(600.0, 300.0)
		_touch._touch_down(3, start)
		_check(_touch._stick_touch == 3, "left-handed %s: a touch in the stick's zone grabs it" % left)
		for target: Vector2 in [Vector2(0.0, 375.0), Vector2(-50.0, 100.0), Vector2(700.0, 380.0), Vector2(0.0, -40.0), Vector2(667.0, 0.0)]:
			_touch._touch_drag(3, target, Vector2.ZERO)
			var center: Vector2 = _touch._stick_center
			var knob: Vector2 = _touch._stick_knob
			var reach := TouchControls.STICK_RADIUS
			var inside := Rect2(Vector2(insets.x, insets.y), Vector2(667.0 - insets.x - insets.z, 375.0 - insets.y - insets.w))
			_check(inside.encloses(Rect2(center - Vector2.ONE * reach, Vector2.ONE * reach * 2.0)),
				"left-handed %s: dragged to %s the ring stays in the safe area (%s)" % [left, target, center])
			_check(knob.distance_to(center) <= reach + 0.01, "left-handed %s: and the knob stays in the ring (%s)" % [left, target])
		_touch._touch_up(3, Vector2.ZERO)
	Settings.set_value("touch_left_handed", false)
	_fit(Vector2(844.0, 390.0))


func _check_opacity() -> void:
	_check(is_equal_approx(_touch.self_modulate.a, 1.0), "opacity starts solid")
	Settings.set_value("touch_opacity", 0.5)
	_check(is_equal_approx(_touch.self_modulate.a, 0.5), "Button opacity 50%% fades the controls")
	Settings.set_value("touch_opacity", 0.0)
	_check(_touch.self_modulate.a >= TouchControls.OPACITY_MIN, "and never to invisible")
	Settings.set_value("touch_opacity", 1.0)


func _check_options_rows() -> void:
	_check(_options._sliders.has("touch_scale") and _options._sliders.has("touch_opacity") and _options._left_handed != null,
		"the touch Controls page has Left-handed layout, Button size and Button opacity")
	_options.open()
	_options._left_handed.toggled.emit(true)
	_check(Settings.get_value("touch_left_handed", false) == true and _touch._left_handed, "the switch is saved and reaches the controls")
	_options._left_handed.toggled.emit(false)
	var size_slider: HSlider = _options._sliders["touch_scale"]
	size_slider.value = 130.0
	_options.close()  # (saves at once)
	_check(is_equal_approx(float(Settings.get_value("touch_scale", 1.0)), 1.3), "the size slider is saved")
	_options.open()
	_check(is_equal_approx(size_slider.value, 130.0), "and shown again when the menu reopens")
	_options.close()


## Options and Co-op fit the safe part of a phone's screen, upright and sideways,
## and the Controls help names the stick's side.
func _check_panels() -> void:
	for screen: Vector2 in [Vector2(393.0, 852.0), Vector2(360.0, 640.0), Vector2(844.0, 390.0), Vector2(667.0, 375.0)]:
		var insets := Vector4(44.0, 0.0, 44.0, 21.0) if screen.x > screen.y else Vector4(0.0, 47.0, 0.0, 34.0)
		Device.simulated_safe_area = insets
		var safe := Rect2(Vector2(insets.x, insets.y), screen - Vector2(insets.x + insets.z, insets.y + insets.w))
		for panel: Control in [_options, _coop]:
			panel.size = screen
		_options.open()
		_coop.visible = true
		_options._show_page(3)
		_options._fit()
		_coop._fit_width()
		for frame in 3:
			await get_tree().process_frame
			_options._fit()
			_coop._fit_width()
		await get_tree().process_frame
		_coop.visible = false
		for named: Array in [["Options", _options._panel], ["Co-op", _coop._panel]]:
			var rect: Rect2 = (named[1] as Control).get_global_rect()
			_check(safe.encloses(rect), "%dx%d: the %s panel is inside the safe area (%s in %s)" % [screen.x, screen.y, named[0], rect, safe])
		var column: Control = _options._panel.get_child(0)
		_check(column.get_combined_minimum_size().x <= _options._panel.size.x + 0.5,
			"%dx%d: Options' contents are no wider than the panel" % [screen.x, screen.y])
		_options.close()
	Device.simulated_safe_area = Vector4.ZERO
	Settings.set_value("touch_left_handed", true)
	_options.open()
	_check(_options._stick_side.text == "Right side", "the Controls help says the stick is on the right when mirrored")
	Settings.set_value("touch_left_handed", false)
	_options._left_handed.toggled.emit(false)
	_check(_options._stick_side.text == "Left side", "and on the left again")
	_options.close()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true).timeout


func _check(ok: bool, what: String) -> void:
	_checks.append(("ok      " if ok else "FAILED  ") + what)
	if not ok:
		_failed += 1


func _finish() -> void:
	print("\n".join(_checks))
	print("%d checks, %d failed" % [_checks.size(), _failed])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	get_tree().paused = false
	get_tree().quit(1 if _failed else 0)
