extends Node
## Drives the real PlayerInput and game menus with keyboard events on a
## flat test floor. Run: godot --headless --path . res://tests/player_input_test.tscn

var _failed := 0
var _checks := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var fixture := "user://player_input_test_tiles_%d" % OS.get_process_id()
	var region_folder := fixture.path_join("nyc")
	var manifest_path := region_folder.path_join("manifest.json")
	DirAccess.make_dir_recursive_absolute(region_folder)
	var manifest := FileAccess.open(manifest_path, FileAccess.WRITE)
	manifest.store_string('{"levels":[]}')
	manifest.close()
	LaunchOptions.set_default("tiles", ProjectSettings.globalize_path(fixture))
	LaunchOptions.set_default("solo", "1")

	var game: Game = preload("res://scenes/world.tscn").instantiate()
	var floor_body := StaticBody3D.new()
	floor_body.position.y = 14.0
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(floor_shape)
	game.add_child(floor_body)
	add_child(game)
	game.hero.frozen = false
	for tick in 30:
		await get_tree().physics_frame
	var hero := game.hero
	var input := hero.input
	_check(hero.is_on_floor(), "hero starts on the test floor")

	await _key(KEY_SHIFT, true, true)
	_check(input.sprint_held, "Hold sprint is active with Shift down")
	await _key(KEY_SHIFT, false)
	_check(not input.sprint_held, "Hold sprint ends on release")

	await _key(KEY_SHIFT, true, true)
	await _tap(KEY_O, true)
	_check(game._options.visible and not game.player_input.enabled, "Shift+O opens Options")
	InputBindings.set_toggle(&"sprint", true)
	await _tap(KEY_O, true)
	_check(not game._options.visible and game.player_input.enabled, "Shift+O closes Options")
	await _key(KEY_SHIFT, false)
	await _tap(KEY_SHIFT)
	_check(input.sprint_held, "Toggle sprint stays on after Shift is released")
	await _tap(KEY_SHIFT)
	_check(not input.sprint_held, "a second Shift press ends Toggle sprint")
	await _tap(KEY_SHIFT)
	await _key(KEY_W, true)
	_check(input.stick.y < 0.0, "W reaches movement during gameplay")
	await _tap(KEY_M, true)
	_check(game.coop_panel.visible and not game.player_input.enabled, "Shift+M opens Co-op")
	await _key(KEY_J, true)
	_check(Input.is_action_pressed(&"move_forward") and Input.is_action_pressed(&"attack")
		and input.stick == Vector2.ZERO and not input.attack_held, "the open menu blocks W and J")
	await _key(KEY_W, false)
	await _key(KEY_J, false)
	await _tap(KEY_M, true)
	_check(not game.coop_panel.visible and not input.sprint_held, "Co-op closes and sprint is no longer latched")

	var old_phase := game.time_of_day.phase_name()
	await _tap(KEY_T, true)
	await get_tree().create_timer(game.time_of_day.transition_seconds).timeout
	_check(game.time_of_day.phase_name() != old_phase, "Shift+T changes the time of day")
	var was_muted := GameAudio.is_muted()
	await _tap(KEY_N, true)
	_check(GameAudio.is_muted() != was_muted, "Shift+N toggles mute")

	InputBindings.set_toggle(&"fly_toggle", false)
	await _key(KEY_F, true)
	_check(hero.mode.name == &"Flight", "Hold flight starts with F down")
	await _key(KEY_F, false)
	_check(hero.mode.name == &"OnFoot", "Hold flight ends on release")
	InputBindings.set_toggle(&"fly_toggle", true)
	await _tap(KEY_F)
	_check(hero.mode.name == &"Flight", "Toggle flight stays on after F is released")
	await _tap(KEY_F)
	_check(hero.mode.name == &"OnFoot", "a second F press ends Toggle flight")

	await _key(KEY_J, true)
	_check(input.attack_held, "J sets attack_held")
	await _key(KEY_J, false)
	_check(not input.attack_held, "releasing J clears attack_held")
	await get_tree().create_timer(0.8).timeout
	InputBindings.set_toggle(&"jump", true)
	await _tap(KEY_SPACE)
	_check(input.jump_held and (hero.get_mode(&"OnFoot") as OnFootMode).charging, "Toggle jump charges after Space is released")
	await _tap(KEY_SPACE)
	_check(not input.jump_held and hero.velocity.y > 0.0, "a second Space press releases the jump")

	DirAccess.remove_absolute(manifest_path)
	DirAccess.remove_absolute(region_folder)
	DirAccess.remove_absolute(fixture)
	print("[player input] %d/%d checks passed" % [_checks - _failed, _checks])
	get_tree().quit(0 if _failed == 0 else 1)


func _tap(code: Key, shift := false) -> void:
	await _key(code, true, shift)
	await _key(code, false, shift)


func _key(code: Key, down: bool, shift := false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	event.shift_pressed = shift or (code == KEY_SHIFT and down)
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().physics_frame
	await get_tree().physics_frame


func _check(ok: bool, description: String) -> void:
	_checks += 1
	if not ok:
		_failed += 1
		push_error("[player input] " + description)
