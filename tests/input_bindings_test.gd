extends Node
## Tests the same remapping API used by Options, including action dispatch,
## conflict handling and a reload from an isolated settings file.
## Run: godot --headless --path . res://tests/input_bindings_test.tscn

const SETTINGS_FILE := "user://input_bindings_test_settings.cfg"

var _failed := 0
var _checks := 0


func _ready() -> void:
	var path := ProjectSettings.globalize_path(SETTINGS_FILE)
	if FileAccess.file_exists(SETTINGS_FILE):
		DirAccess.remove_absolute(path)
	Settings.use_file(SETTINGS_FILE)

	var fullscreen := _key(KEY_F11)
	fullscreen.shift_pressed = true
	_check(InputBindings.pressed(fullscreen, &"fullscreen"), "Shift+F11 matches desktop full screen")
	var options := _key(KEY_O)
	options.ctrl_pressed = true
	_check(not InputBindings.pressed(options, &"options_menu"), "Ctrl+O is left to the browser or OS")
	options.ctrl_pressed = false
	options.alt_pressed = true
	_check(not InputBindings.pressed(options, &"options_menu"), "Alt+O is left to the browser or OS")
	options.alt_pressed = false
	options.meta_pressed = true
	_check(not InputBindings.pressed(options, &"options_menu"), "Meta+O is left to the browser or OS")

	var j := _key(KEY_J)
	var k := _key(KEY_K)
	_check(InputBindings.pressed(j, &"attack"), "J attacks by default")
	_check(InputBindings.pressed(_key(KEY_LEFT), &"look_left"), "the arrow keys look without a mouse")
	_check(InputBindings.binding_label(&"sprint", InputBindings.Source.GAMEPAD, true) == "L3 / LB",
		"both default sprint buttons appear")
	_check(not _bind_key(&"attack", _key(KEY_W)).is_empty(), "a key assigned to movement is rejected")
	_check(not _bind_key(&"attack", _key(KEY_ESCAPE)).is_empty(), "Escape is reserved")
	_check(InputBindings.pressed(j, &"attack"), "a rejected change preserves the existing binding")

	_check(_bind_key(&"attack", k).is_empty(), "attack can move to K")
	_check(_bind_key(&"move_forward", j).is_empty(), "a freed key can be used for movement")
	_check(InputBindings.pressed(k, &"attack") and not InputBindings.pressed(j, &"attack"),
		"the new key replaces the old key")
	var left_mouse := InputEventMouseButton.new()
	left_mouse.button_index = MOUSE_BUTTON_LEFT
	left_mouse.pressed = true
	_check(InputBindings.pressed(left_mouse, &"attack"), "attack still works with the left mouse button")

	var right_trigger := _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	var left_trigger := _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	_check(not _bind_pad(&"attack", right_trigger).is_empty(), "a trigger assigned to web is rejected")
	_check(_bind_pad(&"attack", left_trigger).is_empty(), "attack can move to the left trigger")
	Input.parse_input_event(left_trigger)
	Input.flush_buffered_events()
	_check(Input.is_action_pressed(&"attack"), "the new trigger reaches the gameplay action")
	Input.parse_input_event(_axis(JOY_AXIS_TRIGGER_LEFT, 0.0))
	Input.flush_buffered_events()
	_check(not Input.is_action_pressed(&"attack"), "that action releases at neutral")
	var attack_button := InputEventJoypadButton.new()
	attack_button.button_index = JOY_BUTTON_X
	attack_button.pressed = true
	_check(not InputBindings.pressed(attack_button, &"attack"), "the old button is replaced")

	_check(not _bind_pad(&"time_of_day", _axis(JOY_AXIS_RIGHT_X, -1.0)).is_empty(),
		"the occupied direction of a stick is reported as a conflict")
	_check(_bind_key(&"options_menu", _key(KEY_P)).is_empty(), "the Options shortcut can change")
	_check(InputBindings.pressed(_key(KEY_ESCAPE), &"options_menu"), "desktop Escape is still available")

	InputBindings.set_toggle(&"sprint", true)
	InputBindings.set_toggle(&"fly_toggle", false)
	Settings.use_file(SETTINGS_FILE)
	_check(InputBindings.pressed(k, &"attack") and InputBindings.pressed(j, &"move_forward"),
		"reloading restores both bindings after moving a key between actions")
	_check(InputBindings.binding_label(&"attack", InputBindings.Source.GAMEPAD) == "LT",
		"reloading restores the trigger direction")
	_check(InputBindings.binding_label(&"options_menu") == "P", "hints read the saved Options binding")
	_check(InputBindings.toggles(&"sprint") and not InputBindings.toggles(&"fly_toggle"),
		"hold and toggle modes persist")

	# The Go to shortcut appears once the project defines its action.
	_check(InputBindings.available_actions().has(&"go_to") == InputMap.has_action(&"go_to"),
		"the binding list skips actions absent from this build")
	if not InputMap.has_action(&"go_to"):
		ProjectSettings.set_setting("input/go_to", {"events": [_key(KEY_G)]})
		InputMap.add_action(&"go_to")
		InputBindings.apply(Settings.get_value(InputBindings.BINDINGS, {}))
	_check(InputBindings.available_actions().has(&"go_to") and InputBindings.pressed(_key(KEY_G), &"go_to"),
		"the Go to shortcut appears with its project default when available")
	_check(_bind_key(&"go_to", _key(KEY_V)).is_empty() and InputBindings.pressed(_key(KEY_V), &"go_to"),
		"Go to uses the same remapping as the other shortcuts")

	_check(InputBindings.can_swap_key(&"attack", j), "an occupied key can be offered for a swap")
	_check(InputBindings.rebind(&"attack", InputBindings.Source.KEYBOARD, j, true).is_empty(),
		"confirming the swap exchanges the two keyboard bindings")
	Settings.use_file(SETTINGS_FILE)
	_check(InputBindings.pressed(j, &"attack") and InputBindings.pressed(k, &"move_forward")
		and InputBindings.binding_label(&"attack", InputBindings.Source.GAMEPAD) == "LT",
		"the swap persists and preserves the gamepad binding")

	InputBindings.reset()
	Settings.use_file(SETTINGS_FILE)
	_check(InputBindings.pressed(j, &"attack") and InputBindings.pressed(attack_button, &"attack")
		and not InputBindings.pressed(k, &"attack"), "reset restores default bindings across a reload")
	_check(not InputBindings.toggles(&"sprint") and InputBindings.toggles(&"fly_toggle"),
		"reset restores default hold and toggle modes")
	DirAccess.remove_absolute(path)
	print("[input bindings] %d/%d checks passed" % [_checks - _failed, _checks])
	get_tree().quit(0 if _failed == 0 else 1)


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	return event


func _axis(axis: JoyAxis, strength: float) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = strength
	return event


func _bind_key(action: StringName, event: InputEventKey) -> String:
	return InputBindings.rebind(action, InputBindings.Source.KEYBOARD, event)


func _bind_pad(action: StringName, event: InputEvent) -> String:
	return InputBindings.rebind(action, InputBindings.Source.GAMEPAD, event)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failed += 1
		push_error("[input bindings] " + description)
