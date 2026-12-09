class_name XpHud
extends Control
## The XP part of the HUD: a level and XP bar by the health bar, "+25 XP"
## pop-ups with their reasons, the combo streak, the level-up fanfare (a gold
## flash, a banner and a sound), and a button to spend power points while
## there are some (U does it too). Draws over GameHud, under the menus.

## The Spend points button, or U, was used: open the Powers page.
signal powers_requested

const GOLD := Color(1.0, 0.82, 0.3)
const POPUP_TIME := 1.8
const MAX_POPUPS := 5
const BANNER_TIME := 3.4
const FLASH_TIME := 0.6

var progress: HeroProgress
## For where the health bar is on touch screens.
var game_hud: GameHud

var _font: Font
var _popups: Array = []  # [text, seconds old]
var _banner_age := INF
var _banner_level := 1
var _spend: Button
var _pulse := 0.0


func _ready() -> void:
	name = "XpHud"
	process_mode = Node.PROCESS_MODE_ALWAYS  # (the Spend button hides while a menu pauses the game)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	progress.xp_awarded.connect(_on_xp_awarded)
	progress.leveled_up.connect(_on_leveled_up)
	_add_spend_button()


func _process(delta: float) -> void:
	_pulse += delta
	for popup: Array in _popups:
		popup[1] += delta
	_popups = _popups.filter(func(popup: Array) -> bool: return popup[1] < POPUP_TIME)
	_banner_age += delta
	var touch := game_hud != null and game_hud.touch_controls != null
	_spend.visible = progress.points() > 0 and not _menu_open()
	_spend.text = "SPEND %d POWER POINT%s%s" % [progress.points(), "" if progress.points() == 1 else "S",
		"" if touch else "  ·  U"]
	_spend.modulate = Color.WHITE.lerp(GOLD, 0.5 + 0.5 * sin(_pulse * 4.0))
	if touch:
		_spend.anchor_left = 0.0
		_spend.anchor_right = 0.0
		_spend.grow_horizontal = Control.GROW_DIRECTION_END
		var insets := game_hud.touch_controls.safe_insets
		_spend.offset_left = insets.x + 20.0
		_spend.offset_right = insets.x + 20.0
		_spend.offset_top = insets.y + 76.0
		_spend.offset_bottom = insets.y + 76.0
	queue_redraw()


func _draw() -> void:
	_draw_bar()
	_draw_combo()
	_draw_popups()
	_draw_fanfare()


func _draw_bar() -> void:
	var touch := game_hud != null and game_hud.touch_controls != null
	var bar := Rect2(24.0, size.y - 92.0, 260.0, 8.0)
	if touch:
		var insets := game_hud.touch_controls.safe_insets
		bar = Rect2(insets.x + 20.0, insets.y + 56.0, 180.0, 7.0)
	draw_rect(bar.grow(3.0), Color(0.0, 0.0, 0.0, 0.55))
	var step := progress.level_progress()
	var share := clampf(float(step.x) / maxf(step.y, 1.0), 0.0, 1.0)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), GOLD)
	var level_text := "LEVEL %d" % progress.level
	if touch:
		_text(Vector2(bar.end.x + 12.0, bar.end.y + 4.0), "LV %d" % progress.level, 14, GOLD)
		return
	_text(bar.position + Vector2(0.0, -8.0), level_text, 16, GOLD)
	var detail := "MAX LEVEL" if progress.level >= HeroProgress.MAX_LEVEL else "%d / %d XP" % [step.x, step.y]
	var width := _font.get_string_size(detail, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12).x
	_text(Vector2(bar.end.x - width, bar.position.y - 8.0), detail, 12, Color(1.0, 1.0, 1.0, 0.85))


## The streak, big in the middle under the crosshair while it lasts.
func _draw_combo() -> void:
	if progress.streak < 2:
		return
	var left := 1.0 - progress.streak_age / HeroProgress.COMBO_WINDOW
	var text := "COMBO x%d" % progress.streak
	var font_size := 30 + mini(progress.streak, 12)
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	var at := Vector2((size.x - width) * 0.5, size.y * 0.74)
	_text(at, text, font_size, Color.WHITE.lerp(Color(1.0, 0.45, 0.2), clampf(progress.streak / 12.0, 0.0, 1.0)))
	var bar := Rect2(size.x * 0.5 - 60.0, at.y + 10.0, 120.0, 5.0)
	draw_rect(bar.grow(2.0), Color(0.0, 0.0, 0.0, 0.5))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(left, 0.0, 1.0), bar.size.y)), GOLD)


## "+25 XP  Thug down" lines that drift up and fade, newest at the bottom.
func _draw_popups() -> void:
	var base := Vector2(size.x * 0.5, size.y * 0.62)
	for i in _popups.size():
		var popup: Array = _popups[i]
		var age: float = popup[1]
		var fade := clampf((POPUP_TIME - age) / 0.5, 0.0, 1.0)
		var pop := 1.0 + 0.35 * clampf(1.0 - age / 0.15, 0.0, 1.0)
		var width := _font.get_string_size(popup[0], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 22).x * pop
		var at := base + Vector2(-width * 0.5, -age * 22.0 - (_popups.size() - 1 - i) * 28.0)
		draw_set_transform(at, 0.0, Vector2(pop, pop))
		_text(Vector2.ZERO, popup[0], 22, Color(GOLD, fade), fade)
		draw_set_transform(Vector2.ZERO)


func _draw_fanfare() -> void:
	if _banner_age < FLASH_TIME:
		var flash := 1.0 - _banner_age / FLASH_TIME
		draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 0.85, 0.35, 0.22 * flash * flash))
	if _banner_age >= BANNER_TIME:
		return
	var fade := clampf((BANNER_TIME - _banner_age) / 0.6, 0.0, 1.0)
	var pop := lerpf(2.0, 1.0, clampf(_banner_age / 0.25, 0.0, 1.0))
	var title := "LEVEL UP!"
	var width := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 56).x
	var center := Vector2(size.x * 0.5, size.y * 0.27)
	draw_set_transform(center, 0.0, Vector2(pop, pop))
	_text(Vector2(-width * 0.5, 0.0), title, 56, Color(GOLD, fade), fade)
	draw_set_transform(Vector2.ZERO)
	var points := progress.points()
	var line := "You reached level %d" % _banner_level
	if points > 0:
		line += "  ·  %d power point%s to spend" % [points, "" if points == 1 else "s"]
	var line_width := _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 22).x
	_text(center + Vector2(-line_width * 0.5, 38.0), line, 22, Color(1.0, 1.0, 1.0, fade), fade)


func _on_xp_awarded(amount: int, reason: String) -> void:
	var text := "+%d XP" % amount if reason.is_empty() else "+%d XP  %s" % [amount, reason]
	_popups.append([text, 0.0])
	if _popups.size() > MAX_POPUPS:
		_popups.pop_front()


func _on_leveled_up(level: int) -> void:
	_banner_age = 0.0
	_banner_level = level
	GameAudio.play_ui(&"powerup")
	LevelUpBurst.play(progress.hero)


func _menu_open() -> bool:
	for node in get_parent().get_children():
		if node is OptionsPanel or node is CoopPanel:
			if node.visible:
				return true
	return false


## "SPEND n POWER POINTS · U": under the Options button at the top right (on
## touch screens, under the XP bar). Like that button, it takes no keyboard
## focus (Space would press it) and works as the mouse goes down.
func _add_spend_button() -> void:
	_spend = Button.new()
	_spend.name = "SpendButton"
	_spend.focus_mode = Control.FOCUS_NONE
	_spend.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_spend.mouse_filter = Control.MOUSE_FILTER_STOP
	_spend.add_theme_font_size_override("font_size", 14)
	for state: String in ["normal", "hover", "pressed"]:
		var box := StyleBoxFlat.new()
		box.bg_color = {"normal": Color(0.25, 0.18, 0.02, 0.8), "hover": Color(0.5, 0.36, 0.05, 0.9),
			"pressed": Color(1.0, 0.85, 0.3, 0.6)}[state]
		box.border_color = GOLD
		box.set_border_width_all(1)
		box.set_corner_radius_all(14)
		box.content_margin_left = 14.0
		box.content_margin_right = 14.0
		box.content_margin_top = 5.0
		box.content_margin_bottom = 5.0
		_spend.add_theme_stylebox_override(state, box)
	_spend.anchor_left = 1.0
	_spend.anchor_right = 1.0
	_spend.offset_left = -16.0
	_spend.offset_right = -16.0
	_spend.offset_top = 54.0
	_spend.offset_bottom = 54.0
	_spend.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_spend.pressed.connect(powers_requested.emit)
	_spend.visible = false
	add_child(_spend)


func _text(at: Vector2, text: String, font_size: int, color := Color.WHITE, outline := 1.0) -> void:
	draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, 4, Color(0.0, 0.0, 0.0, outline))
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
