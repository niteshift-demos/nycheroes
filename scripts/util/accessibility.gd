class_name Accessibility
extends RefCounted
## The comfort and readability settings of the options menu's Accessibility
## page, read in one place: UI size, camera shake, the view widening at
## speed, reduced motion, and blood. All are kept in Settings.
##
## Reduced motion starts out from the browser's own preference
## (prefers-reduced-motion) until the player chooses: then camera shake and
## the speed-driven field of view are off and the spinners stand still.
## "Reduce motion" in the menu is a shortcut that sets those three together;
## each can still be changed on its own afterwards.
##
## UI size is the window's content scale (Window.content_scale_factor), so
## everything drawn by Control nodes follows it: the HUD, the menus, the name
## prompt, the touch buttons. On touch screens it multiplies the usual one
## unit per CSS pixel (Device.touch_ui_scale).

const UI_SCALES: Array[float] = [1.0, 1.25, 1.5, 2.0]
## The UI is never scaled up so far that less than this much of the screen is
## left, in UI units from top to bottom. The tallest menu without a scroll of
## its own, the co-op menu, is about 420 units high with its margins (checked
## by tests/accessibility_test.gd), so at every size offered, its buttons and
## the name card stay on screen: 1280x720 gets up to 150%, a phone held
## sideways (about 390 px high) only 100%.
const MIN_LOGICAL_HEIGHT := 440.0
const SHAKE_LEVELS: Array[String] = ["off", "low", "full"]
## How much of the camera's shake each level lets through.
const SHAKE_SHARE := {"off": 0.0, "low": 0.4, "full": 1.0}


## The browser says the player asked their system for less motion.
static func prefers_reduced_motion() -> bool:
	if not OS.has_feature("web"):
		return false
	return bool(JavaScriptBridge.eval(
		"(function () { try { return window.matchMedia('(prefers-reduced-motion: reduce)').matches; } catch (e) { return false; } })()",
		true))


## Reduced motion for what isn't the camera (spinners): the player's choice,
## else the browser's preference.
static func reduced_motion() -> bool:
	if Settings.has_value("reduced_motion"):
		return bool(Settings.get_value("reduced_motion"))
	return prefers_reduced_motion()


## "off", "low" or "full".
static func shake_level() -> String:
	var level := str(Settings.get_value("camera_shake", "")) if Settings.has_value("camera_shake") else ""
	if not level in SHAKE_LEVELS:
		level = "off" if prefers_reduced_motion() else "full"
	return level


## How much of the camera's shake to show, 0..1.
static func shake_share() -> float:
	return SHAKE_SHARE[shake_level()]


## Whether the view widens with speed.
static func speed_fov() -> bool:
	if Settings.has_value("speed_fov"):
		return bool(Settings.get_value("speed_fov"))
	return not prefers_reduced_motion()


## Whether blood sprays and pools are shown.
static func blood() -> bool:
	return bool(Settings.get_value("blood", true))


## The player's chosen UI size, one of UI_SCALES.
static func ui_scale() -> float:
	var chosen := float(Settings.get_value("ui_scale", 1.0))
	var best := UI_SCALES[0]
	for scale in UI_SCALES:
		if absf(scale - chosen) < absf(best - chosen):
			best = scale
	return best


## The base scale (touch screens: one unit per CSS pixel) for this window.
static func _base_scale(touch: bool) -> float:
	return Device.touch_ui_scale() if touch else 1.0


## The largest UI size that still leaves MIN_LOGICAL_HEIGHT of screen.
static func max_ui_scale(window_height: float, touch: bool) -> float:
	var allowed := window_height / (MIN_LOGICAL_HEIGHT * _base_scale(touch))
	var best := UI_SCALES[0]
	for scale in UI_SCALES:
		if scale <= allowed:
			best = scale
	return best


## The window's content scale for a UI size (`chosen`), kept to what fits.
static func content_scale(chosen: float, window_height: float, touch: bool) -> float:
	return _base_scale(touch) * minf(chosen, max_ui_scale(window_height, touch))


## Sets the window's content scale from the saved UI size.
static func apply_ui_scale(window: Window, touch: bool) -> void:
	var scale := content_scale(ui_scale(), float(window.size.y), touch)
	if not is_equal_approx(window.content_scale_factor, scale):
		window.content_scale_factor = scale
