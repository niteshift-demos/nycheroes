class_name InputBindings
## Configures the gameplay InputMap from the project defaults and saved
## overrides. Touch presses named actions directly and needs no device binding.

enum Source { KEYBOARD, GAMEPAD }

const BINDINGS := "input_bindings"
const MODES := "input_modes"
const ACTIONS := {
	&"move_forward": "Move forward",
	&"move_back": "Move back",
	&"move_left": "Move left",
	&"move_right": "Move right",
	&"look_left": "Look left",
	&"look_right": "Look right",
	&"look_up": "Look up",
	&"look_down": "Look down",
	&"jump": "Jump / ascend",
	&"descend": "Descend",
	&"sprint": "Sprint / boost",
	&"fly_toggle": "Flight",
	&"web": "Web swing",
	&"attack": "Punch / dive attack",
	&"coop_menu": "Co-op menu",
	&"go_to": "Go to an address or place",
	&"options_menu": "Options menu",
	&"mute": "Toggle sound",
	&"time_of_day": "Time of day",
	&"debug_free_camera": "Free camera",
	&"fullscreen": "Full screen",
}
const MODE_LABELS := {
	&"sprint": "Sprint / boost",
	&"web": "Web swing",
	&"jump": "Super jump charge",
	&"fly_toggle": "Flight",
}
## One set of names for the standard gamepad layout exposed by browsers.
const PAD_BUTTONS := ["A", "B", "X", "Y", "Back", "Guide", "Start", "L3", "R3",
	"LB", "RB", "D-pad up", "D-pad down", "D-pad left", "D-pad right"]
const PAD_AXES := [["Left stick left", "Left stick right"], ["Left stick up", "Left stick down"],
	["Right stick left", "Right stick right"], ["Right stick up", "Right stick down"],
	["", "LT"], ["", "RT"]]


## Some gameplay shortcuts are available only in builds that define them.
static func available_actions() -> Array[StringName]:
	var actions: Array[StringName] = []
	for action: StringName in ACTIONS:
		if InputMap.has_action(action):
			actions.append(action)
	return actions


## Returns the current binding labels for one device, in display order.
## Hints can request the first label, or all alternatives with include_alternates.
static func binding_label(action: StringName, source := Source.KEYBOARD, include_alternates := false) -> String:
	var labels := PackedStringArray()
	for event in InputMap.action_get_events(action):
		if event is InputEventKey and source == Source.KEYBOARD:
			labels.append(_key_label(event))
		elif source == Source.GAMEPAD:
			if event is InputEventJoypadButton:
				labels.append(PAD_BUTTONS[(event as InputEventJoypadButton).button_index])
			elif event is InputEventJoypadMotion:
				var motion := event as InputEventJoypadMotion
				labels.append(PAD_AXES[motion.axis][int(motion.axis_value > 0.0)])
	if labels.is_empty():
		return "Unbound"
	return " / ".join(labels) if include_alternates else labels[0]


static func toggles(action: StringName) -> bool:
	var modes: Variant = Settings.get_value(MODES, {})
	var default_toggle := action == &"fly_toggle"
	if modes is Dictionary:
		var saved: Variant = modes.get(String(action), default_toggle)
		if saved is bool:
			return saved
	return default_toggle


static func set_toggle(action: StringName, on: bool) -> void:
	var modes := _settings_dictionary(MODES)
	modes[String(action)] = on
	Settings.set_value(MODES, modes)


static func reset() -> void:
	apply({})
	Settings.set_value(BINDINGS, {})
	Settings.set_value(MODES, {})


## Applies the saved overrides together, so a key moved between two actions
## stays moved across reloads. A conflicting hand-edited file falls back to defaults.
static func apply(saved: Variant) -> void:
	var effective := {}
	var defaults := {}
	for action in available_actions():
		var definition: Dictionary = ProjectSettings.get_setting("input/" + action)
		var events: Array = definition.events.duplicate()
		if OS.has_feature("web") and action in [&"fullscreen", &"debug_free_camera"]:
			events.clear()
		defaults[action] = events
		if saved is Dictionary:
			var slots: Variant = saved.get(String(action))
			if slots is Dictionary:
				events = _with_override(events, slots.get("keyboard"), Source.KEYBOARD)
				if _valid(slots.get("keyboard"), Source.KEYBOARD) and slots.get("key_label") is int:
					(events[0] as InputEventKey).key_label = slots["key_label"]
				events = _with_override(events, slots.get("gamepad"), Source.GAMEPAD)
		effective[action] = events

	if _has_duplicate(effective):
		effective = defaults

	for action: StringName in effective:
		Input.action_release(action)
		InputMap.action_erase_events(action)
		for event: InputEvent in effective[action]:
			InputMap.action_add_event(action, event)
	if not OS.has_feature("web"):
		# Escape remains a desktop shortcut even after the primary key changes.
		var escape := InputEventKey.new()
		escape.physical_keycode = KEY_ESCAPE
		InputMap.action_add_event(&"options_menu", escape)


## Returns a user-facing error, or an empty string after saving the new binding.
static func rebind(action: StringName, source: Source, event: InputEvent, swap_keyboard := false) -> String:
	var binding: Variant = _token(event)
	if not _valid(binding, source) or (event is InputEventKey and not _valid_key_modifiers(event)):
		return "This input is reserved. Try another."
	# Options handles its shortcut before gamepad GUI navigation.
	if action == &"options_menu" and source == Source.GAMEPAD and (
			(binding is int and binding in [JOY_BUTTON_A, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN,
				JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]) or
			(binding is Vector2i and binding.x in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y])):
		return "Choose a control that leaves menu navigation available."

	var other := _conflicting_action(action, binding)
	var saved := _settings_dictionary(BINDINGS)
	if not other.is_empty():
		var previous_key := _primary_key(action) if swap_keyboard and source == Source.KEYBOARD else null
		if previous_key == null:
			return "%s already uses %s." % [ACTIONS[other], _event_label(event)]
		_store_slot(saved, other, Source.KEYBOARD, previous_key)
	_store_slot(saved, action, source, event)
	apply(saved)
	Settings.set_value(BINDINGS, saved)
	return ""


## A swap needs an existing primary key to give to the other action.
static func can_swap_key(action: StringName, event: InputEventKey) -> bool:
	return _valid(event.physical_keycode, Source.KEYBOARD) and _valid_key_modifiers(event) and (
		_primary_key(action) != null and not _conflicting_action(action, event.physical_keycode).is_empty())


static func _primary_key(action: StringName) -> InputEventKey:
	for existing in InputMap.action_get_events(action):
		if existing is InputEventKey and _valid(existing.physical_keycode, Source.KEYBOARD):
			return existing
	return null


static func _conflicting_action(action: StringName, binding: Variant) -> StringName:
	for other in available_actions():
		if other == action:
			continue
		for existing in InputMap.action_get_events(other):
			var occupied: Variant = _token(existing)
			if typeof(occupied) == typeof(binding) and occupied == binding:
				return other
	return &""


static func _store_slot(saved: Dictionary, action: StringName, source: Source, event: InputEvent) -> void:
	var previous: Variant = saved.get(String(action))
	var slots: Dictionary = previous if previous is Dictionary else {}
	if source == Source.KEYBOARD:
		slots["keyboard"] = _token(event)
		slots["key_label"] = (event as InputEventKey).key_label
	else:
		slots["gamepad"] = _token(event)
	saved[String(action)] = slots


static func _valid_key_modifiers(event: InputEventKey) -> bool:
	return not (event.ctrl_pressed or event.alt_pressed or event.meta_pressed or
		(event.shift_pressed and event.physical_keycode != KEY_SHIFT))


## Let shortcuts work while Shift is held for sprint. Browser and system
## shortcuts use the other modifiers, and analog shortcuts need an exact edge.
static func pressed(event: InputEvent, action: StringName) -> bool:
	if event is InputEventJoypadMotion:
		return Input.is_action_just_pressed_by_event(action, event, true)
	if event is InputEventKey and (event.ctrl_pressed or event.alt_pressed or event.meta_pressed):
		return false
	return event.is_action_pressed(action)


static func _has_duplicate(bindings: Dictionary) -> bool:
	var seen := {}
	for action: StringName in bindings:
		for event: InputEvent in bindings[action]:
			var binding: Variant = _token(event)
			if seen.has(binding):
				return true
			seen[binding] = true
	return false


static func _with_override(events: Array, binding: Variant, source: Source) -> Array:
	if not _valid(binding, source):
		return events
	var replacement: InputEvent
	if source == Source.KEYBOARD:
		var key := InputEventKey.new()
		key.physical_keycode = binding
		replacement = key
		events = events.filter(func(event: InputEvent) -> bool: return not event is InputEventKey)
	elif binding is Vector2i:
		var motion := InputEventJoypadMotion.new()
		motion.axis = binding.x
		motion.axis_value = binding.y
		replacement = motion
	else:
		var button := InputEventJoypadButton.new()
		button.button_index = binding
		replacement = button
	if source == Source.GAMEPAD:
		events = events.filter(func(event: InputEvent) -> bool:
			return not (event is InputEventJoypadButton or event is InputEventJoypadMotion))
	replacement.device = -1
	events.push_front(replacement)
	return events


## Store physical keys and standard pad button IDs as disjoint integers;
## directional pad axes keep both the axis and its sign.
static func _token(event: InputEvent) -> Variant:
	if event is InputEventKey:
		return (event as InputEventKey).physical_keycode
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).button_index
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		return Vector2i(motion.axis, int(signf(motion.axis_value)))
	if event is InputEventMouseButton:
		return event.as_text()
	return null


static func _valid(binding: Variant, source: Source) -> bool:
	if source == Source.KEYBOARD:
		if not binding is int or binding < KEY_SPACE or binding in [
				KEY_ESCAPE, KEY_TAB, KEY_BACKTAB, KEY_ENTER, KEY_KP_ENTER,
				KEY_CTRL, KEY_ALT, KEY_META, KEY_MENU]:
			return false
		# Browsers and the OS reserve these before the game's canvas sees them.
		return not OS.has_feature("web") or binding < KEY_F1 or binding > KEY_F35
	if binding is int:
		return binding >= JOY_BUTTON_A and binding <= JOY_BUTTON_DPAD_RIGHT and binding != JOY_BUTTON_GUIDE
	return binding is Vector2i and binding.x >= 0 and binding.x < PAD_AXES.size() and (
		binding.y == 1 or (binding.y == -1 and binding.x < JOY_AXIS_TRIGGER_LEFT))


static func _event_label(event: InputEvent) -> String:
	if event is InputEventJoypadButton:
		return PAD_BUTTONS[event.button_index]
	if event is InputEventJoypadMotion:
		return PAD_AXES[event.axis][int(event.axis_value > 0.0)]
	return _key_label(event)


static func _key_label(event: InputEventKey) -> String:
	var label := event.key_label
	if label == KEY_NONE and not OS.has_feature("web") and DisplayServer.get_name() != "headless":
		label = DisplayServer.keyboard_get_label_from_physical(event.physical_keycode)
	return OS.get_keycode_string(event.physical_keycode if label == KEY_NONE else label)


static func _settings_dictionary(key: String) -> Dictionary:
	var saved: Variant = Settings.get_value(key, {})
	return saved.duplicate(true) if saved is Dictionary else {}
