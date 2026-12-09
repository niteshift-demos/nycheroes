extends Node
## Headless check of the name prompt over the loading screen (what a phone
## shows on its first visit), at a computer's size, a phone on its side
## (844x390) and a phone upright (390x844):
## - The prompt's box stays on the screen and off the loading screen's title,
##   bar and status (those move into the left half beside it on the short
##   wide screen); the prompt doesn't dim the loading screen, but does dim
##   the game once that's gone.
## - Every piece of loading text is 4.5:1 (WCAG AA) or better on its
##   background, and the prompt's note on the panel.
## - Play with an empty box takes the name shown in it (the made-up one the
##   first time, the old one when changing it) and keeps it as the setting.
## - Tab stays among the prompt's box and buttons; Cancel brings back the
##   focus that was there, and keeps the old name.
## - A click or tap on the loading screen shows the next tip.
## Uses a settings file of its own, not the player's.
## Run: godot --headless --path . res://tests/name_prompt_test.tscn

const SETTINGS_FILE := "user://name_prompt_test_settings.cfg"
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(844, 390), Vector2i(390, 844)]

var _checks: Array[String] = []
var _failed := 0


func _ready() -> void:
	_run()


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.use_file(SETTINGS_FILE)
	for size in SIZES:
		await _check_layout(size)
	_check_contrast()
	await _check_names()
	await _check_focus_and_tips()
	_finish()


## A screen of this size: a loading screen with a prompt over it, as Game builds them.
func _screen(size: Vector2i) -> Array:
	var viewport := SubViewport.new()
	viewport.size = size
	viewport.gui_embed_subwindows = true
	add_child(viewport)
	var hud := Control.new()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(hud)
	var loading := LoadingScreen.new()
	loading.name = "LoadingScreen"
	loading.city = CityStreamer.new()
	loading.hero = Hero.new()
	hud.add_child(loading)
	var prompt := NamePrompt.new()
	prompt.name = "NamePrompt"
	hud.add_child(prompt)
	return [viewport, loading, prompt]


func _settle() -> void:
	for i in 3:
		await get_tree().process_frame


func _check_layout(size: Vector2i) -> void:
	Settings.set_value("player_name", "")
	var screen := await _screen(size)
	var viewport: SubViewport = screen[0]
	var loading: LoadingScreen = screen[1]
	var prompt: NamePrompt = screen[2]
	await _settle()
	prompt.open()
	await _settle()
	var label := "%dx%d" % [size.x, size.y]
	var panel: Rect2 = prompt._panel.get_global_rect()
	var window := Rect2(Vector2.ZERO, Vector2(size))
	_check(window.encloses(panel), "%s: the prompt's box %s is on the screen" % [label, panel])
	for part: Control in [loading._title, loading._bar, loading._status]:
		var rect := part.get_global_rect()
		_check(window.encloses(rect), "%s: loading %s is on the screen %s" % [label, part.get_class(), rect])
		_check(not rect.intersects(panel), "%s: loading %s %s is clear of the prompt's box" % [label, part.get_class(), rect])
	_check(not prompt.dims_game(), "%s: no dimming over the loading screen" % label)
	_check(prompt.is_compact() == (size.y < 480), "%s: compact layout only on a short wide screen" % label)
	loading.queue_free()
	await _settle()
	_check(prompt.dims_game(), "%s: the game is dimmed once the loading screen has gone" % label)
	viewport.queue_free()


func _check_contrast() -> void:
	var loading := LoadingScreen.new()
	loading.city = CityStreamer.new()
	loading.hero = Hero.new()
	add_child(loading)
	for part: Array in [["status", loading._status], ["tip", loading._tip]]:
		var control: Label = part[1]
		var ratio := _contrast(control.get_theme_color("font_color"), LoadingScreen.BACKGROUND)
		_check(ratio >= 4.5, "loading %s text is %.1f:1 on the background" % [part[0], ratio])
	loading.queue_free()
	var prompt := NamePrompt.new()
	add_child(prompt)
	var note: Label = prompt._note
	var panel_color := Color(0.08, 0.09, 0.12)
	_check(_contrast(note.get_theme_color("font_color"), panel_color) >= 4.5,
		"the prompt's note is %.1f:1 on its panel" % _contrast(note.get_theme_color("font_color"), panel_color))
	prompt.queue_free()


func _check_names() -> void:
	Settings.set_value("player_name", "")
	var screen := await _screen(Vector2i(844, 390))
	var prompt: NamePrompt = screen[2]
	await _settle()
	prompt.open()
	var suggested := prompt._edit.placeholder_text
	_check(not suggested.is_empty() and prompt._edit.text == suggested, "the first time, a made-up name is filled in (%s)" % suggested)
	prompt._edit.text = ""
	prompt._play.pressed.emit()
	_check(Settings.get_value("player_name", "") == suggested, "Play with an empty box takes the name shown in it")
	_check(not prompt.visible, "Play closes the prompt")
	prompt.open()
	_check(prompt._edit.text == suggested and prompt._cancel.visible, "changing it starts from the kept name, with Cancel")
	prompt._edit.text = ""
	prompt._play.pressed.emit()
	_check(Settings.get_value("player_name", "") == suggested, "Save with an empty box keeps the old name")
	prompt.open()
	prompt._edit.text = "  Nova  7 "
	prompt._edit.text_submitted.emit(prompt._edit.text)
	_check(Settings.get_value("player_name", "") == "Nova 7", "Enter in the box saves the cleaned name")
	screen[0].queue_free()


func _check_focus_and_tips() -> void:
	Settings.set_value("player_name", "Tester")
	var screen := await _screen(Vector2i(1280, 720))
	var loading: LoadingScreen = screen[1]
	var prompt: NamePrompt = screen[2]
	var button := Button.new()
	screen[0].add_child(button)
	await _settle()
	button.grab_focus()
	prompt.open()
	await _settle()
	var ring: Array[Control] = [prompt._edit, prompt._cancel, prompt._play]
	var stays := true
	for i in ring.size():
		stays = stays and ring[i].get_node(ring[i].focus_next) == ring[(i + 1) % ring.size()] \
			and ring[i].get_node(ring[i].focus_previous) == ring[(i + ring.size() - 1) % ring.size()]
	_check(stays, "Tab goes round the box and buttons")
	var tip := loading._tip_index
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	loading._on_gui_input(click)
	_check(loading._tip_index == tip + 1, "a click on the loading screen shows the next tip")
	prompt._cancel.pressed.emit()
	_check(not prompt.visible and Settings.get_value("player_name", "") == "Tester", "Cancel closes it and keeps the name")
	_check(screen[0].gui_get_focus_owner() == button, "Cancel gives the focus back")
	screen[0].queue_free()


## WCAG's contrast ratio of a (possibly see-through) color over a solid background.
func _contrast(color: Color, background: Color) -> float:
	var shown := background.lerp(Color(color, 1.0), color.a)
	var a := _luminance(shown)
	var b := _luminance(background)
	return (maxf(a, b) + 0.05) / (minf(a, b) + 0.05)


func _luminance(color: Color) -> float:
	var linear := color.srgb_to_linear()
	return 0.2126 * linear.r + 0.7152 * linear.g + 0.0722 * linear.b


func _check(ok: bool, what: String) -> void:
	_checks.append(("ok      " if ok else "FAILED  ") + what)
	if not ok:
		_failed += 1


func _finish() -> void:
	print("\n".join(_checks))
	print("%d checks, %d failed" % [_checks.size(), _failed])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	get_tree().quit(1 if _failed else 0)
