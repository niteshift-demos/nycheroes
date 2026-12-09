class_name NamePrompt
extends Control
## Asks for the player's name: the first time the game starts (Game, unless
## nobody's there to answer), and from the co-op menu's Change name. The name
## is kept (the setting "player_name") and shown to the other players over
## our hero and in their menus (see Net.player_name, PlayerSync). The first
## time, the box starts with a made-up name, so Play goes straight on; later,
## Cancel (or Esc) keeps the old one. An empty box means the name shown in it
## as a placeholder (the made-up one, or the old one). Dims the game and takes
## the mouse while open (not over the loading screen, which is dark already,
## and whose text the dimming would push below readable contrast); Tab stays
## among its own buttons, and focus goes back to where it was on closing. On
## touch screens the box is a browser text box (WebTextField), so the phone's
## keyboard comes up. On short wide screens (a phone on its side) it sits at
## the top right, beside the loading screen's title and bar instead of over
## them, and above the keyboard.

signal toggled(open: bool)

const WIDTH := 400.0
## Screens shorter than this (UI units) get the box beside the loading screen.
const COMPACT_HEIGHT := 480.0
const MARGIN := 12.0
## Made-up names to start from: one of these and a number.
const SUGGESTIONS: Array[String] = ["Hero", "Comet", "Falcon", "Nova", "Bolt", "Spark", "Titan", "Shadow", "Blaze",
	"Echo", "Atlas", "Raven", "Jet", "Storm", "Vector", "Pulse"]

var _edit: LineEdit
var _cancel: Button
var _play: Button
var _title: Label
var _panel: PanelContainer
var _note: Label
## What an empty box means: the made-up name, or the one kept.
var _fallback := ""
var _previous_focus: Control


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()
	resized.connect(_layout)


## Whether the player has never picked a name.
static func needs_name() -> bool:
	return Net.local_name().is_empty()


func open() -> void:
	if visible:
		return
	var first := needs_name()
	_title.text = "WHAT'S YOUR HERO NAME?" if first else "CHANGE YOUR NAME"
	_fallback = _suggestion() if first else Net.local_name()
	_edit.text = _fallback
	_edit.placeholder_text = _fallback
	_cancel.visible = not first
	_play.text = "Play" if first else "Save"
	_previous_focus = get_viewport().gui_get_focus_owner()
	visible = true
	_layout()
	var loading := _loading()
	if loading:
		loading.make_room_for_prompt(true)
	queue_redraw()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	toggled.emit(true)
	if not OS.has_feature("web") or not Device.wants_touch_controls():
		_edit.grab_focus.call_deferred()
		_edit.select_all.call_deferred()


func close() -> void:
	if not visible:
		return
	visible = false
	var loading := _loading()
	if loading:
		loading.make_room_for_prompt(false)
	# Focus goes back to what had it (the co-op menu's button), not nowhere.
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()
	else:
		get_viewport().gui_release_focus()
	_previous_focus = null
	toggled.emit(false)


## True while it's open, so keys typed aren't game controls.
func is_typing() -> bool:
	return visible


## Bigger buttons and a browser text box, for fingers (see the top).
func use_touch_layout() -> void:
	for control: Control in [_edit, _cancel, _play]:
		control.custom_minimum_size.y = 44.0
	if OS.has_feature("web"):
		var field := WebTextField.new()
		field.line_edit = _edit
		field.capitals = false
		field.label = "Hero name"
		field.cancelled.connect(_cancel_pressed)
		add_child(field)


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel") and _cancel.visible:
		close()
		get_viewport().set_input_as_handled()


## Whether the game behind is dimmed: not over the loading screen, which is
## dark already (dimming that drops its text to 2:1).
func dims_game() -> bool:
	return _loading() == null


func _draw() -> void:
	if dims_game():
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.0, 0.55))


func _cancel_pressed() -> void:
	if _cancel.visible:
		close()


func _accept() -> void:
	var picked := Net.clean_name(_edit.text)
	if picked.is_empty():
		picked = _fallback
	Settings.set_value("player_name", picked)
	close()


static func _suggestion() -> String:
	return "%s%d" % [SUGGESTIONS.pick_random(), randi_range(10, 999)]


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(WIDTH, 0.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.12, 0.96)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(22.0)
	_panel.add_theme_stylebox_override("panel", style)
	_panel.theme = CoopPanel._theme()
	# Fit the box to its contents again as its note wraps (a Control only grows
	# by itself, and moves its offsets with it).
	_panel.minimum_size_changed.connect(_layout, CONNECT_DEFERRED)
	add_child(_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_panel.add_child(column)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 22)
	column.add_child(_title)
	_note = Label.new()
	_note.text = "Other players see it over your hero. Up to %d characters." % Net.NAME_LENGTH
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_font_size_override("font_size", 16)
	# 4.5:1 or more on the panel's dark color.
	_note.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.78))
	column.add_child(_note)

	_edit = LineEdit.new()
	_edit.max_length = Net.NAME_LENGTH
	_edit.placeholder_text = "Your name"
	_edit.accessibility_name = "Hero name"
	_edit.add_theme_font_size_override("font_size", 20)
	_edit.text_submitted.connect(func(_text: String) -> void: _accept())
	column.add_child(_edit)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 8)
	column.add_child(buttons)
	_cancel = Button.new()
	_cancel.text = "Cancel"
	_cancel.pressed.connect(close)
	buttons.add_child(_cancel)
	_play = Button.new()
	_play.pressed.connect(_accept)
	buttons.add_child(_play)

	# Tab goes round the box and buttons, not out to the game behind.
	var ring: Array[Control] = [_edit, _cancel, _play]
	for i in ring.size():
		ring[i].focus_next = ring[i].get_path_to(ring[(i + 1) % ring.size()])
		ring[i].focus_previous = ring[i].get_path_to(ring[(i + ring.size() - 1) % ring.size()])


## The loading screen under this, if it's still up.
func _loading() -> LoadingScreen:
	var found: Node = get_parent().get_node_or_null("LoadingScreen") if get_parent() else null
	if found is LoadingScreen and not found.is_queued_for_deletion():
		return found
	return null


## Centred; but on short wide screens at the top right, which leaves the
## loading screen's left half for its title and bar, and the top of a phone's
## screen free of its keyboard. Narrow screens (portrait phones) get a box as
## wide as the screen.
func _layout() -> void:
	if not _panel:
		return
	var width := minf(WIDTH, size.x - 2.0 * MARGIN)
	_panel.custom_minimum_size.x = width
	# (Offsets that leave no room: the box is as small as its contents allow,
	# and grows from its anchor.)
	if is_compact():
		_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_panel.grow_vertical = Control.GROW_DIRECTION_END
		_panel.offset_left = -MARGIN - width
		_panel.offset_right = -MARGIN
		_panel.offset_top = MARGIN
		_panel.offset_bottom = MARGIN
	else:
		_panel.set_anchors_preset(Control.PRESET_CENTER)
		_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		_panel.offset_left = -width * 0.5
		_panel.offset_right = width * 0.5
		_panel.offset_top = 0.0
		_panel.offset_bottom = 0.0
	_panel.reset_size()


## A short, wide screen: a phone on its side.
func is_compact() -> bool:
	return size.y < COMPACT_HEIGHT and size.x > size.y
