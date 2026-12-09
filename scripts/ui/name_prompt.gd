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
## keyboard comes up. It places itself and tells the loading screen what's
## left (LoadingScreen.set_room), so neither covers the other: in the middle
## on most screens; on short wide ones (a phone on its side) at the top right
## with the loading screen's title and bar beside it, and above the keyboard;
## and on those too narrow for both side by side, at the top with the loading
## screen below. Clicks beside its box go to the loading screen (the next tip).

signal toggled(open: bool)
## Closed with Cancel or Esc (not Play or Save).
signal cancelled

const WIDTH := 400.0
## Screens shorter than this (UI units) get the box beside the loading screen.
const COMPACT_HEIGHT := 480.0
const MARGIN := 12.0
## Beside the loading screen, the box is as wide as half the screen, within these.
const SIDE_MIN_WIDTH := 320.0
## The loading screen's title needs at least this much room beside the box.
const LOADING_MIN_WIDTH := 200.0

enum Place { CENTER, SIDE, STACK, TOP }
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
var _cancel_to := Callable()
var _place := Place.CENTER


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()
	resized.connect(_layout)
	gui_input.connect(_on_gui_input)
	_panel.item_rect_changed.connect(_sync_loading)


## Whether the player has never picked a name.
static func needs_name() -> bool:
	return Net.local_name().is_empty()


## `cancel_to` is called if it's closed with Cancel (Co-op's Change name
## reopens its menu).
func open(cancel_to := Callable()) -> void:
	if visible:
		return
	_cancel_to = cancel_to
	var first := needs_name()
	_title.text = "WHAT'S YOUR HERO NAME?" if first else "CHANGE YOUR NAME"
	_fallback = _suggestion() if first else Net.local_name()
	_edit.text = _fallback
	_edit.placeholder_text = _fallback
	_cancel.visible = not first
	_play.text = "Play" if first else "Save"
	_previous_focus = get_viewport().gui_get_focus_owner()
	visible = true
	var loading := _loading()
	if loading and not loading.tree_exited.is_connected(_on_loading_gone):
		loading.tree_exited.connect(_on_loading_gone, CONNECT_ONE_SHOT)
	_layout()
	queue_redraw()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	toggled.emit(true)
	if not OS.has_feature("web") or not Device.wants_touch_controls():
		_edit.grab_focus.call_deferred()
		_edit.select_all.call_deferred()


func close(cancelled_it := false) -> void:
	if not visible:
		return
	visible = false
	var loading := _loading()
	if loading:
		loading.set_room(Rect2())
	# Focus goes back to what had it (the co-op menu's button), not nowhere.
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()
	else:
		get_viewport().gui_release_focus()
	_previous_focus = null
	toggled.emit(false)
	var cancel_to := _cancel_to
	_cancel_to = Callable()
	if cancelled_it:
		cancelled.emit()
		if cancel_to.is_valid():
			cancel_to.call()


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
		field.handles_tab = true
		field.tabbed.connect(_tab_from_field)
		add_child(field)


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel") and _cancel.visible:
		close(true)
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
		close(true)


## Tab out of the browser's text box (WebTextField) goes on round the buttons.
func _tab_from_field(backwards: bool) -> void:
	var next := _edit.find_prev_valid_focus() if backwards else _edit.find_next_valid_focus()
	if next:
		next.grab_focus()


## A click or tap beside the box (the box takes its own): the loading screen
## behind shows its next tip.
func _on_gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	var touch := event as InputEventScreenTouch
	if (button and button.pressed and button.button_index == MOUSE_BUTTON_LEFT) or (touch and touch.pressed):
		var loading := _loading()
		if loading:
			loading.advance_tip()


## The loading screen has gone with this still open: the game behind is
## dimmed from now on, and the box may move.
func _on_loading_gone() -> void:
	queue_redraw()
	_layout()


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
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # (or it sets the box's least width)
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
	_cancel.pressed.connect(close.bind(true))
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


## Where the box goes (see the top), and the room that leaves the loading
## screen: both worked out here, from the same numbers.
func _layout() -> void:
	if not _panel:
		return
	var has_loading := _loading() != null
	var width := minf(WIDTH, size.x - 2.0 * MARGIN)
	_place = Place.CENTER
	if is_compact():
		width = minf(clampf(size.x * 0.5, SIDE_MIN_WIDTH, WIDTH), width)
		var room := size.x - width - 3.0 * MARGIN
		if not has_loading:
			_place = Place.TOP
		elif room >= LOADING_MIN_WIDTH:
			_place = Place.SIDE
		else:
			width = minf(WIDTH, size.x - 2.0 * MARGIN)
			_place = Place.STACK
	_panel.custom_minimum_size.x = width
	# (Offsets that leave no room: the box is as small as its contents allow,
	# and grows from its anchor.)
	match _place:
		Place.SIDE:
			_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			_panel.grow_vertical = Control.GROW_DIRECTION_END
			_panel.offset_left = -MARGIN - width
			_panel.offset_right = -MARGIN
			_panel.offset_top = MARGIN
			_panel.offset_bottom = MARGIN
		Place.TOP, Place.STACK:
			_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
			_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
			_panel.grow_vertical = Control.GROW_DIRECTION_END
			_panel.offset_left = -width * 0.5
			_panel.offset_right = width * 0.5
			_panel.offset_top = MARGIN
			_panel.offset_bottom = MARGIN
		_:
			_panel.set_anchors_preset(Control.PRESET_CENTER)
			_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
			_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
			_panel.offset_left = -width * 0.5
			_panel.offset_right = width * 0.5
			_panel.offset_top = 0.0
			_panel.offset_bottom = 0.0
	_note.visible = _place != Place.STACK  # (the box must be short, there)
	_panel.reset_size()
	_sync_loading()


## Tells the loading screen what the box leaves it: the left of the box
## beside it, or the part under it; the middle box leaves it all.
func _sync_loading() -> void:
	var loading := _loading()
	if not loading:
		return
	var room := Rect2()
	if visible:
		match _place:
			Place.SIDE:
				room = Rect2(0.0, 0.0, size.x - _panel.size.x - MARGIN, size.y)
			Place.STACK:
				var top := _panel.position.y + _panel.size.y
				room = Rect2(0.0, top, size.x, maxf(size.y - top, 1.0))
	loading.set_room(room)


## A short, wide screen: a phone on its side.
func is_compact() -> bool:
	return size.y < COMPACT_HEIGHT and size.x > size.y
