class_name WebShotReticle
extends RefCounted
## Shows what the centered web shot will do before the player fires.

const ZIP_COLOR := Color("#a8eeff")
const YANK_COLOR := Color("#ffd58a")
const OUTLINE := Color(0.02, 0.05, 0.08, 0.88)


static func draw(hud: Control, hero: Hero, binding: String) -> void:
	var web := hero.web_zip
	if hero.frozen or not web or hero.mode.name == &"KnockedOut":
		return
	var center := hud.size * 0.5
	var zipping := hero.mode.name == &"WebZip"
	var yanking := web.yank_time > 0.0
	var target := web.target
	if target == WebZipMode.Target.NONE and not zipping and not yanking:
		hud.draw_circle(center, 3.3, OUTLINE, true, -1.0, true)
		hud.draw_circle(center, 1.6, Color(1.0, 1.0, 1.0, 0.75), true, -1.0, true)
		return

	var yank := yanking or (not zipping and target == WebZipMode.Target.THUG)
	var color := YANK_COLOR if yank else ZIP_COLOR
	hud.draw_arc(center, 12.0, 0.0, TAU, 28, OUTLINE, 5.0, true)
	hud.draw_arc(center, 12.0, 0.0, TAU, 28, color.darkened(0.55) if web.cooldown > 0.0 else color, 2.2, true)
	if web.cooldown > 0.0:
		var fill := clampf(1.0 - web.cooldown / WebZipMode.COOLDOWN, 0.0, 1.0)
		hud.draw_arc(center, 12.0, -PI * 0.5, -PI * 0.5 + TAU * fill, 24, color, 2.2, true)
	hud.draw_circle(center, 2.4, color, true, -1.0, true)
	var label := "WEB YANK" if yank else "WEB ZIP"
	if not zipping and not yanking:
		label = "%s   %s" % [binding, label]
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15).x
	var at := center + Vector2(-width * 0.5, 35.0)
	hud.draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15, 6, OUTLINE)
	hud.draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15, color)
