class_name HeroDefense
extends Node
## What a hero keeps between fights for dodging, blocking and countering: the
## dodge cooldown, the parry lockout, and the counter-attack window that opens
## when a thug's punch is parried or dodged at the last moment (the thug is
## left reeling, and the hero's next punch is a launching counter).
##
## The slow-motion beat on a parry or perfect dodge is the local player's alone:
## Engine.time_scale is per game, so in co-op nobody else slows down (they see
## the thug reel and the spark through Combat's effects instead).

## Seconds the counter window stays open (game time, so slow motion stretches it).
const COUNTER_TIME := 1.6
## How long the thug is left reeling.
const STUN_TIME := 1.5
## Slow motion: speed, how long it holds, and how long it takes to speed back up (real seconds).
const PARRY_SLOW := 0.22
const PARRY_HOLD := 0.3
const DODGE_SLOW := 0.35
const DODGE_HOLD := 0.2
const SLOW_RAMP := 0.25
## A thug counts as swinging at us within this far (m).
const SENSE_RANGE := 3.6
## Block again only this long after letting go, so tapping can't spam parries.
const BLOCK_LOCKOUT := 0.5

## Our hero's rewards, for the HUD and sounds: &"parry" or &"dodge".
signal rewarded(kind: StringName)

var hero: Hero
## Seconds of counter window left, and the thug it's about.
var counter_time := 0.0
var counter_target: Thug
var dodge_cooldown := 0.0
var block_lockout := 0.0
## Kind and time (`clock`) of the last reward, for the HUD's popup.
var last_kind := &""
var last_time := -100000.0
## Seconds that pass on the player's own clock, whatever the game's speed: slow
## motion and the popups are timed by it, not by game time (so the beat lasts
## as long as it should, and a video recorded frame by frame sees the same).
var clock := 0.0

var _slow_end := 0.0
var _slow_scale := 1.0
var _slowing := false


func _physics_process(delta: float) -> void:
	if hero.is_remote():
		return
	counter_time = maxf(counter_time - delta, 0.0)
	dodge_cooldown = maxf(dodge_cooldown - delta, 0.0)
	block_lockout = maxf(block_lockout - delta, 0.0)


func _process(delta: float) -> void:
	clock += delta / maxf(Engine.time_scale, 0.001)
	if not _slowing:
		return
	# A hit stop (Combat) holds the scale near zero for a moment: leave it be.
	if Engine.time_scale < 0.1:
		return
	var left := _slow_end - clock
	if left <= 0.0:
		_slowing = false
		Engine.time_scale = 1.0
		return
	Engine.time_scale = lerpf(1.0, _slow_scale, clampf(left / SLOW_RAMP, 0.0, 1.0))


func _exit_tree() -> void:
	if _slowing:
		Engine.time_scale = 1.0


func counter_ready() -> bool:
	return counter_time > 0.0 and is_instance_valid(counter_target) and not counter_target.is_down()


func consume_counter() -> void:
	counter_time = 0.0


## The thug close to us whose punch is landing or about to: the one to parry,
## or to have missed. Null when there's none.
func find_attacker() -> Thug:
	var best: Thug = null
	var best_distance := SENSE_RANGE
	for thug in Combat.thugs:
		if thug.is_down() or not thug.is_swinging():
			continue
		var distance := thug.global_position.distance_to(hero.global_position)
		if distance < best_distance:
			best_distance = distance
			best = thug
	return best


## A parry or a perfect dodge: the thug reels, the counter window opens, and
## time slows for a beat. `kind` is &"parry" or &"dodge".
func reward(kind: StringName, thug: Thug) -> void:
	last_kind = kind
	last_time = clock
	if thug:
		counter_time = COUNTER_TIME
		counter_target = thug
		Combat.stun_thug(thug, hero, STUN_TIME, kind)
	else:
		Combat.show_parry(hero.world_position() + Vector3.UP * 1.2, kind, 0, 0.0)
	if kind == &"parry":
		slow_motion(PARRY_SLOW, PARRY_HOLD)
		Combat.impact.emit(hero.global_position, 0.45)
	else:
		slow_motion(DODGE_SLOW, DODGE_HOLD)
	rewarded.emit(kind)


## Slows our game down to `scale` for `seconds` (real time), then back up.
func slow_motion(scale: float, seconds: float) -> void:
	_slow_scale = scale
	_slow_end = clock + seconds + SLOW_RAMP
	_slowing = true
	Engine.time_scale = scale
