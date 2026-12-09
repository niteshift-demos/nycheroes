class_name DefenseHud
extends Control
## Feedback for dodging, blocking and countering, drawn over the game: a
## "PARRY!" / "PERFECT DODGE!" popup, and while the counter window is open a
## "COUNTER!" prompt naming the button, with a bar running down the time left
## and gold bars at the screen's edges (so it reads without the colour).

const GOLD := Color(1.0, 0.82, 0.2)
const POPUP_TIME := 0.9

var hero: Hero
## The prompt names the punch button for what we're playing on.
var touch := false

var _font: Font


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if hero == null or hero.defense == null:
		return
	var defense := hero.defense
	var middle := size.x * 0.5
	var age := defense.clock - defense.last_time
	if age < POPUP_TIME and defense.last_kind != &"":
		var text := "PARRY!" if defense.last_kind == &"parry" else "PERFECT DODGE!"
		var fade := 1.0 - clampf((age - POPUP_TIME * 0.5) / (POPUP_TIME * 0.5), 0.0, 1.0)
		var pop := 1.0 + 0.5 * clampf(1.0 - age / 0.15, 0.0, 1.0)
		var font_size := int(46.0 * pop)
		var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
		var at := Vector2(middle - width * 0.5, size.y * 0.3)
		draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, 8, Color(0, 0, 0, fade))
		draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, Color(GOLD, fade))
		# A quick white flash as time slows.
		var flash := clampf(1.0 - age / 0.18, 0.0, 1.0) * 0.22
		if flash > 0.0:
			draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 1.0, 1.0, flash))
	if defense.counter_ready():
		var left := defense.counter_time / HeroDefense.COUNTER_TIME
		var label := "COUNTER!  tap %s" % ("PUNCH" if touch else "PUNCH / click")
		var font_size := 30
		var width := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
		var at := Vector2(middle - width * 0.5, size.y * 0.62)
		draw_string_outline(_font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, 7, Color.BLACK)
		draw_string(_font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, GOLD)
		var bar := Rect2(middle - 110.0, at.y + 12.0, 220.0, 10.0)
		draw_rect(bar.grow(3.0), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * left, bar.size.y)), GOLD)
		var edge := Color(GOLD, 0.35 + 0.25 * sin(defense.clock * 16.0))
		draw_rect(Rect2(0.0, 0.0, 14.0, size.y), edge)
		draw_rect(Rect2(size.x - 14.0, 0.0, 14.0, size.y), edge)
