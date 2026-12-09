extends Node
## Headless check of the options menu's Accessibility page and what reads it:
## - Accessibility: defaults, each setting read back, the UI size chosen from
##   UI_SCALES and kept to what fits the window (a phone held sideways).
## - Contrast: the menu's text and notes against its fills reach WCAG AA
##   (4.5:1), and the focus ring (3 px, UiTheme) stands out at 3:1 or more
##   against the panel, the buttons and a chosen segment.
## - The focus ring is in the shared themes: the options and co-op panels and
##   the window's.
## - The page: its buttons save "ui_scale", "camera_shake", "speed_fov",
##   "reduced_motion" (which sets the other two too) and "blood", and the UI
##   size reaches the window's content scale.
## - Camera: speed's field of view and the shake follow the settings.
## - Blood: bursts and pools are left out when it is off, and those showing go.
## - Fit: at the largest UI size offered, the co-op menu and name card fit
##   the screen's height (they don't scroll); the options page follows focus.
## Uses a settings file of its own, not the player's.
## Run: godot --headless --path . res://tests/accessibility_test.tscn

const SETTINGS_FILE := "user://accessibility_test_settings.cfg"

var _checks: Array[String] = []
var _failed := 0


func _ready() -> void:
	_run()


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.use_file(SETTINGS_FILE)
	_check_settings()
	_check_scale_limits()
	_check_contrast()
	_check_focus_ring()
	await _check_page()
	await _check_camera_and_blood()
	_finish()


func _check_settings() -> void:
	_check(Accessibility.shake_level() == "full" and is_equal_approx(Accessibility.shake_share(), 1.0)
		and Accessibility.speed_fov() and Accessibility.blood() and not Accessibility.reduced_motion()
		and is_equal_approx(Accessibility.ui_scale(), 1.0), "the usual settings: full shake, wide view at speed, blood, 100%")
	Settings.set_value("camera_shake", "low")
	_check(is_equal_approx(Accessibility.shake_share(), 0.4), "low shake lets 40% through")
	Settings.set_value("camera_shake", "off")
	_check(Accessibility.shake_share() == 0.0, "off lets no shake through")
	Settings.set_value("camera_shake", "bogus")
	_check(Accessibility.shake_level() == "full", "an unknown shake level counts as the usual one")
	Settings.set_value("camera_shake", "full")
	Settings.set_value("speed_fov", false)
	Settings.set_value("blood", false)
	Settings.set_value("reduced_motion", true)
	_check(not Accessibility.speed_fov() and not Accessibility.blood() and Accessibility.reduced_motion(),
		"speed_fov, blood and reduced_motion are read back")
	Settings.set_value("ui_scale", 1.4)
	_check(is_equal_approx(Accessibility.ui_scale(), 1.5), "a saved UI size snaps to the nearest choice (1.4 -> 1.5)")
	Settings.set_value("speed_fov", true)
	Settings.set_value("blood", true)
	Settings.set_value("reduced_motion", false)
	Settings.set_value("ui_scale", 1.0)


func _check_scale_limits() -> void:
	_check(is_equal_approx(Accessibility.max_ui_scale(720.0, false), 1.5), "a 720 px high window takes 150% at most")
	_check(is_equal_approx(Accessibility.max_ui_scale(1080.0, false), 2.0), "a 1080 px high window takes 200%")
	_check(is_equal_approx(Accessibility.max_ui_scale(400.0, false), 1.0), "a 400 px high window takes 100% only")
	_check(is_equal_approx(Accessibility.max_ui_scale(200.0, false), 1.0), "a tiny window still takes 100%")
	# A phone held sideways: 390 CSS px high, at any pixel ratio (the touch base scale is the ratio).
	_check(is_equal_approx(Accessibility.content_scale(2.0, 390.0, false), 1.0), "a phone's 390 px high screen stays at 100%")
	_check(is_equal_approx(Accessibility.content_scale(2.0, 720.0, false), 1.5)
		and is_equal_approx(Accessibility.content_scale(1.25, 720.0, false), 1.25),
		"the content scale follows the choice, kept to what fits")
	# At the largest size offered, the co-op menu and the name card (no scroll of their own) fit the screen.
	var holder := Control.new()
	add_child(holder)
	var coop := CoopPanel.new()
	var name_prompt := NamePrompt.new()
	holder.add_child(coop)
	holder.add_child(name_prompt)
	for touch in [false, true]:
		if touch:
			coop.use_touch_layout()
			name_prompt.use_touch_layout()
		for window_height: float in [720.0, 900.0, 1080.0]:
			var logical := window_height / Accessibility.max_ui_scale(window_height, false)
			var tallest := maxf(coop._panel.get_combined_minimum_size().y, name_prompt._panel.get_combined_minimum_size().y)
			_check(tallest <= logical - 16.0, "at the largest size a %d px window shows the whole co-op menu (%d of %d units%s)" % [
				int(window_height), int(tallest), int(logical), ", touch layout" if touch else ""])
	holder.queue_free()


func _check_contrast() -> void:
	var text := UiTheme.TEXT_COLOR
	var fills := {
		"panel": UiTheme.PANEL_COLOR, "button": UiTheme.BUTTON_FILL, "button hover": Color(0.26, 0.4, 0.66),
		"button pressed": Color(0.14, 0.24, 0.42), "segment": UiTheme.SEGMENT_FILL,
		"segment hover": Color(0.23, 0.26, 0.34), "chosen segment": UiTheme.CHOSEN_FILL,
		"chosen segment hover": Color(0.21, 0.38, 0.68)}
	for name: String in fills:
		var ratio := UiTheme.contrast(text, fills[name])
		_check(ratio >= 4.5, "text on the %s is %.1f:1 (AA is 4.5)" % [name, ratio])
	var note := UiTheme.contrast(UiTheme.NOTE_COLOR, UiTheme.PANEL_COLOR)
	_check(note >= 4.5, "notes on the panel are %.1f:1" % note)
	var key := UiTheme.contrast(OptionsPanel.KEY_COLOR, UiTheme.PANEL_COLOR)
	_check(key >= 4.5, "the key names on the panel are %.1f:1" % key)
	for name: String in ["panel", "button", "segment", "chosen segment"]:
		var ratio := UiTheme.contrast(UiTheme.FOCUS_COLOR, fills[name])
		_check(ratio >= 3.0, "the focus ring on the %s is %.1f:1 (3 is the least)" % [name, ratio])
	var chosen := UiTheme.contrast(UiTheme.CHOSEN_BORDER, UiTheme.SEGMENT_FILL)
	_check(chosen >= 3.0, "a chosen segment's border against an unchosen one is %.1f:1" % chosen)


func _check_focus_ring() -> void:
	var box := UiTheme.focus_box()
	_check(box.get_border_width(SIDE_LEFT) >= 3 and not box.draw_center, "the focus ring is a frame at least 3 px wide")
	var themes := {"window": UiTheme.window_theme(), "co-op": CoopPanel._theme()}
	for name: String in themes:
		var theme: Theme = themes[name]
		var ok := true
		for type in ["Button", "LineEdit", "HSlider"]:
			var style := theme.get_stylebox("focus", type) as StyleBoxFlat
			ok = ok and style != null and style.border_width_left >= 3
		_check(ok, "the %s theme has the focus ring on buttons, text boxes and sliders" % name)


func _check_page() -> void:
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(holder)
	var options := OptionsPanel.new()
	holder.add_child(options)
	await get_tree().process_frame
	var tab := _find_button(options, "Accessibility")
	_check(tab != null, "the options menu has an Accessibility page")
	if tab == null:
		return
	var panel_theme := options._panel.theme
	var focus := panel_theme.get_stylebox("focus", "SegmentButton") as StyleBoxFlat
	_check(focus != null and focus.border_width_left >= 3, "the options menu's own segments have the focus ring")
	options.open()
	tab.pressed.emit()
	await get_tree().process_frame
	var window := get_window()
	var before := window.content_scale_factor

	_find_button(options, "150%").pressed.emit()
	await get_tree().process_frame
	_check(is_equal_approx(float(Settings.get_value("ui_scale")), 1.5)
		and is_equal_approx(window.content_scale_factor, Accessibility.content_scale(1.5, float(window.size.y), false)),
		"150%% is saved and sets the window's content scale (%.2f)" % window.content_scale_factor)
	_find_button(options, "100%").pressed.emit()
	await get_tree().process_frame
	_check(is_equal_approx(window.content_scale_factor, 1.0), "100% puts it back")

	var shake := options._shake_buttons
	shake[0].pressed.emit()  # off
	_check(Settings.get_value("camera_shake") == "off" and shake[0].button_pressed, "camera shake Off is saved and shown")
	shake[2].pressed.emit()  # full
	_check(Settings.get_value("camera_shake") == "full" and shake[2].button_pressed and not shake[0].button_pressed,
		"camera shake Full is saved and shown")

	shake[1].pressed.emit()  # low
	options._speed_fov.button_pressed = false
	options._speed_fov.button_pressed = true
	options._reduce_motion.button_pressed = true
	_check(Accessibility.reduced_motion() and Accessibility.shake_level() == "off" and not Accessibility.speed_fov(),
		"Reduce motion turns the shake and the wide view off")
	options._speed_fov.button_pressed = true
	_check(Accessibility.speed_fov() and Accessibility.reduced_motion(), "the wide view can be turned back on alone")
	options._reduce_motion.button_pressed = false
	_check(not Accessibility.reduced_motion() and Accessibility.shake_level() == "low" and Accessibility.speed_fov(),
		"Reduce motion off brings back the shake the player had chosen (low)")
	shake[2].pressed.emit()  # full
	_check(options._scroll.follow_focus, "the page scrolls to the control the keyboard focuses")
	options._blood.button_pressed = false
	_check(not Accessibility.blood() and Settings.get_value("blood") == false, "Blood off is saved")
	options._blood.button_pressed = true
	options.close()
	window.content_scale_factor = before
	holder.queue_free()


func _find_button(root: Node, text: String) -> Button:
	for child in root.find_children("*", "Button", true, false):
		if (child as Button).text == text:
			return child
	return null


## The hero's camera: the world's, with no city around it.
func _check_camera_and_blood() -> void:
	var world: Node = load("res://scenes/world.tscn").instantiate()
	add_child(world)
	world.get_node("Encounters").process_mode = Node.PROCESS_MODE_DISABLED
	var rig := world.get_node("HeroCamera") as ThirdPersonCamera
	var hero := rig.target
	await get_tree().process_frame
	await get_tree().process_frame
	# (The field of view it eases to, not the hero's own speed: with a city under it the hero stops.)
	Settings.set_value("speed_fov", true)
	_check(rig.fov_for_speed(80.0) > rig.base_fov + 10.0 and is_equal_approx(rig.fov_for_speed(0.0), rig.base_fov),
		"at speed the view widens (%.1f)" % rig.fov_for_speed(80.0))
	Settings.set_value("speed_fov", false)
	_check(is_equal_approx(rig.fov_for_speed(80.0), rig.base_fov), "with the wide view off it stays at %.0f" % rig.base_fov)
	Settings.set_value("speed_fov", true)

	rig._shake = 0.5
	Settings.set_value("camera_shake", "off")
	rig._process(0.0)
	_check(rig.camera.h_offset == 0.0 and rig.camera.v_offset == 0.0, "with shake off the camera doesn't move")
	rig._shake = 0.5
	Settings.set_value("camera_shake", "full")
	var moved := false
	for i in 10:
		rig._shake = 0.5
		rig._process(0.0)
		moved = moved or rig.camera.h_offset != 0.0
	_check(moved, "with shake on the camera moves")

	var effects := Combat.effects
	_check(effects != null, "the combat effects are in the game")
	if effects != null:
		var before := effects.get_child_count()
		Settings.set_value("blood", false)
		effects.blood_burst(Vector3.UP, Vector3.UP)
		effects.blood_pool(Vector3.ZERO)
		_check(effects.get_child_count() == before, "with blood off no spray or pool is made")
		Settings.set_value("blood", true)
		effects.blood_burst(Vector3.UP, Vector3.UP)
		_check(effects.get_child_count() == before + 1, "with blood on a spray is made")
		var pool := MeshInstance3D.new()
		effects.add_child(pool)
		effects._pools.append(pool)
		Settings.set_value("blood", false)
		await get_tree().process_frame
		_check(effects._pools.is_empty() and not is_instance_valid(pool) and effects.get_child_count() == before,
			"turning blood off takes away the pools and sprays showing")
		Settings.set_value("blood", true)
	world.queue_free()


func _check(ok: bool, what: String) -> void:
	_checks.append("%s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _finish() -> void:
	for line in _checks:
		print(line)
	print("%d checks, %d failed" % [_checks.size(), _failed])
	get_tree().quit(1 if _failed > 0 else 0)
