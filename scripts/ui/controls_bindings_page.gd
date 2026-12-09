class_name ControlsBindingsPage
extends VBoxContainer
## The editable part of Options → Controls, with inline feedback next to
## the binding being changed so it stays readable in the scrolling page.

signal capture_started(feedback: Control)

const AXIS_CAPTURE := 0.65
const AXIS_NEUTRAL := 0.30
const CAPTURE_SECONDS := 12.0

var _buttons := {}
var _mode_buttons := {}
var _action: StringName
var _source: InputBindings.Source
var _feedback: HBoxContainer
var _message: Label
var _capture_button: Button
var _swap_button: Button
var _swap_key: InputEventKey
var _reset_button: Button
var _cancel_reset_button: Button
var _held_axes := {}
var _remaining := 0.0
var _touch := false


func _ready() -> void:
	set_process(false)


func build(touch: bool) -> void:
	_touch = touch
	add_theme_constant_override("separation", 6)
	if _touch:
		_add_note("On touch, the left side moves and dragging elsewhere looks around. JUMP and DOWN change height in flight. Tap SPEED to switch super speed on or off.")
	else:
		_add_note("Mouse look, left-click attack and right-click web also work. Click the game to capture the mouse.")
	_add_note("Set how each action works. With charge on Toggle, tap Jump once to start charging and again to jump.")
	for action: StringName in InputBindings.MODE_LABELS:
		var row := _row(InputBindings.MODE_LABELS[action])
		var button := _button()
		button.size_flags_stretch_ratio = 2.0
		row.add_child(button)
		_mode_buttons[action] = button
		button.pressed.connect(_toggle_mode.bind(action))

	var reset_row := HBoxContainer.new()
	_reset_button = _button()
	_reset_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_reset_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_reset_button.pressed.connect(_reset)
	reset_row.add_child(_reset_button)
	_cancel_reset_button = _button()
	_cancel_reset_button.text = "Cancel"
	_cancel_reset_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_cancel_reset_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_cancel_reset_button.pressed.connect(func() -> void:
		_clear_reset()
		_reset_button.grab_focus())
	reset_row.add_child(_cancel_reset_button)
	add_child(reset_row)
	_clear_reset()

	var headings := _row("Action")
	for text in ["Keyboard", "Gamepad"]:
		var title := Label.new()
		title.text = text
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		headings.add_child(title)
	for action in InputBindings.available_actions():
		if action == &"fullscreen" and Device.is_web():
			continue
		var row := _row(InputBindings.ACTIONS[action])
		var buttons: Array[Button] = []
		for source: InputBindings.Source in [InputBindings.Source.KEYBOARD, InputBindings.Source.GAMEPAD]:
			var button := _button()
			row.add_child(button)
			buttons.append(button)
			button.pressed.connect(_begin_capture.bind(action, source, button))
		_buttons[action] = buttons

	_feedback = HBoxContainer.new()
	_message = Label.new()
	_message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.add_child(_message)
	_swap_button = _button()
	_swap_button.text = "Swap"
	_swap_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_swap_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	_swap_button.pressed.connect(func() -> void:
		if _swap_key:
			_assign(_swap_key))
	_feedback.add_child(_swap_button)
	var cancel := _button()
	cancel.text = "Cancel"
	cancel.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	cancel.size_flags_horizontal = Control.SIZE_SHRINK_END
	cancel.pressed.connect(cancel_capture)
	_feedback.add_child(cancel)
	_feedback.hide()
	add_child(_feedback)
	_refresh()


## Called by Options before it handles shortcuts or forwards input to the GUI.
func capture(event: InputEvent) -> bool:
	if _action.is_empty():
		return false
	if event is InputEventKey:
		if event.pressed and event.physical_keycode == KEY_ESCAPE:
			cancel_capture()
		elif event.pressed and not event.echo and _source == InputBindings.Source.KEYBOARD:
			_assign(event)
		return true
	if event is InputEventJoypadButton:
		if event.pressed and _source == InputBindings.Source.GAMEPAD:
			_assign(event)
		elif event.is_action_pressed(&"ui_cancel"):
			cancel_capture()
		return true
	if event is InputEventJoypadMotion:
		var axis := Vector2i(event.device, event.axis)
		if absf(event.axis_value) < AXIS_NEUTRAL:
			_held_axes.erase(axis)
		elif (_source == InputBindings.Source.GAMEPAD
				and absf(event.axis_value) >= AXIS_CAPTURE and not _held_axes.has(axis)):
			_held_axes[axis] = true
			_assign(event)
		return true
	return false


func cancel_capture() -> void:
	_clear_reset()
	if _action.is_empty():
		return
	_action = &""
	_feedback.hide()
	_swap_key = null
	_capture_button.grab_focus()
	_capture_button = null
	set_process(false)
	_refresh()


func _process(delta: float) -> void:
	_remaining -= delta
	if _remaining <= 0.0:
		cancel_capture()


func _begin_capture(action: StringName, source: InputBindings.Source, button: Button) -> void:
	cancel_capture()
	_action = action
	_source = source
	_capture_button = button
	button.text = "Listening…"
	_show_prompt()
	var row_index := button.get_parent().get_index()
	move_child(_feedback, row_index + int(_feedback.get_index() > row_index))
	_feedback.show()
	capture_started.emit(_feedback)
	_held_axes.clear()
	for device in Input.get_connected_joypads():
		for axis in InputBindings.PAD_AXES.size():
			if absf(Input.get_joy_axis(device, axis)) >= AXIS_NEUTRAL:
				_held_axes[Vector2i(device, axis)] = true
	set_process(true)


func _show_prompt(error := "") -> void:
	var prompt := "Press a key." if _source == InputBindings.Source.KEYBOARD else "Press a button or move a stick."
	_swap_button.visible = _swap_key != null
	if _swap_key:
		prompt = "Press the key again or choose Swap."
	_message.text = (error + " " if not error.is_empty() else "") + prompt + " Esc or Cancel to stop."
	_remaining = CAPTURE_SECONDS


func _assign(event: InputEvent) -> void:
	var key := event as InputEventKey
	var swap := key != null and _swap_key != null and key.physical_keycode == _swap_key.physical_keycode
	var error := InputBindings.rebind(_action, _source, event, swap)
	if error.is_empty():
		cancel_capture()
	else:
		_swap_key = key if key != null and InputBindings.can_swap_key(_action, key) else null
		_show_prompt(error)


func _toggle_mode(action: StringName) -> void:
	InputBindings.set_toggle(action, not InputBindings.toggles(action))
	_refresh()


func _reset() -> void:
	if not _cancel_reset_button.visible:
		cancel_capture()
		_reset_button.text = "Confirm reset"
		_cancel_reset_button.show()
		_cancel_reset_button.grab_focus()
		return
	cancel_capture()
	InputBindings.reset()
	_refresh()


func _clear_reset() -> void:
	_reset_button.text = "Reset controls to defaults"
	_cancel_reset_button.hide()


func _refresh() -> void:
	for action: StringName in _buttons:
		var buttons: Array[Button] = _buttons[action]
		for source: InputBindings.Source in [InputBindings.Source.KEYBOARD, InputBindings.Source.GAMEPAD]:
			var text := InputBindings.binding_label(action, source, true)
			buttons[source].text = text
			buttons[source].tooltip_text = "Change %s · %s" % [InputBindings.ACTIONS[action], text]
	for action: StringName in _mode_buttons:
		(_mode_buttons[action] as Button).text = "Toggle" if InputBindings.toggles(action) else "Hold"


func _row(text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	add_child(row)
	return row


func _button() -> Button:
	var button := Button.new()
	button.theme_type_variation = &"SegmentButton"
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 44.0 if _touch else 34.0
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return button


func _add_note(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 13)
	add_child(label)
