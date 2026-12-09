extends Node
## Headless check of hero XP and power upgrades: the level curve, awarding XP
## (the award_xp API), what each upgrade does to the hero's powers, spending
## and resetting points, saving and reading back progress (and distrusting a
## damaged save), XP for a thug taken down and for combos, air-time and
## canyon stunts, the Powers page, and the level that goes to co-op players.
## Run: godot --headless --path . res://tests/hero_xp_test.tscn -- --tiles_url=http://localhost:8060/tiles/
## (the last part only where the tiles aren't built under data/tiles).

const AVENUE := Vector3(0.485, 0.0, -0.875)
## Start of a long stretch of 6th Avenue with nothing in the way (world meters).
const OPEN_AVENUE := Vector3(420.0, 3.0, -220.0)
const THUG_SCENE := preload("res://scenes/npc/thug.tscn")
const SAVE_FILE := "user://hero_xp_test.cfg"

var _world: Node
var _hero: Hero
var _city: CityStreamer
var _progress: HeroProgress
var _steps: Array[Dictionary] = []
var _index := -1
var _time := 0.0
var _failed := 0
var _checks := 0
var _awards: Array = []  # [amount, reason] each
var _levels: Array[int] = []
var _walls: Array[StaticBody3D] = []


func _ready() -> void:
	_world = load("res://scenes/world.tscn").instantiate()
	add_child(_world)
	_world.get_node("PlayerInput").process_mode = Node.PROCESS_MODE_DISABLED
	_world.get_node("Crowd").process_mode = Node.PROCESS_MODE_DISABLED
	_world.get_node("Encounters").process_mode = Node.PROCESS_MODE_DISABLED
	_hero = _world.get_node("Hero")
	_city = _world.get_node("City")
	process_physics_priority = -20
	_steps = [
		_step("wait for the city to load", 60.0, Callable(), func() -> bool:
			return not _hero.frozen and _city.pending_count() == 0),
		_step("the curve and the API", 0.05, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_check_basics()),
		_step("upgrades change the powers", 0.05, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_check_upgrades()),
		_step("the Powers page", 0.1, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_check_page()),
		_step("a thug taken down pays, and a streak pays more", 6.0, func(i: HeroInput, t: float) -> void:
			if t == 0.0:
				_awards.clear()
				_progress.reset_upgrades()
				_teleport(OPEN_AVENUE)
				_spawn_gang(OPEN_AVENUE + AVENUE * 3.0, 4)
			i.aim = AVENUE
			i.attack_held = fmod(t, 0.3) < 0.12,
			func() -> bool: return _time > 2.0 and _count("Thug down") >= 4),
		_step("check the fight's XP", 0.05, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_check_fight()),
		_step("long air time pays on landing", 12.0, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_awards.clear()
				_teleport(OPEN_AVENUE + AVENUE * 100.0)
				_hero.global_position.y += 150.0,
			func() -> bool: return _time > 1.0 and _hero.is_on_floor() and _count("Air time") > 0),
		_step("check the air time", 0.05, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_check("air time over %d s earned XP (%s)" % [HeroProgress.AIR_MIN, _awards], _count("Air time") == 1)),
		_step("a short hop pays nothing", 3.0, func(i: HeroInput, t: float) -> void:
			if t == 0.0:
				_awards.clear()
			i.jump_held = t < 0.1),
		_step("check the hop", 0.05, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_check("a tap jump earned nothing", _awards.is_empty())),
		_step("fast between two walls pays once", 1.5, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_awards.clear()
			_hold_in_canyon(8.0, 8.0)),
		_step("check the canyon", 0.05, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_check("fast between walls earned XP once (%s)" % [_awards], _count("Between the buildings") == 1)),
		_step("a wall on one side only pays nothing", 1.0, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_clear_walls()
				_awards.clear()
				_progress._canyon_cooldown = 0.0
			_hold_in_canyon(8.0, INF)),
		_step("check the open side", 0.05, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_check("a wall on one side only earned nothing", _awards.is_empty())
				_clear_walls()),
		_step("walls too far apart pay nothing", 1.0, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_awards.clear()
				_progress._canyon_cooldown = 0.0
			_hold_in_canyon(20.0, 20.0)),
		_step("check the wide gap", 0.05, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_check("walls 40 m apart earned nothing", _awards.is_empty())
				_clear_walls()),
		_step("walking pace between walls pays nothing", 1.0, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_awards.clear()
				_progress._canyon_cooldown = 0.0
			_hold_in_canyon(8.0, 8.0, 10.0)),
		_step("check the slow pass", 0.05, func(_i: HeroInput, t: float) -> void:
			if t == 0.0:
				_check("passing slowly earned nothing", _awards.is_empty())
				_clear_walls()
				_check_sync_and_saving()),
	]


func _physics_process(delta: float) -> void:
	if _index < 0:
		_index = 0
	var step := _steps[_index]
	_hero.input.clear()
	if step.apply.is_valid():
		step.apply.call(_hero.input, _time)
	_time += delta
	var finished: bool = _time >= step.seconds or (step.until.is_valid() and step.until.call())
	if not finished:
		return
	_index += 1
	_time = 0.0
	if _index >= _steps.size():
		DirAccess.remove_absolute(SAVE_FILE)
		print("%d checks, %d failed" % [_checks, _failed])
		get_tree().quit(1 if _failed > 0 else 0)


func _check_basics() -> void:
	_progress = _hero.progress
	_check("Game gives our hero its progress", _progress != null and HeroProgress.local == _progress)
	_check("it starts at level 1 with no XP or points", _progress.level == 1 and _progress.xp == 0 and _progress.points() == 0)
	_progress.xp_awarded.connect(_on_award)
	_progress.leveled_up.connect(func(level: int) -> void: _levels.append(level))
	var rising := true
	for level in range(2, HeroProgress.MAX_LEVEL + 1):
		rising = rising and HeroProgress.xp_to_reach(level) > HeroProgress.xp_to_reach(level - 1)
		rising = rising and HeroProgress.level_for(HeroProgress.xp_to_reach(level)) == level \
			and HeroProgress.level_for(HeroProgress.xp_to_reach(level) - 1) == level - 1
	_check("each level needs more XP than the one before, and level_for inverts it", rising)
	_check("level 2 takes 120 XP", HeroProgress.xp_to_reach(2) == 120)
	_hero.award_xp(100, "test")
	_check("Hero.award_xp adds XP and shows its reason", _progress.xp == 100 and _awards == [[100, "test"]] and _progress.level == 1)
	_hero.award_xp(0, "nothing")
	_hero.award_xp(-5, "nothing")
	_check("zero and negative awards are ignored", _progress.xp == 100 and _awards.size() == 1)
	_hero.award_xp(20, "test")
	_check("reaching 120 XP is level 2, with a point", _progress.level == 2 and _progress.points() == 1 and _levels == [2] and _hero.level == 2)
	_progress.award_xp(HeroProgress.xp_to_reach(6) - _progress.xp, "jump levels")
	_check("a big award passes several levels, each announced once", _progress.level == 6 and _levels == [2, 3, 4, 5, 6] and _progress.points() == 5)
	var step := _progress.level_progress()
	_check("the bar is empty at the start of a level", step.x == 0 and step.y == HeroProgress.xp_to_reach(7) - HeroProgress.xp_to_reach(6))
	_progress.award_xp(10000000, "cap")
	_check("the level stops at the top, with a full bar", _progress.level == HeroProgress.MAX_LEVEL and _progress.level_progress().x == _progress.level_progress().y)
	_check("a point for every level after the first", _progress.points() == HeroProgress.MAX_LEVEL - 1)
	_progress.reset_upgrades()


func _check_upgrades() -> void:
	var flight := _hero.get_mode(&"Flight") as FlightMode
	var on_foot := _hero.get_mode(&"OnFoot") as OnFootMode
	var melee := _hero.get_mode(&"Melee") as MeleeMode
	var swing := _hero.get_mode(&"Swing") as SwingMode
	_check("no upgrades leave the powers as they were",
		is_equal_approx(flight.cruise_speed, 33.0) and is_equal_approx(on_foot.super_jump_max_speed, 80.0)
		and is_equal_approx(melee.damage_scale, 1.0) and is_equal_approx(swing.max_web_length, 120.0))
	_check("upgrade() spends a point and says so", _progress.upgrade(&"flight") and _progress.upgrade_level(&"flight") == 1)
	_check("one flight upgrade: +8% speed", is_equal_approx(flight.cruise_speed, 33.0 * 1.08) and is_equal_approx(flight.boost_speed, 150.0 * 1.08))
	_progress.upgrade(&"jump")
	_check("a jump upgrade: +7% jump power, a faster charge",
		is_equal_approx(on_foot.super_jump_max_speed, 80.0 * 1.07) and is_equal_approx(on_foot.charge_time, 0.9))
	_progress.upgrade(&"punch")
	_progress.upgrade(&"punch")
	_check("two punch upgrades: +50% damage, so a 50-damage jab does 75", is_equal_approx(melee.damage_scale, 1.5) and is_equal_approx(melee.push_scale, 1.2))
	_progress.upgrade(&"swing")
	_check("a swing upgrade: a 12% longer web", is_equal_approx(swing.max_web_length, 120.0 * 1.12))
	_check("unknown powers can't be bought", not _progress.upgrade(&"telepathy"))
	for i in 10:
		_progress.upgrade(&"flight")
	_check("a power stops at %d upgrades" % HeroProgress.MAX_UPGRADE, _progress.upgrade_level(&"flight") == HeroProgress.MAX_UPGRADE)
	_check("points spent are gone", _progress.points() == HeroProgress.MAX_LEVEL - 1 - HeroProgress.MAX_UPGRADE - 4)
	_progress.reset_upgrades()
	_check("reset gives every point back and the powers as before",
		_progress.points() == HeroProgress.MAX_LEVEL - 1 and is_equal_approx(flight.cruise_speed, 33.0) and is_equal_approx(melee.damage_scale, 1.0))
	# Back to level 2 with one point, for the page.
	_progress.xp = 0
	_progress.level = 1
	_progress.award_xp(120, "back to level 2")
	_check("with no points left, upgrade() fails", _progress.upgrade(&"flight") and not _progress.upgrade(&"jump"))
	_progress.reset_upgrades()


func _check_page() -> void:
	var page := HeroPowersPage.create(false)
	add_child(page)
	var button := page.find_child("FlightUpgrade", true, false) as Button
	_check("the Powers page shows the level", (page.find_child("LevelLabel", true, false) as Label).text == "LEVEL 2")
	_check("with a point, the + buttons work", button != null and not button.disabled)
	button.pressed.emit()
	_check("pressing + upgrades the power", _progress.upgrade_level(&"flight") == 1)
	_check("and with none left, the buttons are off", button.disabled and (page.find_child("JumpUpgrade", true, false) as Button).disabled)
	(page.find_child("ResetButton", true, false) as Button).pressed.emit()
	_check("Reset gives the point back", _progress.points() == 1 and not button.disabled)
	var options := OptionsPanel.new()
	add_child(options)
	_check("the options menu has a Powers page after Hero", OptionsPanel.PAGE_NAMES.find("Powers") == OptionsPanel.PAGE_NAMES.find("Hero") + 1)
	options.toggle_page("Powers")
	_check("toggle_page opens the menu on it, and closes it again", options.visible)
	options.toggle_page("Powers")
	_check("(closed)", not options.visible)
	options.queue_free()
	page.queue_free()


func _check_fight() -> void:
	_check("every thug taken down paid %d XP (%s)" % [HeroProgress.THUG_XP, _awards], _count("Thug down") >= 4)
	_check("hitting several thugs in a row made a combo bonus (%s)" % [_awards], _count("-hit combo") >= 1)
	_check("the streak counts hits", _progress.streak >= 3)
	# Thugs we never touched don't pay.
	var before := _progress.xp
	var stranger: Thug = THUG_SCENE.instantiate()
	add_child(stranger)
	stranger.setup(_hero, 0, 0.0)
	stranger.go_down(Vector3.UP)
	_check("a thug that goes down without our hit pays nothing", _progress.xp == before)


func _check_sync_and_saving() -> void:
	var players := _world.get_node("Players") as PlayerSync
	_hero.level = 7
	var state := players._encode(_hero)
	_check("our level goes out with the hero's state", state.size() == PlayerSync.STATE_SIZE and state[PlayerSync.STATE_SIZE - 1] == 7)
	_progress.award_xp(5, "")
	_hero.level = _progress.level

	Settings.use_file(SAVE_FILE)
	_progress.xp = 0
	_progress.level = 1
	_progress.award_xp(HeroProgress.xp_to_reach(5) + 7, "save")  # level 5, 4 points
	_progress.reset_upgrades()
	_progress.upgrade(&"punch")
	_progress.upgrade(&"swing")
	_progress.upgrade(&"swing")
	# A second HeroProgress reads the modes' numbers as its starting values, so
	# take the first one's upgrades off the hero (keeping the save) first.
	var saved: Variant = Settings.get_value(HeroProgress.SETTINGS_KEY)
	_progress.reset_upgrades()
	Settings.set_value(HeroProgress.SETTINGS_KEY, saved)
	var again := HeroProgress.new()
	again.hero = _hero
	add_child(again)
	_check("progress read back from Settings: XP, level and upgrades",
		again.xp == _progress.xp and again.level == 5 and again.upgrade_level(&"punch") == 1 and again.upgrade_level(&"swing") == 2 and again.points() == 1)
	_check("and its upgrades are applied again", is_equal_approx((_hero.get_mode(&"Swing") as SwingMode).max_web_length, 120.0 * 1.24))
	again.free()
	Settings.set_value(HeroProgress.SETTINGS_KEY, {"v": 1, "xp": "lots", "up": {"flight": 99, "telepathy": 3}})
	var broken := HeroProgress.new()
	broken.hero = _hero
	add_child(broken)
	_check("a damaged save is distrusted: no XP, no upgrades beyond the points",
		broken.xp == 0 and broken.level == 1 and broken.upgrade_level(&"flight") == 0 and broken.points() == 0)
	broken.free()
	Settings.set_value(HeroProgress.SETTINGS_KEY, "garbage")
	var garbled := HeroProgress.new()
	garbled.hero = _hero
	add_child(garbled)
	_check("a save of the wrong type starts over", garbled.xp == 0 and garbled.level == 1)
	garbled.free()


## Walls (world layer, so the probe sees them) `left` and `right` meters either
## side of the hero's spot high above the street (none for INF); the hero is held
## there each tick, moving at `speed` along the avenue.
func _hold_in_canyon(left: float, right: float, speed := 40.0) -> void:
	var spot := OPEN_AVENUE + Vector3(0.0, 300.0, 0.0)
	if _walls.is_empty():
		for offset in [-left, right]:
			if is_finite(offset):
				var wall := StaticBody3D.new()
				var shape := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = Vector3(2.0, 200.0, 400.0)
				shape.shape = box
				wall.add_child(shape)
				wall.collision_layer = Hero.WORLD_LAYER
				_world.add_child(wall)
				wall.global_position = WorldOrigin.to_local(spot + Vector3(offset + signf(offset), 0.0, 0.0))
				_walls.append(wall)
	_hero.global_position = WorldOrigin.to_local(spot)
	_hero.velocity = Vector3(0.0, 0.0, -speed)


func _clear_walls() -> void:
	for wall in _walls:
		wall.free()
	_walls.clear()


func _on_award(amount: int, reason: String) -> void:
	_awards.append([amount, reason])


func _count(reason_part: String) -> int:
	return _awards.filter(func(award: Array) -> bool: return (award[1] as String).contains(reason_part)).size()


func _check(what: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failed += 1
	print("%s  %s" % ["ok     " if ok else "FAILED ", what])


func _spawn_gang(world_center: Vector3, count: int) -> void:
	for k in count:
		var thug: Thug = THUG_SCENE.instantiate()
		add_child(thug)
		var spot := world_center + Vector3(AVENUE.z, 0.0, -AVENUE.x) * (k - (count - 1) * 0.5) * 1.6
		spot.y = _hero.world_position().y
		var ground := _city.ground_height_at(spot, 6.0)
		if not is_nan(ground):
			spot.y = ground
		thug.global_position = WorldOrigin.to_local(spot) + Vector3.UP * 0.2
		thug.setup(_hero, k, TAU * k / count)


func _teleport(world_position: Vector3) -> void:
	var ground := _city.ground_height_at(world_position)
	if not is_nan(ground):
		world_position.y = ground + 0.05
	_hero.global_position = WorldOrigin.to_local(world_position)
	_hero.velocity = Vector3.ZERO


func _step(step_name: String, seconds: float, apply := Callable(), until := Callable()) -> Dictionary:
	return {name = step_name, seconds = seconds, apply = apply, until = until}
