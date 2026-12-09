class_name LoadingScreen
extends Control
## Covers the game while the city first loads, so it doesn't look frozen:
## the title, a bar for the tiles loaded so far (CityStreamer: loaded_counts
## and pending_count; it never goes back), what's happening (as a percentage),
## a spinner and a tip. Once the city has loaded and the hero stands on the
## ground (the hero isn't frozen any more), it fades out and goes. Game adds it
## under the NamePrompt, so a name can be picked meanwhile; the world draws
## behind it all along, so shaders are ready when it lifts.
##
## Everything stays visible while the NamePrompt is up: the prompt works out
## where it goes and tells this the free part of the screen (set_room), and
## the title, bar, status and tip fit into that, shrinking and dropping the
## title and tip if it's tiny. All its text is at least
## 4.5:1 against the background (the prompt doesn't dim it). The tip changes
## every TIP_TIME seconds, or at a click or tap (also outside the prompt's
## box: it passes those on, advance_tip); with the browser's
## prefers-reduced-motion it only changes at a click or tap, and the spinner,
## the bar's easing and the fade-out stand still.

## Gone this long after the city has loaded, even if the hero isn't down yet (s).
const AFTER_LOAD_LIMIT := 6.0
const FADE_TIME := 0.6
## Beside the name prompt on screens shorter than this (UI units), the title is smaller.
const COMPACT_HEIGHT := 480.0
const COLUMN_WIDTH := 480.0
const MARGIN := 16.0
const BACKGROUND := Color(0.05, 0.06, 0.09)
const ACCENT := Color(0.85, 0.12, 0.12)
const TIPS: Array[String] = [
	"Shift: super speed. Run into thugs to bowl them over.",
	"Hold Space to charge a super jump.",
	"F to fly; Space and C go up and down.",
	"E or right mouse shoots a web to swing from.",
	"Punch in the air for a dive attack.",
	"M: play with everyone online, alone, or with friends.",
	"T steps the time of day on.",
	"O opens the options: graphics, sound, controls.",
]
const TOUCH_TIPS: Array[String] = [
	"The right side of the screen looks around.",
	"Hold jump to charge a super jump.",
	"The co-op button: play with everyone online, alone, or with friends.",
	"The gear opens the options: graphics, sound, controls.",
]
const TIP_TIME := 8.0

@export var city: CityStreamer
@export var hero: Hero

var _bar: ProgressBar
var _status: Label
var _tip: Label
var _spinner: Control
var _title: Label
var _column: VBoxContainer
## The part of the screen the title, bar and status fit in; no area is all of it.
var _room := Rect2()
var _last_advance_msec := -1000
var _reduced_motion := false
var _tip_index := 0
var _tip_changed_at := 0.0
var _progress := 0.0
var _loaded_at := -1.0
var _time := 0.0
var _fading := false
var _tips := TIPS


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_reduced_motion = Device.is_web() and str(JavaScriptBridge.eval(
		"String(matchMedia('(prefers-reduced-motion: reduce)').matches)", true)) == "true"
	_build()
	resized.connect(_layout)
	_layout()
	gui_input.connect(_on_gui_input)
	city.initial_load_finished.connect(func(_seconds: float) -> void: _loaded_at = _time, CONNECT_ONE_SHOT)


## Touch screens get tips about the on-screen controls.
func use_touch_layout() -> void:
	_tips = TOUCH_TIPS
	_tip_index = 0
	_tip.text = _tips[0]


## The name prompt takes part of the screen: fit into the rest (an empty
## Rect2 is all of it).
func set_room(room: Rect2) -> void:
	_room = room
	_layout()


func _process(delta: float) -> void:
	_time += delta
	if not _reduced_motion:
		_spinner.rotation += delta * 4.0
	if _fading:
		modulate.a = 0.0 if _reduced_motion else maxf(modulate.a - delta / FADE_TIME, 0.0)
		if modulate.a <= 0.0:
			queue_free()
		return
	var loaded := 0
	for n in city.loaded_counts:
		loaded += n
	var pending := city.pending_count()
	var fraction := float(loaded) / float(loaded + pending) if loaded + pending > 0 else 0.0
	if _loaded_at >= 0.0:
		fraction = 1.0
	# Never back (more tiles get asked for as it goes), and smoothly.
	_progress = maxf(_progress, minf(fraction, 0.99 if _loaded_at < 0.0 else 1.0))
	_bar.value = _progress if _reduced_motion else lerpf(_bar.value, _progress, 1.0 - exp(-6.0 * delta))
	if _loaded_at < 0.0:
		_status.text = "Getting the city ready..." if loaded == 0 else "Building New York  ·  %d%%" % floori(_progress * 100.0)
	else:
		_status.text = "Landing in Times Square..."
		if not hero.frozen or _time - _loaded_at > AFTER_LOAD_LIMIT:
			_fading = true
			mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not _reduced_motion and _time - _tip_changed_at >= TIP_TIME:
		_tip_index += 1
		_tip_changed_at = _time
	_tip.text = _tips[_tip_index % _tips.size()]


## Shows the next tip, for a click or tap. (A tap gives a touch and then the
## mouse click made from it: one advance.)
func advance_tip() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_advance_msec < 250:
		return
	_last_advance_msec = now
	_tip_index += 1
	_tip_changed_at = _time


func _on_gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	var touch := event as InputEventScreenTouch
	if (button and button.pressed and button.button_index == MOUSE_BUTTON_LEFT) or (touch and touch.pressed):
		advance_tip()


## Title up top and progress low down, in a column as wide as fits: the
## screen's (narrow screens), or the room the name prompt left. Short rooms
## get a smaller title, then none, and no tip.
func _layout() -> void:
	if not _column:
		return
	var full := not _room.has_area()
	var area := Rect2(Vector2.ZERO, size) if full else _room
	var compact := size.y < COMPACT_HEIGHT and size.x > size.y
	var width := minf(COLUMN_WIDTH, area.size.x - 2.0 * MARGIN)
	var middle := area.position.x + area.size.x * 0.5
	_column.anchor_left = 0.0
	_column.anchor_right = 0.0
	_column.anchor_top = 0.0
	_column.anchor_bottom = 0.0
	_column.offset_left = middle - width * 0.5
	_column.offset_right = middle + width * 0.5
	if full and not compact:
		_column.offset_top = size.y * 0.12
		_column.offset_bottom = size.y * 0.9
	else:
		_column.offset_top = area.position.y + maxf(MARGIN, area.size.y * 0.06)
		_column.offset_bottom = area.end.y - MARGIN
	var font := 52
	if compact or not full:
		font = 40 if width >= 250.0 else 32
	_title.add_theme_font_size_override("font_size", font)
	# (Narrow rooms: a smaller status and no spinner, or the row would be wider than they are.)
	var narrow := width < 250.0
	_spinner.visible = not narrow
	_status.add_theme_font_size_override("font_size", 15 if narrow else 18)
	_title.visible = area.size.y >= 150.0
	_tip.visible = area.size.y >= 230.0


func _build() -> void:
	var background := ColorRect.new()
	background.color = BACKGROUND
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	# The title up top and the progress low down: the name prompt, if it's
	# up, sits in the middle between them.
	var column := VBoxContainer.new()
	_column = column
	column.add_theme_constant_override("separation", 14)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)

	var title := Label.new()
	_title = title
	title.text = "NYC HEROES"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 52)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.add_theme_color_override("font_outline_color", ACCENT)
	title.add_theme_constant_override("outline_size", 6)
	column.add_child(title)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(gap)

	_bar = ProgressBar.new()
	_bar.max_value = 1.0
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0.0, 12.0)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(1.0, 1.0, 1.0, 0.12)
	back.set_corner_radius_all(6)
	var fill := StyleBoxFlat.new()
	fill.bg_color = ACCENT
	fill.set_corner_radius_all(6)
	_bar.add_theme_stylebox_override("background", back)
	_bar.add_theme_stylebox_override("fill", fill)
	column.add_child(_bar)

	var status_row := HBoxContainer.new()
	status_row.alignment = BoxContainer.ALIGNMENT_CENTER
	status_row.add_theme_constant_override("separation", 10)
	column.add_child(status_row)
	_spinner = _Spinner.new()
	_spinner.custom_minimum_size = Vector2(18.0, 18.0)
	_spinner.pivot_offset = Vector2(9.0, 9.0)
	status_row.add_child(_spinner)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 18)
	_status.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.9))
	status_row.add_child(_status)

	_tip = Label.new()
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip.add_theme_font_size_override("font_size", 17)
	_tip.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.78))
	_tip.text = _tips[0]
	column.add_child(_tip)


## A ring with a gap, turned by the loading screen.
class _Spinner extends Control:
	func _draw() -> void:
		var center := size * 0.5
		draw_arc(center, size.x * 0.4, 0.0, TAU * 0.75, 24, LoadingScreen.ACCENT, 2.5, true)
