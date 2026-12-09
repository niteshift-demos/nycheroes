class_name GameHud
extends Control
## Player HUD: health bar, thugs taken down, a marker pointing to the nearest
## thug, and in co-op a marker for each other player (markers sit at the
## screen edge when what they point at is off screen), the game's status and
## short notices ("Player 2 is now the host"), plus the aerial photos' credit
## while any are shown. An Options button in the top right corner opens the
## options menu with a click (touch screens have TouchControls' gear instead),
## and a Hero button beside it that opens the menu on the hero's dressing room.
## A hit and a charging super jump get cues that don't rely on sound or on a
## colour: a red edge glow with the damage as a number, and a ring filling
## around the hero.

## The Options button was clicked.
signal options_requested
## The Hero button was clicked (the options menu, on its Hero page).
signal hero_requested

## Thugs closer than this and on screen don't need a marker.
const NEAR_ENOUGH := 35.0
## Other players have name tags; on screen and closer than this, that's enough.
const PLAYER_NEAR_ENOUGH := 120.0
## In a big public game, only the nearest few players get a marker.
const MAX_PLAYER_MARKERS := 8
const EDGE_MARGIN := 48.0
## On touch screens, markers keep this far from the right edge, off the buttons.
const TOUCH_BUTTONS_WIDTH := 100.0
const MARKER_COLOR := Color(1.0, 0.35, 0.25)
## Co-op notices show for this long (seconds).
const NOTICE_TIME := 6.0
## "Player joined" waits this long for their name (seconds).
const NAME_WAIT := 1.0
const NOTICE_COLOR := Color(1.0, 0.9, 0.45)
## The red glow at the screen's edge after a hit fades over this long (seconds).
## It fades once rather than flashing: nobody's photosensitive to a decay.
const HURT_GLOW_TIME := 0.7
const HURT_GLOW_BANDS := 16
## Below this share of health the bar says so in words ("LOW"), not just red.
const LOW_HEALTH := 0.3
const CHARGE_RING_RADIUS := 34.0
## The license (CC BY 4.0) asks for this whenever the photos are shown.
const AERIAL_CREDIT := "Aerial imagery: NYC OTI / NYS Orthoimagery Program 2024 (CC BY 4.0)"

@export var hero: Hero
@export var encounters: EncounterDirector
@export var players: PlayerSync
@export var city: CityStreamer

## Set on touch screens (by Game): the health bar moves to the top left, out
## of the thumbs' way, and the HUD keeps clear of the screen's notches and of
## the touch buttons in the top right.
var touch_controls: TouchControls:
	set(value):
		touch_controls = value
		if _options_button:
			_options_button.visible = value == null
			_hero_button.visible = value == null

var _font: Font
var _notices: Array = []  # [text, msec when it goes]
var _options_button: Button
var _hero_button: Button
var _debug_label: Control
## Where text has been drawn this frame (screen rectangles): later labels move
## out of the way of earlier ones, in the order they're drawn.
var _taken: Array[Rect2] = []
var _hurt_glow := 0.0  # seconds left of the red edge glow
var _last_damage := 0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	Net.player_joined.connect(func(id: int) -> void:
		if Net.is_public and Net.is_newcomer(id):  # (strangers: say who came)
			# Once their name has had a moment to arrive.
			get_tree().create_timer(NAME_WAIT).timeout.connect(func() -> void:
				if Net.peers().has(id):
					notify("%s joined" % Net.player_name(id))))
	Net.left_room.connect(func(id: int) -> void:
		if Net.is_online():
			notify("%s left" % Net.player_name(id)))
	Net.host_changed.connect(func(id: int) -> void:
		# The host left, or the server named another (not: we joined, or left);
		# nobody minds who hosts a public game.
		if Net.is_online() and not Net.is_public:
			notify("You're the host now" if id == Net.local_id() else "%s is now the host" % Net.player_name(id)))
	if hero:
		hero.hurt.connect(_on_hurt)
	_add_options_button()


func _on_hurt(damage: float) -> void:
	_hurt_glow = HURT_GLOW_TIME
	_last_damage = maxi(roundi(damage), 1)


## Shows a line near the top of the screen for a few seconds.
func notify(text: String) -> void:
	_notices.append([text, Time.get_ticks_msec() + int(NOTICE_TIME * 1000.0)])


## The notices showing now.
func current_notices() -> PackedStringArray:
	var now := Time.get_ticks_msec()
	_notices = _notices.filter(func(notice: Array) -> bool: return notice[1] > now)
	return PackedStringArray(_notices.map(func(notice: Array) -> String: return notice[0]))


func _process(delta: float) -> void:
	_hurt_glow = maxf(_hurt_glow - delta, 0.0)
	queue_redraw()


func _draw() -> void:
	var bar := Rect2(24.0, size.y - 44.0, 260.0, 18.0)
	if touch_controls:
		var insets := touch_controls.safe_insets
		bar = Rect2(insets.x + 20.0, insets.y + 32.0, 180.0, 14.0)
	_taken.clear()
	_taken.append(Rect2(bar.position.x - 3.0, bar.position.y - 28.0, bar.size.x + 24.0 + 150.0, bar.size.y + 34.0))
	if touch_controls:
		var column := touch_controls.safe_insets.z + TOUCH_BUTTONS_WIDTH
		_taken.append(Rect2(size.x - column, 0.0, column, size.y))
	if _options_button and _options_button.visible:
		_taken.append(_options_button.get_rect().merge(_hero_button.get_rect()).grow(4.0))
	_draw_hurt_glow()
	draw_rect(bar.grow(3.0), Color(0.0, 0.0, 0.0, 0.65))
	var health := hero.health / Hero.MAX_HEALTH
	var fill := Color(0.85, 0.15, 0.12).lerp(Color(0.2, 0.8, 0.3), health)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * health, bar.size.y)), fill)
	# A light frame, so the bar's extent reads whatever the colour behind it.
	draw_rect(bar.grow(3.0), Color(1.0, 1.0, 1.0, 0.7 if _hurt_glow <= 0.0 else 1.0), false, 1.5)
	var health_text := "HEALTH  %d" % ceili(hero.health)
	if health <= LOW_HEALTH:
		health_text += "  ·  LOW"
	if _hurt_glow > 0.0:
		health_text += "  (-%d)" % _last_damage
	_text(bar.position + Vector2(0.0, -8.0), health_text, 15,
		MARKER_COLOR.lightened(0.3) if health <= LOW_HEALTH or _hurt_glow > 0.0 else Color.WHITE)
	_text(Vector2(bar.end.x + 24.0, bar.end.y - 2.0), "Thugs down: %d" % Combat.defeated_count, 18)
	if hero.mode.name == &"KnockedOut":
		_centered_text(size.x * 0.5, size.y * 0.35, "KNOCKED OUT", 40, MARKER_COLOR)
	_draw_charge()
	_draw_coop_status()
	if city and city.photo_count > 0:
		var width := _font.get_string_size(AERIAL_CREDIT, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12).x
		var at := Vector2(size.x - width - 16.0, size.y - 12.0)
		if touch_controls:  # bottom middle, between the thumbs
			at = Vector2((size.x - width) * 0.5, size.y - touch_controls.safe_insets.w - 8.0)
		_taken.append(Rect2(at.x, at.y - 14.0, width, 18.0))
		_text(at, AERIAL_CREDIT, 12, Color(1.0, 1.0, 1.0, 0.9))
	var thug := encounters.nearest_thug(hero.world_position())
	if thug:
		_draw_marker(thug.global_position + Vector3.UP * 2.2, "THUGS", MARKER_COLOR, NEAR_ENOUGH)
	var ids: Array = players.remote_heroes.keys()
	if ids.size() > MAX_PLAYER_MARKERS:
		var at := hero.global_position
		ids.sort_custom(func(a: int, b: int) -> bool:
			return (players.remote_heroes[a] as Hero).global_position.distance_squared_to(at) \
				< (players.remote_heroes[b] as Hero).global_position.distance_squared_to(at))
		ids.resize(MAX_PLAYER_MARKERS)
	for id: int in ids:
		var other: Hero = players.remote_heroes[id]
		_draw_marker(other.global_position + Vector3.UP * 2.6, Net.player_name(id).to_upper(),
			Net.player_color(id).lightened(0.35), PLAYER_NEAR_ENOUGH)


## A red glow at the screen's edges that fades after a hit: sound-free, and
## not a colour alone, since the health bar says "(-N)" too.
func _draw_hurt_glow() -> void:
	if _hurt_glow <= 0.0:
		return
	var strength := _hurt_glow / HURT_GLOW_TIME
	# Many thin bands, each fainter than the last: a soft edge, not steps.
	var thickness := minf(size.x, size.y) * 0.012
	for band in HURT_GLOW_BANDS:
		var inset := thickness * band
		var fade := 1.0 - float(band) / HURT_GLOW_BANDS
		var color := Color(0.9, 0.05, 0.05, 0.5 * strength * fade * fade)
		draw_rect(Rect2(inset, inset, size.x - inset * 2.0, thickness), color)
		draw_rect(Rect2(inset, size.y - inset - thickness, size.x - inset * 2.0, thickness), color)
		draw_rect(Rect2(inset, inset + thickness, thickness, size.y - inset * 2.0 - thickness * 2.0), color)
		draw_rect(Rect2(size.x - inset - thickness, inset + thickness, thickness, size.y - inset * 2.0 - thickness * 2.0), color)


## A ring filling around the hero while a super jump charges (hold jump);
## full, it says SUPER JUMP, so "ready" isn't only the ring closing.
func _draw_charge() -> void:
	var on_foot := hero.get_mode(&"OnFoot") as OnFootMode
	var camera := get_viewport().get_camera_3d()
	if camera == null or on_foot == null or hero.mode.name != &"OnFoot" or not on_foot.charging or on_foot.charge <= 0.0:
		return
	var target := hero.global_position + Vector3.UP * 1.0
	if camera.is_position_behind(target):
		return
	var center := camera.unproject_position(target)
	var charge := clampf(on_foot.charge, 0.0, 1.0)
	var ready := charge >= 1.0
	draw_arc(center, CHARGE_RING_RADIUS, 0.0, TAU, 48, Color(0.0, 0.0, 0.0, 0.55), 9.0)
	draw_arc(center, CHARGE_RING_RADIUS, -PI * 0.5, -PI * 0.5 + TAU * charge, 48,
		Color(1.0, 0.85, 0.3) if not ready else Color.WHITE, 5.0)
	if ready:
		_centered_text(center.x, center.y - CHARGE_RING_RADIUS - 14.0, "SUPER JUMP", 16, Color(1.0, 0.9, 0.45))


func _draw_coop_status() -> void:
	var line := ""
	var count := Net.peers().size() + 1
	var people := "%d player%s" % [count, "" if count == 1 else "s"]
	match Net.state:
		Net.State.CONNECTING:
			line = "Co-op: joining the public game..." if Net.wants_public() else "Co-op: connecting..."
		Net.State.HOSTING, Net.State.JOINED when Net.is_public:
			line = "Public game %s  ·  %s" % [Net.room_code, people]
		Net.State.HOSTING:
			line = "Co-op: hosting room %s  ·  %s" % [Net.room_code, people]
		Net.State.JOINED:
			line = "Co-op: room %s  ·  %s" % [Net.room_code, people]
	if Net.is_reconnecting():  # (the game goes on meanwhile)
		line += "  ·  reconnecting..."
	# Under the buttons (and whatever stats text is showing: it runs the width
	# of the screen), then the notices under that, so none sit on another.
	var below := 0.0
	var stats_showing := false
	if _options_button and _options_button.visible:
		below = _options_button.get_rect().end.y + 22.0
	if touch_controls:
		below = touch_controls.safe_insets.y + 78.0
	if _debug_label == null:
		_debug_label = get_parent().get_node_or_null("DebugLabel") as Control
	if _debug_label and _debug_label.is_visible_in_tree():
		below = maxf(below, _debug_label.get_rect().end.y + 22.0)
		stats_showing = true
	var y := maxf(size.y * 0.2, 130.0)
	if line:
		var width := _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 16).x
		var right := size.x - 24.0
		if touch_controls:  # (under the co-op button, or, pushed down by stats, left of the column of buttons)
			right = size.x - touch_controls.safe_insets.z - (TOUCH_BUTTONS_WIDTH + 8.0 if stats_showing else 16.0)
		var at := Vector2(right - width, maxf(below, 30.0))
		_taken.append(Rect2(at.x, at.y - 16.0, width, 22.0))
		_text(at, line, 16)
		y = maxf(y, at.y + 34.0)
	# Notices: centered, under the status and the debug text.
	for text in current_notices():
		var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 22).x
		_taken.append(Rect2((size.x - width) * 0.5, y - 22.0, width, 30.0))
		_text(Vector2((size.x - width) * 0.5, y), text, 22, NOTICE_COLOR)
		y += 30.0


## Draws a label centred at `x` with its text's baseline at `y`, moved up or
## down by whole lines to the nearest spot that's on screen and clear of the
## text already drawn (the first label drawn keeps its place: the thugs'
## marker is drawn before the players').
func _label_clear(x: float, y: float, text: String, font_size: int, color: Color) -> void:
	var spot := _clear_spot(x, y, text, font_size)
	_text(Vector2(spot.position.x, spot.position.y + font_size), text, font_size, color)


## Where `_label_clear` puts the label (and keeps it taken).
func _clear_spot(x: float, y: float, text: String, font_size: int) -> Rect2:
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	var step := float(font_size) + 4.0
	var rect := Rect2(clampf(x - width * 0.5, 4.0, maxf(size.x - width - 4.0, 4.0)), y - font_size, width, font_size + 4.0)
	var screen := Rect2(Vector2.ZERO, size).grow(-2.0)
	var chosen := rect
	for shift in [0.0, 1.0, -1.0, 2.0, -2.0, 3.0, -3.0]:
		var candidate := Rect2(rect.position + Vector2(0.0, shift * step), rect.size)
		if screen.encloses(candidate) and not _taken.any(func(taken: Rect2) -> bool: return taken.intersects(candidate)):
			chosen = candidate
			break
	_taken.append(chosen)
	return chosen


## A marker pointing at a scene position, labeled with the distance to it.
## Skipped when the spot is on screen and closer than `near_enough`.
func _draw_marker(target: Vector3, label: String, color: Color, near_enough: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or size.x < EDGE_MARGIN * 3.0 or size.y < EDGE_MARGIN * 3.0:
		return
	var distance := target.distance_to(hero.global_position)
	var behind := camera.is_position_behind(target)
	var point := camera.unproject_position(target)
	var area := Rect2(Vector2.ZERO, size).grow(-EDGE_MARGIN)
	if touch_controls:
		# Clear of notches, and left of the column of touch buttons.
		var insets := touch_controls.safe_insets + Vector4(0.0, 0.0, TOUCH_BUTTONS_WIDTH, 0.0)
		area = Rect2(area.position + Vector2(insets.x, insets.y), area.size - Vector2(insets.x + insets.z, insets.y + insets.w))
	var on_screen := not behind and area.has_point(point)
	if on_screen and distance < near_enough:
		return

	var center := area.get_center()  # the screen's middle, less any notches
	var direction := (point - center).normalized()
	if behind:
		direction = -direction
	if not on_screen:
		# Slide out from the middle of the screen to its edge.
		var reach := minf(
			absf((area.size.x * 0.5) / direction.x) if absf(direction.x) > 0.001 else INF,
			absf((area.size.y * 0.5) / direction.y) if absf(direction.y) > 0.001 else INF)
		point = center + direction * reach
	if _options_button and _options_button.visible:
		var button := _options_button.get_rect().merge(_hero_button.get_rect()).grow(24.0)  # (kept clear of them)
		if button.has_point(point):
			point.y = button.end.y
	var side := Vector2(-direction.y, direction.x)
	var tip := point + direction * 14.0
	draw_colored_polygon(PackedVector2Array([tip, point - direction * 6.0 + side * 10.0, point - direction * 6.0 - side * 10.0]), color)
	var text := "%s %d m" % [label, distance]
	# (Player colours can be dark: the text is lightened so it reads on sky or sea.)
	_label_clear(point.x - direction.x * 10.0, point.y + 30.0 - direction.y * 10.0, text, 16, color.lerp(Color.WHITE, 0.4))


## Two small buttons in the top right corner: "HERO" and "OPTIONS  O". They
## never take the keyboard's focus (Space would press them; the keys O and the
## menu's own tabs are the keyboard's way in), and work as the mouse button
## goes down: the menu is open by the time the hero would read it as a punch.
func _add_options_button() -> void:
	_options_button = _make_button("OptionsButton", "OPTIONS  ·  O", 16.0)
	_options_button.pressed.connect(options_requested.emit)
	add_child(_options_button)
	# Left of it, wherever its text makes it end up.
	_hero_button = _make_button("HeroButton", "HERO", 0.0)
	_hero_button.pressed.connect(hero_requested.emit)
	add_child(_hero_button)
	_options_button.resized.connect(_place_hero_button)
	_place_hero_button.call_deferred()


func _place_hero_button() -> void:
	_hero_button.offset_left = -(16.0 + _options_button.size.x + 8.0)
	_hero_button.offset_right = _hero_button.offset_left


func _make_button(button_name: String, text: String, right_margin: float) -> Button:
	var button := Button.new()
	button.name = button_name
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.add_theme_font_size_override("font_size", 15)
	for state: String in ["normal", "hover", "pressed"]:
		var box := StyleBoxFlat.new()
		box.bg_color = {"normal": Color(0.0, 0.0, 0.0, 0.55), "hover": Color(0.2, 0.32, 0.55, 0.9),
			"pressed": Color(1.0, 1.0, 1.0, 0.38)}[state]
		box.border_color = Color(1.0, 1.0, 1.0, 0.8)
		box.set_border_width_all(1)
		box.set_corner_radius_all(14)
		box.content_margin_left = 14.0
		box.content_margin_right = 14.0
		box.content_margin_top = 5.0
		box.content_margin_bottom = 5.0
		button.add_theme_stylebox_override(state, box)
	# Pinned to the right edge, growing leftwards to fit its text.
	button.anchor_left = 1.0
	button.anchor_right = 1.0
	button.offset_left = -right_margin
	button.offset_right = -right_margin
	button.offset_top = 14.0
	button.offset_bottom = 14.0
	button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	button.visible = touch_controls == null
	return button


## Text with its middle (not its start) at `x`.
func _centered_text(x: float, y: float, text: String, font_size: int, color := Color.WHITE) -> void:
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	_text(Vector2(x - width * 0.5, y), text, font_size, color)


func _text(at: Vector2, text: String, font_size: int, color := Color.WHITE) -> void:
	draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, 4, Color.BLACK)
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
