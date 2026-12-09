class_name HeroPowersPage
extends VBoxContainer
## The options menu's Powers page: level, XP bar, and the four powers with
## their upgrade pips and + buttons (one power point each; Reset takes them
## all back). Works on HeroProgress.local, so it stays in step with the HUD.

const GOLD := Color(1.0, 0.82, 0.3)
const NOTE_COLOR := Color(1.0, 1.0, 1.0, 0.55)

var _touch := false
var _level: Label
var _points: Label
var _bar: ProgressBar
var _bar_text: Label
var _rows := {}  # track id -> {pips, effect, button}


static func create(touch: bool) -> HeroPowersPage:
	var page := HeroPowersPage.new()
	page._touch = touch
	return page


func _ready() -> void:
	name = "PowersPage"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8 if _touch else 10)
	var intro := Label.new()
	intro.text = "YOUR POWERS  /  Take down thugs, chain combos and pull off stunts to earn XP."
	intro.add_theme_color_override("font_color", Color("f1cf91"))
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(intro)

	var header := HBoxContainer.new()
	add_child(header)
	_level = Label.new()
	_level.name = "LevelLabel"
	_level.add_theme_font_size_override("font_size", 24)
	_level.add_theme_color_override("font_color", GOLD)
	_level.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_level)
	_points = Label.new()
	_points.name = "PointsLabel"
	_points.add_theme_font_size_override("font_size", 18)
	header.add_child(_points)

	_bar = ProgressBar.new()
	_bar.name = "XpBar"
	_bar.show_percentage = false
	_bar.custom_minimum_size.y = 16.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = GOLD
	fill.set_corner_radius_all(4)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.0, 0.0, 0.0, 0.5)
	back.set_corner_radius_all(4)
	_bar.add_theme_stylebox_override("fill", fill)
	_bar.add_theme_stylebox_override("background", back)
	add_child(_bar)
	_bar_text = Label.new()
	_bar_text.add_theme_font_size_override("font_size", 13)
	_bar_text.modulate = NOTE_COLOR * 1.6
	add_child(_bar_text)

	for track: Dictionary in HeroProgress.TRACKS:
		_add_row(track)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	add_child(actions)
	var reset := Button.new()
	reset.name = "ResetButton"
	reset.text = "Reset upgrades"
	reset.custom_minimum_size.y = 44.0 if _touch else 32.0
	reset.tooltip_text = "Take every point back to spend again (free)"
	reset.pressed.connect(func() -> void:
		if HeroProgress.local:
			HeroProgress.local.reset_upgrades())
	actions.add_child(reset)
	var earn := Label.new()
	earn.text = "Thug down +%d  ·  combos of 3, 5, 8, 12+ pay bonuses  ·  air time over %d s  ·  flying fast between buildings" \
		% [HeroProgress.THUG_XP, int(HeroProgress.AIR_MIN)]
	earn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	earn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	earn.add_theme_font_size_override("font_size", 12)
	earn.add_theme_color_override("font_color", NOTE_COLOR)
	actions.add_child(earn)
	var note := Label.new()
	note.text = "Saved automatically on this device. Your level shows on your name tag in co-op."
	note.add_theme_font_size_override("font_size", 12)
	note.add_theme_color_override("font_color", NOTE_COLOR)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(note)

	visibility_changed.connect(_refresh)
	if HeroProgress.local:
		HeroProgress.local.changed.connect(_refresh)
	_refresh()


func _add_row(track: Dictionary) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	add_child(box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	var title := Label.new()
	title.text = track.name
	title.custom_minimum_size.x = 120.0 if _touch else 150.0
	row.add_child(title)
	var pips := HBoxContainer.new()
	pips.add_theme_constant_override("separation", 4)
	pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for i in HeroProgress.MAX_UPGRADE:
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(22.0, 12.0)
		pips.add_child(pip)
	row.add_child(pips)
	var effect := Label.new()
	effect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	effect.add_theme_font_size_override("font_size", 14)
	effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(effect)
	var button := Button.new()
	button.name = String(track.id).capitalize() + "Upgrade"
	button.text = "+"
	button.custom_minimum_size = Vector2(52.0, 44.0 if _touch else 32.0)
	button.pressed.connect(func() -> void:
		if HeroProgress.local:
			HeroProgress.local.upgrade(track.id))
	row.add_child(button)
	var blurb := Label.new()
	blurb.text = track.blurb
	blurb.add_theme_font_size_override("font_size", 12)
	blurb.add_theme_color_override("font_color", NOTE_COLOR)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(blurb)
	_rows[track.id] = {pips = pips, effect = effect, button = button}


func _refresh() -> void:
	var progress := HeroProgress.local
	if progress == null:
		return
	_level.text = "LEVEL %d" % progress.level
	var points := progress.points()
	_points.text = "%d power point%s to spend" % [points, "" if points == 1 else "s"] if points > 0 else "No points to spend"
	_points.add_theme_color_override("font_color", GOLD if points > 0 else NOTE_COLOR)
	var step := progress.level_progress()
	_bar.max_value = maxf(step.y, 1.0)
	_bar.value = step.x
	_bar_text.text = "Top level reached" if progress.level >= HeroProgress.MAX_LEVEL \
		else "%d / %d XP to level %d" % [step.x, step.y, progress.level + 1]
	for track: Dictionary in HeroProgress.TRACKS:
		var upgrades := progress.upgrade_level(track.id)
		var row: Dictionary = _rows[track.id]
		(row.effect as Label).text = HeroProgress.describe(track.id, upgrades)
		(row.button as Button).disabled = points <= 0 or upgrades >= HeroProgress.MAX_UPGRADE
		(row.button as Button).text = "MAX" if upgrades >= HeroProgress.MAX_UPGRADE else "+"
		var pips := row.pips as HBoxContainer
		for i in pips.get_child_count():
			var style := StyleBoxFlat.new()
			style.bg_color = GOLD if i < upgrades else Color(1.0, 1.0, 1.0, 0.14)
			style.set_corner_radius_all(3)
			(pips.get_child(i) as Panel).add_theme_stylebox_override("panel", style)
