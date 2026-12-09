class_name PanelFit
extends RefCounted
## Helpers for fitting a menu panel (OptionsPanel, CoopPanel) to a phone's
## screen, held upright or sideways: the part of the screen clear of notches,
## and rows that stack when they don't fit side by side.

## Panels keep this far from the edge of the safe area.
const EDGE := 8.0
## A panel narrower than this stacks its rows (a name over its control).
const NARROW := 460.0
## BoxContainers marked with this meta (see stackable) lay out top to bottom
## in a narrow panel.
const STACK_META := &"stack_when_narrow"


## The part of `host`'s area (a full-screen Control) that panels may use:
## clear of notches and rounded corners when `touch`, and of EDGE all round.
static func safe_rect(host: Control, touch: bool) -> Rect2:
	var area := Rect2(Vector2.ZERO, host.size)
	if touch:
		var insets := Device.safe_area_css() * (Device.pixel_ratio() / host.get_window().content_scale_factor)
		area = Rect2(area.position + Vector2(insets.x, insets.y), area.size - Vector2(insets.x + insets.z, insets.y + insets.w))
	return area.grow(-EDGE)


## A panel's width: at most `max_width`, within `area`, and, so that it stays
## centered on the screen, within the narrower side's safe space.
static func width_in(host: Control, area: Rect2, max_width: float) -> float:
	var left := area.position.x
	var right := host.size.x - area.end.x
	return minf(max_width, host.size.x - 2.0 * maxf(left, right))


## The height likewise, for a panel centered on the screen.
static func height_in(host: Control, area: Rect2) -> float:
	var top := area.position.y
	var bottom := host.size.y - area.end.y
	return host.size.y - 2.0 * maxf(top, bottom)


## Marks a row (a name and what it sets, or a few buttons) as one that stacks.
static func stackable(row: BoxContainer) -> BoxContainer:
	row.set_meta(STACK_META, true)
	return row


## Lays out the stackable rows under `root` side by side, or top to bottom
## when `narrow` (a name's own width then stops mattering: `name_min` is 0).
static func stack_rows(root: Node, narrow: bool) -> void:
	for node in root.find_children("*", "BoxContainer", true, false):
		var row := node as BoxContainer
		if row.has_meta(STACK_META) and row.vertical != narrow:
			row.vertical = narrow
