class_name CoopPanel
extends Control
## The co-op menu (M). In the public game (which the game joins by itself, see
## Net) it says so and how many are playing, with Leave (play alone), Host a
## private game and Join with a code; otherwise it offers the public game, and
## hosting a private game to send friends its link or room code, or joining a
## friend's game with theirs. Shows who's playing (and, in a private game,
## hosting), and the room's code and link to everyone in the game (and,
## quietly, when the co-op server has been gone for a few seconds). Dims the
## game behind it and takes the mouse while open; a click on that dimmed game
## closes it as the button comes up (pressed, the hero would punch), but the
## wheel doesn't. It has a Close button everywhere, takes the keyboard's focus
## when it opens and scrolls on a short screen. On touch screens
## (use_touch_layout) it gets bigger buttons, and the room
## code box becomes a browser text box, so the phone's keyboard comes up. In a
## computer's browser it also links to the Windows and Mac versions
## (download.html, next to the game's page; tools/build_web.ps1 puts it there).

signal toggled(open: bool)
## Change name was pressed (Game opens the NamePrompt).
signal rename_requested

const WIDTH := 460.0
const ERROR_COLOR := Color(1.0, 0.55, 0.45)
## The players line names this many at most (the public game can have dozens).
const MAX_NAMES := 12
## "Copied" goes back to "Copy link" after this long (seconds).
const COPIED_TIME := 2.0
## Room codes on the public site are four letters or digits; other signaling
## servers may use more (the box takes eight), so this is only a floor that
## catches an empty or half-typed box before it's sent.
const MIN_CODE_LENGTH := 4
## Space kept clear above and below the panel on a short screen.
const SCREEN_MARGIN := 16.0

var _status: Label
var _reconnecting: Label
var _public_button: Button
var _host_button: Button
var _join_row: HBoxContainer
var _code_edit: LineEdit
var _code_note: Label
var _join_box: VBoxContainer
var _scroll: ScrollContainer
var _outer: VBoxContainer
var _title_row: HBoxContainer
var _copy_button: Button
var _copy_timer: SceneTreeTimer
var _copy_callbacks: Array = []  # (JavaScriptBridge callbacks, kept alive until they fire)
var _invite: VBoxContainer
var _room: Label
var _room_code: Label
var _link_edit: LineEdit
var _players: Label
var _leave_button: Button
var _panel: PanelContainer
var _column: VBoxContainer
var _close_button: Button
var _hint: Label
var _download: LinkButton
var _name_label: Label
var _rename_button: Button
var _touch := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()
	resized.connect(_fit)
	Net.state_changed.connect(_refresh)
	Net.player_joined.connect(func(_id: int) -> void: _refresh())
	Net.player_left.connect(func(_id: int) -> void: _refresh())
	Net.host_changed.connect(func(_id: int) -> void: _refresh())
	Net.reconnecting_changed.connect(_refresh)
	Net.player_named.connect(func(_id: int) -> void: _refresh())
	_refresh()


func open() -> void:
	if visible:
		return
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh()
	_fit()
	_scroll.scroll_vertical = 0
	# Keyboard and gamepad players land on the first thing they can press; on a
	# touch screen there's no focus ring to show, only a stray highlight.
	if not _touch:
		_focus_first()
	toggled.emit(true)


func close() -> void:
	if not visible:
		return
	visible = false
	get_viewport().gui_release_focus()
	_reset_copy_button()
	_code_note.text = ""
	toggled.emit(false)


func toggle() -> void:
	if visible:
		close()
	else:
		open()


## Set up for fingers: a Close button instead of the M hint, buttons
## and boxes tall enough to tap, a tighter fit for phones' short screens, and
## the room code typed into a browser text box (WebTextField) in the browser.
func use_touch_layout() -> void:
	_touch = true
	_hint.visible = false  # (the Close button stays, as on a computer)
	_download.visible = false  # (no use on a phone or tablet)
	_column.add_theme_constant_override("separation", 9)
	(_panel.get_theme_stylebox("panel") as StyleBoxFlat).set_content_margin_all(16.0)
	var tappable: Array = [_close_button, _public_button, _host_button, _leave_button, _rename_button]
	tappable.append_array(_join_row.get_children())
	tappable.append_array(_link_edit.get_parent().get_children())
	for control: Control in tappable:
		control.custom_minimum_size.y = 44.0
	if OS.has_feature("web"):
		var field := WebTextField.new()
		field.line_edit = _code_edit
		field.clip = _scroll  # (it scrolls with the rest, and mustn't poke out of the panel)
		field.accessible_name = "Room code"
		add_child(field)


## True while typing in the menu, so its keys aren't game controls.
func is_typing() -> bool:
	return visible and get_viewport().gui_get_focus_owner() is LineEdit


func _gui_input(event: InputEvent) -> void:
	# A click on the dimmed game behind closes the menu, as the button comes up
	# (as OptionsPanel does): closed while it's down, the hero would read the
	# still-held button as a punch. The wheel is no click.
	if event is InputEventMouseButton:
		if not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			close()
		accept_event()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.0, 0.45))


func _refresh() -> void:
	if _status == null:
		return
	_name_label.text = "You're %s" % Net.player_name(Net.local_id())
	var state := Net.state
	var offline := state == Net.State.OFFLINE
	var public := Net.wants_public()  # (also looking for it, or waiting to try again)
	var count := Net.peers().size() + 1
	_public_button.visible = offline
	_public_button.text = "Try the public game again" if public else "Join the public game"
	_host_button.visible = offline or public
	_join_box.visible = offline or public
	_invite.visible = Net.is_online()
	_players.visible = Net.is_online()
	_reconnecting.visible = Net.is_reconnecting()
	_leave_button.visible = not offline or public
	_leave_button.text = "Leave (play alone)" if public else "Leave game"  # (the others play on)
	_status.remove_theme_color_override("font_color")
	match state:
		Net.State.OFFLINE:
			if public:
				_status.text = "Couldn't reach the public game; it'll be tried again in a while. You're playing alone meanwhile."
			elif Net.error:
				_status.text = Net.error
				_status.add_theme_color_override("font_color", ERROR_COLOR)
			else:
				_status.text = "You're playing alone. Join the public game with everyone playing online, or host a private game and send your friends the link, or join a friend's game with their room code."
		Net.State.CONNECTING:
			_status.text = "Joining the public game..." if public else "Connecting..."
		Net.State.HOSTING, Net.State.JOINED when Net.is_public:
			_status.text = "Everyone playing online is here, in the public game. Leave to play alone, or host a private game for just your friends."
		Net.State.HOSTING:
			_status.text = "You're hosting. Friends can join with the room code or the link."
		Net.State.JOINED:
			_status.text = "You're in %s's game. Friends can join with the room code or the link too." \
				% Net.player_name(Net.host_id)
	if Net.is_public:
		_room.text = "Public game  ·  %d player%s" % [count, "" if count == 1 else "s"]
		_room_code.text = "Room code: %s" % Net.room_code
	else:
		_room.text = "Room code: %s" % Net.room_code
	_room_code.visible = Net.is_public
	_link_edit.text = Net.invite_link()
	var names: Array[String] = []
	var everyone: Array = [Net.local_id()] + Array(Net.peers())
	for id: int in everyone.slice(0, MAX_NAMES):
		var notes: Array[String] = []
		if id == Net.local_id():
			notes.append("you")
		if id == Net.host_id and not Net.is_public:
			notes.append("host")
		names.append(Net.player_name(id) + (" (%s)" % ", ".join(notes) if notes else ""))
	if everyone.size() > MAX_NAMES:
		names.append("and %d more" % (everyone.size() - MAX_NAMES))
	_players.text = "Players: " + ", ".join(names)
	_fit.call_deferred()


## The first button showing gets the keyboard's focus.
func _focus_first() -> void:
	for control: Control in [_leave_button, _public_button, _host_button, _close_button]:
		if control.is_visible_in_tree():
			control.grab_focus()
			return


## Keeps the panel on a short screen: the content scrolls, rather than running
## off the top and bottom.
func _fit() -> void:
	if _scroll == null or not is_inside_tree():
		return
	var fixed := _panel.get_theme_stylebox("panel").get_minimum_size().y + _title_row.get_combined_minimum_size().y \
		+ _outer.get_theme_constant("separation")
	_scroll.custom_minimum_size.y = clampf(_column.get_combined_minimum_size().y,
		0.0, maxf(size.y - SCREEN_MARGIN * 2.0 - fixed, 100.0))


## Copies the invite link. In the browser, "Copied" waits for the browser to
## say it did (it refuses without a permission or a secure page); otherwise the
## link is picked out in its box, to copy by hand.
func _copy_link() -> void:
	var link := Net.invite_link()
	if OS.has_feature("web") and bool(JavaScriptBridge.eval("!!(navigator.clipboard && navigator.clipboard.writeText)", true)):
		_copy_button.text = "Copying..."
		var navigator: Variant = JavaScriptBridge.get_interface("navigator")
		_copy_callbacks = [
			JavaScriptBridge.create_callback(func(_args: Array) -> void: _copied(true)),
			JavaScriptBridge.create_callback(func(_args: Array) -> void: _copied(false))]
		var promise: Variant = navigator.clipboard.writeText(link)
		promise.then(_copy_callbacks[0]).catch(_copy_callbacks[1])
	else:
		DisplayServer.clipboard_set(link)
		_copied(true)


func _copied(worked: bool) -> void:
	if not visible:
		return
	if worked:
		_copy_button.text = "Copied"
	else:
		_copy_button.text = "Copy it by hand"
		_link_edit.grab_focus()
		_link_edit.select_all()
	_copy_timer = get_tree().create_timer(COPIED_TIME if worked else COPIED_TIME * 2.0)
	var timer := _copy_timer
	timer.timeout.connect(func() -> void:
		if timer == _copy_timer:
			_reset_copy_button())


func _reset_copy_button() -> void:
	_copy_timer = null
	if _copy_button:
		_copy_button.text = "Copy link"


## Joins with the typed code, unless it's empty or too short for any code:
## then says so, beside the box.
func _join_with_code() -> void:
	var code := _code_edit.text.strip_edges()
	if code.length() < MIN_CODE_LENGTH:
		_code_note.text = "Type in the room code first." if code.is_empty() \
			else "Room codes have at least %d characters." % MIN_CODE_LENGTH
		_code_edit.grab_focus()
		_scroll.ensure_control_visible(_code_note)  # (on a short screen it may be below the fold)
		return
	_code_note.text = ""
	Net.join(code)


func _build() -> void:
	var panel := PanelContainer.new()
	_panel = panel
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(WIDTH, 0.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.12, 0.94)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(22.0)
	panel.add_theme_stylebox_override("panel", style)
	panel.theme = _theme()
	add_child(panel)

	# The title and Close stay put while the rest scrolls.
	_outer = VBoxContainer.new()
	_outer.add_theme_constant_override("separation", 12)
	panel.add_child(_outer)
	var title_row := HBoxContainer.new()
	_title_row = title_row
	_outer.add_child(title_row)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_outer.add_child(_scroll)
	var column := VBoxContainer.new()
	_column = column
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 12)
	_scroll.add_child(column)

	var title := Label.new()
	title.text = "CO-OP"
	title.add_theme_font_size_override("font_size", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	_close_button = Button.new()
	_close_button.text = "Close"
	_close_button.pressed.connect(close)
	title_row.add_child(_close_button)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	column.add_child(name_row)
	_name_label = Label.new()
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.add_theme_font_size_override("font_size", 18)
	name_row.add_child(_name_label)
	_rename_button = Button.new()
	_rename_button.text = "Change name"
	_rename_button.pressed.connect(func() -> void: rename_requested.emit())
	name_row.add_child(_rename_button)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(WIDTH - 44.0, 0.0)
	column.add_child(_status)

	_reconnecting = Label.new()
	_reconnecting.text = "Reconnecting to the co-op server... (you're still playing together)"
	_reconnecting.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reconnecting.custom_minimum_size = Vector2(WIDTH - 44.0, 0.0)
	_reconnecting.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.75))
	_reconnecting.add_theme_font_size_override("font_size", 14)
	column.add_child(_reconnecting)

	_invite = VBoxContainer.new()
	_invite.add_theme_constant_override("separation", 8)
	column.add_child(_invite)
	_room = Label.new()
	_room.add_theme_font_size_override("font_size", 22)
	_invite.add_child(_room)
	_room_code = Label.new()  # (under the public game's name)
	_invite.add_child(_room_code)
	var link_row := HBoxContainer.new()
	link_row.add_theme_constant_override("separation", 8)
	_invite.add_child(link_row)
	_link_edit = LineEdit.new()
	_link_edit.editable = false
	_link_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	link_row.add_child(_link_edit)
	_copy_button = Button.new()
	_copy_button.text = "Copy link"
	_copy_button.pressed.connect(_copy_link)
	link_row.add_child(_copy_button)

	_players = Label.new()
	_players.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_players.custom_minimum_size = Vector2(WIDTH - 44.0, 0.0)
	column.add_child(_players)

	_leave_button = Button.new()
	_leave_button.pressed.connect(func() -> void: Net.leave())
	column.add_child(_leave_button)

	_public_button = Button.new()
	_public_button.pressed.connect(Net.join_public)
	column.add_child(_public_button)

	_host_button = Button.new()
	_host_button.text = "Host a private game"
	_host_button.pressed.connect(Net.host)
	column.add_child(_host_button)

	_join_box = VBoxContainer.new()
	_join_box.add_theme_constant_override("separation", 4)
	column.add_child(_join_box)
	var code_label := Label.new()
	code_label.text = "Room code of a friend's game"
	code_label.add_theme_font_size_override("font_size", 14)
	_join_box.add_child(code_label)
	_join_row = HBoxContainer.new()
	_join_row.add_theme_constant_override("separation", 8)
	_join_box.add_child(_join_row)
	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "K7M2"
	_code_edit.max_length = 8
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.accessibility_name = "Room code"
	_code_edit.text_changed.connect(func(text: String) -> void:
		var caret := _code_edit.caret_column
		_code_edit.text = text.to_upper()
		_code_edit.caret_column = caret
		_code_note.text = "")  # (typing again clears the complaint)
	_code_edit.text_submitted.connect(func(_text: String) -> void: _join_with_code())
	_join_row.add_child(_code_edit)
	var join_button := Button.new()
	join_button.text = "Join with code"
	join_button.pressed.connect(_join_with_code)
	_join_row.add_child(join_button)
	# Its own line under the box, always there, so a complaint doesn't push the
	# rest of the menu around. Text, not just a colour.
	_code_note = Label.new()
	_code_note.add_theme_font_size_override("font_size", 14)
	_code_note.add_theme_color_override("font_color", ERROR_COLOR)
	_code_note.custom_minimum_size.y = 20.0
	_join_box.add_child(_code_note)

	_hint = Label.new()
	_hint.text = "M or Esc closes this menu"
	_hint.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.75))
	_hint.add_theme_font_size_override("font_size", 14)
	column.add_child(_hint)

	_download = LinkButton.new()
	_download.text = "Get the game for Windows or Mac"
	_download.add_theme_font_size_override("font_size", 13)
	_download.add_theme_color_override("font_color", Color(0.6, 0.75, 1.0))
	_download.visible = OS.has_feature("web") and not Device.is_mobile()
	_download.pressed.connect(func() -> void:
		OS.shell_open(str(JavaScriptBridge.eval("location.href.split(/[?#]/)[0].replace(/[^/]*$/, '')")) + "download.html"))
	column.add_child(_download)


## Buttons that stand out from the dark panel.
static func _theme() -> Theme:
	var theme := Theme.new()
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var box := StyleBoxFlat.new()
		box.bg_color = {
			"normal": Color(0.2, 0.32, 0.55), "hover": Color(0.26, 0.4, 0.66),
			"pressed": Color(0.14, 0.24, 0.42), "disabled": Color(0.2, 0.2, 0.22)}.get(state, Color(0, 0, 0, 0))
		if state == "focus":
			box.draw_center = false
			box.border_color = Color(1.0, 1.0, 1.0)
			box.set_border_width_all(2)
		box.set_corner_radius_all(5)
		box.content_margin_left = 14.0
		box.content_margin_right = 14.0
		box.content_margin_top = 7.0
		box.content_margin_bottom = 7.0
		theme.set_stylebox(state, "Button", box)
	return theme
