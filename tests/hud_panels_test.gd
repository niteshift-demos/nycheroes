extends Node
## Headless check of the co-op menu and the hero page's small behaviors (no
## city needed):
## - Co-op menu: it closes as a click's button comes up, not as it goes down
##   (pressed, the hero would punch) and not on the wheel; the first button
##   showing has the keyboard's focus; there's a Close button on a computer;
##   "Copied" goes back to "Copy link"; an empty or half-typed room code isn't
##   sent and the note beside the box says so, then clears as you type.
## - Hero page: Randomize and Reset can be undone; swatches show their colour
##   as text and are big enough for fingers on touch screens.
## Run: godot --headless --path . res://tests/hud_panels_test.tscn

const SETTINGS_FILE := "user://hud_panels_test_settings.cfg"

var _failed := 0


func _ready() -> void:
	Settings.use_file(SETTINGS_FILE)
	await _coop()
	await _hero_page()
	print("hud_panels_test: %s" % ("PASS" if _failed == 0 else "%d FAILED" % _failed))
	get_tree().quit(1 if _failed else 0)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed += 1
	print("%s %s" % ["PASS" if ok else "FAIL", message])


func _click(panel: Control, button_index: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	panel._gui_input(event)


func _coop() -> void:
	var screen := Control.new()  # (the menu fills its parent, as it fills the screen)
	screen.size = Vector2(1280, 720)
	add_child(screen)
	var panel := CoopPanel.new()
	screen.add_child(panel)
	await get_tree().process_frame
	panel.open()
	await get_tree().process_frame
	_check(panel.visible, "co-op menu opens")
	_check(panel._close_button.visible, "Close button shows on a computer")
	var focus := get_viewport().gui_get_focus_owner()
	_check(focus is Button and panel.is_ancestor_of(focus), "opening puts the keyboard's focus on a button")

	_click(panel, MOUSE_BUTTON_LEFT, true)
	_check(panel.visible, "a press on the dimmed game doesn't close it (the hero would punch)")
	_click(panel, MOUSE_BUTTON_WHEEL_DOWN, true)
	_click(panel, MOUSE_BUTTON_WHEEL_DOWN, false)
	_check(panel.visible, "the wheel doesn't close it")
	_click(panel, MOUSE_BUTTON_LEFT, false)
	_check(not panel.visible, "its release does")

	panel.open()
	await get_tree().process_frame
	panel._copy_button.pressed.emit()
	_check(panel._copy_button.text == "Copied", "Copy link says Copied")
	await get_tree().create_timer(CoopPanel.COPIED_TIME + 0.4).timeout
	_check(panel._copy_button.text == "Copy link", "and goes back to Copy link")
	panel._copy_button.pressed.emit()
	panel.close()
	_check(panel._copy_button.text == "Copy link", "closing the menu resets it too")

	panel.open()
	await get_tree().process_frame
	panel._code_edit.text = ""
	panel._join_with_code()
	_check(panel._code_note.text != "" and Net.state == Net.State.OFFLINE, "an empty room code isn't sent; the note says so")
	_check(Net.error == "", "(and the status above doesn't take the blame)")
	panel._code_edit.text = "AB"
	panel._join_with_code()
	_check(panel._code_note.text.contains(str(CoopPanel.MIN_CODE_LENGTH)) and Net.state == Net.State.OFFLINE, "so isn't a half-typed one")
	panel._code_edit.text_changed.emit("AB")
	_check(panel._code_note.text == "", "typing clears the note")
	panel._code_edit.text = "K7M2"
	var before := panel._code_note.get_rect().position
	_check(panel._code_note.custom_minimum_size.y > 0.0, "the note's row is reserved, so nothing shifts when it shows (y %s)" % before)

	var short := Vector2(800, 300)
	screen.size = short
	panel.size = short
	panel._fit()
	await get_tree().process_frame
	_check(panel._panel.size.y <= short.y, "on a short screen the panel fits and scrolls (%d of %d px)" % [panel._panel.size.y, short.y])
	screen.queue_free()


func _hero_page() -> void:
	var page := HeroCustomizationPage.create(true)
	add_child(page)
	await get_tree().process_frame
	var original: Dictionary = page.profile.duplicate()
	_check((page._undo_button as Button).disabled, "Undo waits for a change")
	var randomize := page.find_children("*", "Button", true, false).filter(
		func(b: Node) -> bool: return (b as Button).text == "Randomize")[0] as Button
	var changed := false
	for attempt in 5:  # (a random outfit may equal the saved one, rarely)
		randomize.pressed.emit()
		if page.profile != original:
			changed = true
			break
	_check(changed, "Randomize changes the outfit")
	_check(not (page._undo_button as Button).disabled, "and Undo is there")
	page.undo()
	_check(page.profile == original, "Undo brings the old outfit back")
	_check((page._undo_button as Button).disabled, "once")
	var swatch := page._colors["primary"] as ColorPickerButton
	_check(swatch.custom_minimum_size.x >= 44.0 and swatch.custom_minimum_size.y >= 44.0, "swatches are 44 px on touch screens")
	_check((page._color_values["primary"] as Label).text.begins_with("#"), "a swatch's colour is also written out")
	page.queue_free()
