class_name HeroProgress
extends Node
## Hero XP and power upgrades (a child of our own Hero; see `attach`).
##
## XP comes from taking thugs down, combo streaks (thugs hit in quick
## succession) and stunts: long air time, and flying or swinging fast through
## a narrow canyon between buildings. Each level gives one power point, spent
## on the Powers page of the options menu (HeroPowersPage, U) to upgrade four
## existing powers: flight speed, super jump, punch power and web length.
## Progress is kept in Settings ("hero_progress") and saved a moment after it
## changes, so a busy fight doesn't write the file every punch.
##
## Other mechanics reward the player with `Hero.award_xp(amount, reason)` (or
## `award_xp` here): the amount shows as a "+25 XP" pop-up with the reason.
##
## Upgrades are applied by scaling the modes' own numbers (from the values they
## had at the start), so nothing else changes how it reads them. Co-op: only
## `Hero.level` is sent to the others (PlayerSync), who show it on our name tag
## and play the level-up burst; the upgrades' effects (speed, jump, web) are
## just movement they see anyway, and punch damage goes with the hits.

## XP was awarded (amount > 0) for a reason such as "Thug down".
signal xp_awarded(amount: int, reason: String)
## Reached a new level (once per level, when several come at once).
signal leveled_up(level: int)
## XP, level, points or upgrades changed.
signal changed

const SETTINGS_KEY := "hero_progress"
const MAX_LEVEL := 25
## Each power can be upgraded this many times.
const MAX_UPGRADE := 5
## The upgradable powers: `per` is the bonus each upgrade gives (0.08 = +8%).
const TRACKS := [
	{id = &"flight", name = "Flight speed", per = 0.08, blurb = "Cruise and boost faster through the air."},
	{id = &"jump", name = "Super jump", per = 0.07, blurb = "Jump higher and farther, and charge quicker."},
	{id = &"punch", name = "Punch power", per = 0.25, blurb = "Hit harder and send thugs flying farther. Two upgrades make a jab drop a thug."},
	{id = &"swing", name = "Web swing", per = 0.12, blurb = "A longer web reaches taller buildings, and swings run faster."},
]

const THUG_XP := 25
## A thug hit by us this recently (s) that goes down is ours.
const CREDIT_TIME := 4.0
## Thugs hit within this many seconds of each other make a streak.
const COMBO_WINDOW := 2.5
## Bonus XP when a streak reaches this many hits; past the last, every
## COMBO_REPEAT hits.
const COMBO_BONUSES := {3: 15, 5: 25, 8: 40, 12: 60}
const COMBO_REPEAT := 4
## Time in the air (s) that makes a stunt, and its XP: base plus per extra second, at most MAX.
const AIR_MIN := 2.0
const AIR_XP := 10
const AIR_XP_PER_SECOND := 8
const AIR_XP_MAX := 60
## Flying or swinging at least this fast (m/s) between two walls...
const NEAR_MISS_SPEED := 28.0
## ...that are at most this far apart (m), the nearer one at most NEAR_MISS_CLOSE away...
const NEAR_MISS_WIDTH := 26.0
const NEAR_MISS_CLOSE := 10.0
## ...for this many probes in a row (every PROBE_INTERVAL s)...
const NEAR_MISS_PROBES := 2
const PROBE_INTERVAL := 0.1
## ...pays this much, and not again until the canyon has ended and this long (s) has passed.
const NEAR_MISS_XP := 12
const NEAR_MISS_COOLDOWN := 4.0
## Saved at most this long (s) after the last change.
const SAVE_DELAY := 1.5

## Our progress, for the Powers page and the HUD. Null before Game sets it up.
static var local: HeroProgress

var hero: Hero
## Total XP earned.
var xp := 0
var level := 1
## Combo streak now, and seconds since its last hit.
var streak := 0
var streak_age := 0.0

var _upgrades := {}  # track id -> level
var _bases := {}  # what the modes' numbers were before upgrades
var _credit := {}  # thug instance id -> msec we last hit it
var _air_time := 0.0
var _canyon_probes := 0
var _canyon_cooldown := 0.0
var _probe_timer := 0.0
var _dirty := false
var _save_timer := 0.0


## Gives `hero` its progress (loaded from Settings) and makes it ours.
static func attach(target: Hero) -> HeroProgress:
	var progress := HeroProgress.new()
	progress.name = "Progress"
	progress.hero = target
	target.add_child(progress)
	target.progress = progress
	return progress


## The "powers_menu" action: U, and a gamepad's Back button.
static func add_action() -> void:
	if InputMap.has_action(&"powers_menu"):
		return
	InputMap.add_action(&"powers_menu")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_U
	InputMap.action_add_event(&"powers_menu", key)
	var back := InputEventJoypadButton.new()
	back.button_index = JOY_BUTTON_BACK
	InputMap.action_add_event(&"powers_menu", back)


## Total XP needed to reach `target_level`: each level costs 80 + 40 per level
## already reached (120 for level 2, 160 more for level 3, ...).
static func xp_to_reach(target_level: int) -> int:
	var n := maxi(target_level - 1, 0)
	return 80 * n + 20 * n * (n + 1)


static func level_for(total_xp: int) -> int:
	var result := 1
	while result < MAX_LEVEL and total_xp >= xp_to_reach(result + 1):
		result += 1
	return result


## The bonus (0.16 = +16%) an upgrade level of a power gives.
static func bonus(track_id: StringName, upgrade_level: int) -> float:
	for track: Dictionary in TRACKS:
		if track.id == track_id:
			return track.per * upgrade_level
	return 0.0


## What a power does at an upgrade level, for the Powers page.
static func describe(track_id: StringName, upgrade_level: int) -> String:
	var percent := roundi(bonus(track_id, upgrade_level) * 100.0)
	if upgrade_level == 0:
		return "Not upgraded"
	match track_id:
		&"flight":
			return "+%d%% flight speed" % percent
		&"jump":
			return "+%d%% jump power, %d%% faster charge" % [percent, upgrade_level * 10]
		&"punch":
			return "+%d%% punch damage" % percent
		&"swing":
			return "+%d%% web length" % percent
	return ""


func _ready() -> void:
	if hero == null:
		hero = get_parent() as Hero
	_capture_bases()
	_load()
	local = self
	hero.level = level
	apply_upgrades()
	Combat.hero_hit_thug.connect(_on_hero_hit_thug)
	Combat.thug_defeated.connect(_on_thug_defeated)


func _exit_tree() -> void:
	_save()
	if local == self:
		local = null


func _physics_process(delta: float) -> void:
	if hero.frozen or hero.is_remote():
		return
	_tick_combo(delta)
	_tick_air_time(delta)
	_canyon_cooldown -= delta
	_probe_timer -= delta
	if _probe_timer <= 0.0:
		_probe_timer = PROBE_INTERVAL
		_tick_canyon(probe_canyon())


func _process(delta: float) -> void:
	if _dirty:
		_save_timer -= delta
		if _save_timer <= 0.0:
			_save()


## Gives the player XP, with a short reason for the pop-up ("Thug down").
## Levels up as many times as the XP covers.
func award_xp(amount: int, reason := "") -> void:
	if amount <= 0 or hero.is_remote():
		return
	var before := level
	xp += amount
	level = level_for(xp)
	hero.level = level
	xp_awarded.emit(amount, reason)
	_mark_dirty()
	changed.emit()
	for reached in range(before + 1, level + 1):
		leveled_up.emit(reached)
		_save()  # a level is worth saving at once


## Reads progress from Settings again (a demo switches Settings to a file of its own).
func reload() -> void:
	xp = 0
	level = 1
	_upgrades.clear()
	_load()
	hero.level = level
	apply_upgrades()
	changed.emit()


## XP gained since the current level began, and what the level needs in all
## (the bar's numbers); at the top level, a full bar.
func level_progress() -> Vector2i:
	if level >= MAX_LEVEL:
		return Vector2i(1, 1)
	var start := xp_to_reach(level)
	return Vector2i(xp - start, xp_to_reach(level + 1) - start)


func upgrade_level(track_id: StringName) -> int:
	return _upgrades.get(track_id, 0)


## Power points not spent yet.
func points() -> int:
	var spent := 0
	for track_id: StringName in _upgrades:
		spent += _upgrades[track_id]
	return level - 1 - spent


## Spends a point on a power. False when there's none to spend or it's maxed.
func upgrade(track_id: StringName) -> bool:
	if points() <= 0 or upgrade_level(track_id) >= MAX_UPGRADE or not _is_track(track_id):
		return false
	_upgrades[track_id] = upgrade_level(track_id) + 1
	apply_upgrades()
	_save()
	changed.emit()
	return true


## Takes every point back, to spend again.
func reset_upgrades() -> void:
	_upgrades.clear()
	apply_upgrades()
	_save()
	changed.emit()


## Sets the modes' numbers from their starting values and the upgrades.
func apply_upgrades() -> void:
	var flight := hero.get_mode(&"Flight") as FlightMode
	var on_foot := hero.get_mode(&"OnFoot") as OnFootMode
	var melee := hero.get_mode(&"Melee") as MeleeMode
	var swing := hero.get_mode(&"Swing") as SwingMode
	var fly := 1.0 + bonus(&"flight", upgrade_level(&"flight"))
	flight.cruise_speed = _bases.cruise_speed * fly
	flight.boost_speed = _bases.boost_speed * fly
	var jump_level := upgrade_level(&"jump")
	var jump := 1.0 + bonus(&"jump", jump_level)
	on_foot.super_jump_max_speed = _bases.super_jump_max_speed * jump
	on_foot.super_jump_leap = _bases.super_jump_leap * jump
	on_foot.charge_time = _bases.charge_time * (1.0 - 0.1 * jump_level)
	var punch_level := upgrade_level(&"punch")
	melee.damage_scale = 1.0 + bonus(&"punch", punch_level)
	melee.push_scale = 1.0 + 0.1 * punch_level
	var web := 1.0 + bonus(&"swing", upgrade_level(&"swing"))
	swing.max_web_length = _bases.max_web_length * web
	swing.max_speed = _bases.swing_speed * (1.0 + 0.5 * (web - 1.0))


## One probe for the canyon stunt: whether the hero is moving fast and not on
## the ground with a wall close on both sides (at most NEAR_MISS_WIDTH apart,
## the nearer within NEAR_MISS_CLOSE), looking sideways of the way it moves.
func probe_canyon() -> bool:
	if hero.is_on_floor() or hero.is_in_water() or hero.mode.name == &"KnockedOut":
		return false
	var flat := Vector3(hero.velocity.x, 0.0, hero.velocity.z)
	if flat.length() < NEAR_MISS_SPEED:
		return false
	var side := flat.normalized().cross(Vector3.UP)
	var from := hero.global_position + Vector3.UP
	var space := hero.get_world_3d().direct_space_state
	var distances: Array[float] = []
	for direction in [side, -side]:
		var query := PhysicsRayQueryParameters3D.create(from, from + direction * NEAR_MISS_WIDTH, Hero.WORLD_LAYER)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return false
		distances.append(from.distance_to(hit.position))
	return distances[0] + distances[1] <= NEAR_MISS_WIDTH and minf(distances[0], distances[1]) <= NEAR_MISS_CLOSE


func _tick_canyon(inside: bool) -> void:
	if not inside:
		_canyon_probes = 0
		return
	_canyon_probes += 1
	if _canyon_probes == NEAR_MISS_PROBES and _canyon_cooldown <= 0.0:
		_canyon_cooldown = NEAR_MISS_COOLDOWN
		award_xp(NEAR_MISS_XP + int(hero.velocity.length() * 0.1), "Between the buildings")


func _tick_air_time(delta: float) -> void:
	var mode := hero.mode.name
	var airborne := not hero.is_on_floor() and not hero.is_in_water() and mode != &"Flight" and mode != &"KnockedOut"
	if airborne:
		_air_time += delta
		return
	if _air_time >= AIR_MIN:
		var xp_for_air := mini(AIR_XP + int((_air_time - AIR_MIN) * AIR_XP_PER_SECOND), AIR_XP_MAX)
		award_xp(xp_for_air, "Air time %.1f s" % _air_time)
	_air_time = 0.0


func _tick_combo(delta: float) -> void:
	if streak > 0:
		streak_age += delta
		if streak_age > COMBO_WINDOW:
			streak = 0
	var now := Time.get_ticks_msec()
	for id: int in _credit.keys():
		if now - _credit[id] > int(CREDIT_TIME * 1000.0):
			_credit.erase(id)


func _on_hero_hit_thug(thug: Thug) -> void:
	_credit[thug.get_instance_id()] = Time.get_ticks_msec()
	streak = streak + 1 if streak_age <= COMBO_WINDOW else 1
	streak_age = 0.0
	var bonus_xp: int = COMBO_BONUSES.get(streak, 0)
	if streak > 12 and (streak - 12) % COMBO_REPEAT == 0:
		bonus_xp = COMBO_BONUSES[12]
	if bonus_xp > 0:
		award_xp(bonus_xp, "%d-hit combo" % streak)


func _on_thug_defeated(thug: Thug) -> void:
	var id := thug.get_instance_id()
	if _credit.has(id):
		_credit.erase(id)
		award_xp(THUG_XP, "Thug down")


func _is_track(track_id: StringName) -> bool:
	for track: Dictionary in TRACKS:
		if track.id == track_id:
			return true
	return false


func _capture_bases() -> void:
	var flight := hero.get_mode(&"Flight") as FlightMode
	var on_foot := hero.get_mode(&"OnFoot") as OnFootMode
	var swing := hero.get_mode(&"Swing") as SwingMode
	_bases = {cruise_speed = flight.cruise_speed, boost_speed = flight.boost_speed,
		super_jump_max_speed = on_foot.super_jump_max_speed, super_jump_leap = on_foot.super_jump_leap,
		charge_time = on_foot.charge_time, max_web_length = swing.max_web_length, swing_speed = swing.max_speed}


func _mark_dirty() -> void:
	if not _dirty:
		_dirty = true
		_save_timer = SAVE_DELAY


func _save() -> void:
	_dirty = false
	var upgrades := {}
	for track_id: StringName in _upgrades:
		upgrades[String(track_id)] = _upgrades[track_id]
	Settings.set_value(SETTINGS_KEY, {"v": 1, "xp": xp, "up": upgrades})


## Reads the saved progress, distrusting it: wrong types, unknown powers and
## more upgrades than the level has points for are dropped.
func _load() -> void:
	var saved: Variant = Settings.get_value(SETTINGS_KEY, {})
	if not saved is Dictionary:
		return
	var total: Variant = saved.get("xp")
	if total is int or total is float:
		xp = clampi(int(total), 0, xp_to_reach(MAX_LEVEL))
	level = level_for(xp)
	var upgrades: Variant = saved.get("up")
	if not upgrades is Dictionary:
		return
	for track: Dictionary in TRACKS:
		var count: Variant = upgrades.get(String(track.id))
		if count is int or count is float:
			_upgrades[track.id] = clampi(int(count), 0, MAX_UPGRADE)
	if points() < 0:
		_upgrades.clear()  # (more than the level pays for)
