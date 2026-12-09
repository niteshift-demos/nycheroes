class_name UiTheme
extends RefCounted
## What every menu shares: the keyboard and gamepad focus ring, and the
## colors of text on the controls (checked against WCAG AA, 4.5:1, by
## tests/accessibility_test.gd). The ring is a 3 px light-yellow frame: it
## stays visible on the blue buttons, the dark panels and the selected
## segments alike, where the old 1 px white at 60% did not.
##
## Panels build their own themes for their button fills and add the ring with
## focus_box(); `window_theme()` (set on the window by Game) gives the same
## ring to every other control, such as a text box or a check box.

const FOCUS_COLOR := Color(1.0, 0.86, 0.35)
const FOCUS_WIDTH := 3
## Text on the menu panels.
const PANEL_COLOR := Color(0.08, 0.09, 0.12)
const TEXT_COLOR := Color(0.95, 0.96, 1.0)
## Notes and captions: dimmer, still above 4.5:1 on the panel.
const NOTE_COLOR := Color(0.72, 0.75, 0.82)
## A button's fill (and its text TEXT_COLOR), a segment's, and a chosen one's.
const BUTTON_FILL := Color(0.2, 0.32, 0.55)
const SEGMENT_FILL := Color(0.17, 0.19, 0.25)
const CHOSEN_FILL := Color(0.17, 0.33, 0.62)
const CHOSEN_BORDER := Color(0.85, 0.92, 1.0)
## Controls drawn as a frame: the focus ring (and a chosen segment's border)
## are meant to show without the fill.
const FOCUS_TYPES: Array[String] = [
	"Button", "CheckBox", "CheckButton", "OptionButton", "MenuButton", "LinkButton",
	"LineEdit", "TextEdit", "HSlider", "VSlider", "ScrollContainer", "TabBar"]


## The ring: a frame over whatever is under it (no fill).
static func focus_box(corner := 5) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.draw_center = false
	box.border_color = FOCUS_COLOR
	box.set_border_width_all(FOCUS_WIDTH)
	box.set_corner_radius_all(corner)
	return box


## Gives the focus ring to the control types of `theme` that take one.
static func add_focus(theme: Theme, types: Array[String] = FOCUS_TYPES) -> void:
	for type in types:
		theme.set_stylebox("focus", type, focus_box())


## A theme for the window: the ring on every control type, so a control no
## panel dresses still shows where the keyboard is.
static func window_theme() -> Theme:
	var theme := Theme.new()
	add_focus(theme)
	return theme


## The relative luminance of a color (WCAG), 0 black to 1 white.
static func luminance(color: Color) -> float:
	var parts := [color.r, color.g, color.b]
	for i in 3:
		var value: float = parts[i]
		parts[i] = value / 12.92 if value <= 0.04045 else pow((value + 0.055) / 1.055, 2.4)
	return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]


## The WCAG contrast ratio between two opaque colors, 1 to 21.
static func contrast(a: Color, b: Color) -> float:
	var high := maxf(luminance(a), luminance(b))
	var low := minf(luminance(a), luminance(b))
	return (high + 0.05) / (low + 0.05)
