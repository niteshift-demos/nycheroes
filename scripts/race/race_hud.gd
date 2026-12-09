class_name RaceHud
extends Control
## The ring race's HUD (see RingRace), over the game's own: while racing, the
## timer at the top with the ring you're on, the last split against your
## best (green when ahead, red when behind), an arrow that points the way to
## the next ring with its distance and height difference, and a marker on the
## ring itself when it's on screen. Near a race's start, a marker (or, close
## up, a prompt) names the course and your best time; after a finish, the
## time with its medal, whether it's a new best, and the splits. Down the
## left, who else is racing the course and everyone's finish times this
## visit (co-op). It draws only, takes no input, and works the same on touch
## screens (the race ends by itself when it's abandoned).

const MARGIN := 24.0
const GOOD := Color(0.45, 1.0, 0.55)
const BAD := Color(1.0, 0.45, 0.4)
const DIM := Color(1.0, 1.0, 1.0, 0.7)

@export var race: RingRace

var _font: Font
## The game's debug text (top left, on by default on computers) is wide: the
## race's HUD goes under it.
var _debug_label: Control


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	_debug_label = get_parent().get_node_or_null("DebugLabel") as Control


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if race == null or race.hero == null or size.x < MARGIN * 6.0 or size.y < MARGIN * 6.0:
		return
	match race.state:
		RingRace.State.RACING:
			_draw_race()
		RingRace.State.FINISHED:
			_draw_result()
		_:
			_draw_hint()
	_draw_racers()
	_draw_notices()


## Where the race's block starts: the top of the screen, or under the debug text.
func _top() -> float:
	if _debug_label and _debug_label.visible and _debug_label.get_rect().end.y > 0.0:
		return _debug_label.get_rect().end.y + 8.0
	return 12.0


func _draw_race() -> void:
	var course := race.course
	var middle := size.x * 0.5
	var top := _top()
	_centered(race.elapsed_text(), Vector2(middle, top + 46.0), 46)
	_centered("RING %d / %d  ·  %s" % [mini(race.next_ring + 1, course.rings.size()), course.rings.size(), course.title.to_upper()],
		Vector2(middle, top + 72.0), 16, DIM)
	var line_y := top + 96.0
	if race.splits.size() > 0:
		var last := race.splits.size() - 1
		var text := "RING %d  %s" % [last + 1, RingRace.format_time(race.splits[last])]
		var color := Color.WHITE
		if not is_nan(race.split_delta):
			text += "   %s" % RingRace.format_delta(race.split_delta)
			color = GOOD if race.split_delta <= 0.0 else BAD
		_centered(text, Vector2(middle, line_y), 20, color)
		line_y += 22.0
	if not race.best.is_empty():
		_centered("BEST  %s" % RingRace.format_time(race.best.time), Vector2(middle, line_y), 15, DIM)
	_draw_next_ring(Vector2(middle, line_y + 52.0))


## The arrow to the next ring (a compass: up is straight ahead of the camera)
## and the ring's marker on the screen.
func _draw_next_ring(arrow_center: Vector2) -> void:
	var camera := get_viewport().get_camera_3d()
	var target_world := race.next_ring_position()
	if camera == null or target_world == Vector3.INF:
		return
	var last := race.next_ring >= race.course.rings.size() - 1
	var color := RingRace.COLOR_FINISH if last else RingRace.COLOR_NEXT
	var target := WorldOrigin.to_local(target_world)
	var offset := camera.global_transform.basis.inverse() * (target - camera.global_position)
	var distance := target.distance_to(race.hero.global_position)
	var rise := target.y - race.hero.global_position.y
	var heading := Vector2(offset.x, -offset.z)
	var direction := heading.normalized() if heading.length() > 0.001 else Vector2.UP
	var side := Vector2(-direction.y, direction.x)
	var tip := arrow_center + direction * 22.0
	draw_colored_polygon(PackedVector2Array([tip, arrow_center - direction * 14.0 + side * 17.0,
		arrow_center - direction * 6.0, arrow_center - direction * 14.0 - side * 17.0]), color)
	draw_polyline(PackedVector2Array([tip, arrow_center - direction * 14.0 + side * 17.0,
		arrow_center - direction * 6.0, arrow_center - direction * 14.0 - side * 17.0, tip]), Color(0.0, 0.0, 0.0, 0.7), 2.0)
	var rise_text := "" if absf(rise) < 15.0 else ("  (%d m up)" % int(rise) if rise > 0.0 else "  (%d m down)" % int(-rise))
	_centered("%d m%s" % [int(distance), rise_text], arrow_center + Vector2(0.0, 44.0), 16, color)
	# On the ring itself.
	if not camera.is_position_behind(target) and distance > 30.0:
		var point := camera.unproject_position(target)
		if Rect2(Vector2.ZERO, size).grow(-MARGIN).has_point(point):
			draw_arc(point, 13.0, 0.0, TAU, 28, Color(0.0, 0.0, 0.0, 0.6), 5.0)
			draw_arc(point, 13.0, 0.0, TAU, 28, color, 2.5)


func _draw_hint() -> void:
	var course := race.hint_course
	if course == null:
		return
	var best := race.best_for(course.id)
	var best_text := "  ·  BEST %s" % RingRace.format_time(best.time) if not best.is_empty() else ""
	if race.hint_distance < RingRace.PROMPT_RANGE:
		_centered("RING RACE  ·  %s" % course.title.to_upper(), Vector2(size.x * 0.5, size.y * 0.66), 24, RingRace.COLOR_START)
		_centered("Fly into the beacon to start%s" % best_text, Vector2(size.x * 0.5, size.y * 0.66 + 28.0), 16)
		_centered("%d rings  ·  %.1f km  ·  %s" % [course.rings.size(), course.length() / 1000.0, course.blurb],
			Vector2(size.x * 0.5, size.y * 0.66 + 50.0), 14, DIM)
	_draw_marker(WorldOrigin.to_local(course.start + Vector3.UP * 60.0), "RACE · %s" % course.title.to_upper(),
		RingRace.COLOR_START, race.hint_distance)


func _draw_result() -> void:
	var result := race.result
	if result.is_empty():
		return
	var middle := size.x * 0.5
	var top := _top() + 12.0
	var splits: PackedFloat64Array = result.splits
	var height := 150.0 + (22.0 if int(result.medal) > 0 else 0.0)
	draw_rect(Rect2(middle - 170.0, top - 12.0, 340.0, height), Color(0.0, 0.0, 0.0, 0.5))
	_centered("FINISH", Vector2(middle, top + 14.0), 18, DIM)
	_centered(RingRace.format_time(result.time), Vector2(middle, top + 58.0), 46)
	var line_y := top + 84.0
	if result.best:
		var text := "NEW BEST!" if is_nan(result.delta) else "NEW BEST!  %s s" % RingRace.format_delta(result.delta)
		_centered(text, Vector2(middle, line_y), 22, GOOD)
	else:
		_centered("%s s   (best %s)" % [RingRace.format_delta(result.delta), RingRace.format_time(race.best_for(result.course.id).get("time", NAN))],
			Vector2(middle, line_y), 18, BAD)
	line_y += 24.0
	if int(result.medal) > 0:
		_centered("%s medal" % RingRace.medal_name(result.medal).to_upper(), Vector2(middle, line_y), 20, RingRace.medal_color(result.medal))
		line_y += 22.0
	var parts := PackedStringArray()
	for i in splits.size() - 1:
		parts.append(RingRace.format_time(splits[i]))
	_centered("Splits  " + "  ·  ".join(parts), Vector2(middle, line_y + 4.0), 12, DIM)


## Down the left: who's racing the course (or the one near) and how far
## along, and the finish times this visit.
func _draw_racers() -> void:
	var course := race.course if race.state != RingRace.State.IDLE else race.hint_course
	if course == null:
		return
	var rows := race.leaderboard(course.id)
	var racing: Array = []
	for id: int in race.rivals:
		if race.rivals[id].course == course.id:
			racing.append(id)
	if rows.is_empty() and racing.is_empty():
		return
	var at := Vector2(MARGIN, size.y * 0.34)
	_text(at, course.title.to_upper(), 14, DIM)
	at.y += 22.0
	for id: int in racing:
		var rival: Dictionary = race.rivals[id]
		_text(at, "%s  ring %d/%d" % [Net.player_name(id), rival.ring, course.rings.size()], 16, Net.player_color(id).lightened(0.35))
		at.y += 20.0
	var place := 1
	for row in rows:
		_text(at, "%d. %s  %s" % [place, row.name, RingRace.format_time(row.time)], 16, RingRace.COLOR_FINISH if row.you else Color.WHITE)
		at.y += 20.0
		place += 1


func _draw_notices() -> void:
	var y := maxf(size.y * 0.2, 130.0) + 130.0
	if race.state != RingRace.State.IDLE:
		y = size.y * 0.78  # (the race's block fills the top)
	for notice: Array in race.current_notices():
		_centered(notice[0], Vector2(size.x * 0.5, y), 20, notice[1])
		y += 26.0


## A marker for a scene position, at the screen's edge when it's off screen.
func _draw_marker(target: Vector3, label: String, color: Color, distance: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or size.x < MARGIN * 6.0 or size.y < MARGIN * 6.0:
		return
	var behind := camera.is_position_behind(target)
	var point := camera.unproject_position(target)
	var area := Rect2(Vector2.ZERO, size).grow(-MARGIN * 2.0)
	var on_screen := not behind and area.has_point(point)
	var center := area.get_center()
	var direction := (point - center).normalized()
	if behind:
		direction = -direction
	if not on_screen:
		var reach := minf(
			absf(area.size.x * 0.5 / direction.x) if absf(direction.x) > 0.001 else INF,
			absf(area.size.y * 0.5 / direction.y) if absf(direction.y) > 0.001 else INF)
		point = center + direction * reach
	var side := Vector2(-direction.y, direction.x)
	if on_screen:
		draw_colored_polygon(PackedVector2Array([point + Vector2(0.0, 6.0), point + Vector2(-9.0, -10.0), point + Vector2(9.0, -10.0)]), color)
	else:
		var tip := point + direction * 14.0
		draw_colored_polygon(PackedVector2Array([tip, point - direction * 6.0 + side * 10.0, point - direction * 6.0 - side * 10.0]), color)
	var text := "%s  %.1f km" % [label, distance / 1000.0] if distance >= 1000.0 else "%s  %d m" % [label, int(distance)]
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 14).x
	var text_at := point + Vector2(-width * 0.5, 30.0) - direction * 10.0
	text_at.x = clampf(text_at.x, 8.0, size.x - width - 8.0)
	_text(text_at, text, 14, color)


func _centered(text: String, at: Vector2, font_size: int, color := Color.WHITE) -> void:
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	_text(Vector2(at.x - width * 0.5, at.y), text, font_size, color)


func _text(at: Vector2, text: String, font_size: int, color := Color.WHITE) -> void:
	draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, 4, Color.BLACK)
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
