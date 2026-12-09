class_name CarryMode
extends HeroMode
## Super strength: the hero holds a car, a bench, a hydrant or a knocked-out
## thug over its head (CarryManager picked it and keeps it up there) and walks
## on, slower the heavier it is. Attack (or the grab button again) throws it
## along the aim, in an arc the game draws first; jump or flight puts it down.
##
## A copy of another player's hero is in this mode too while that player
## carries (PlayerSync sends the mode); CarryManager then holds a copy of the
## object over it.

## Walking speed carrying each kind of thing (m/s): see CarriedObject.Kind.
const SPEEDS: Array[float] = [4.5, 6.5, 5.0]
const ACCELERATION := 30.0
## From grabbing to having it overhead the hero stands still (s).
const LIFT_TIME := 0.5
## A throw: arms swing for this long (s), and let go of it this far in.
const THROW_TIME := 0.34
const RELEASE_AT := 0.14
## Grabbing something reaches this far out of the hero (m).
const REACH := 2.6

var manager: CarryManager
## What's held (or being lifted); null otherwise.
var held: CarriedObject

var _lift := 0.0
var _throw := -1.0
var _throw_start_msec := -100000


func enter(_previous: StringName) -> void:
	hero.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	_throw = -1.0
	_lift = 0.0


## Something to pick up is within reach: picks it up (OnFootMode asks when
## grab is pressed). Returns whether it did.
func try_grab() -> bool:
	if manager == null:
		return false
	held = manager.grab_best()
	return held != null


## Doesn't leave things hanging: wherever we go from here (knocked out, flying
## off), what's held is put down.
func exit() -> void:
	if held:
		manager.put_down(held)
		held = null


## How far through a throw's swing we are, for the arms (0 when not throwing):
## from the instant begin_swing() was called, on copies of other players too.
func swing_progress() -> float:
	var seconds := (Time.get_ticks_msec() - _throw_start_msec) / 1000.0
	return clampf(seconds / THROW_TIME, 0.0, 1.0) if seconds < THROW_TIME + 0.1 else 0.0


func begin_swing() -> void:
	_throw_start_msec = Time.get_ticks_msec()


func physics_update(delta: float) -> StringName:
	if held == null or not is_instance_valid(held):
		held = null
		return &"OnFoot"
	var input := hero.input
	_lift += delta
	var lifting := _lift < LIFT_TIME
	held.lift = clampf(_lift / LIFT_TIME, 0.0, 1.0)

	if hero.input.fly_toggle_pressed:
		return &"Flight"  # (exit() puts it down)
	if hero.is_in_water():
		return &"OnFoot"  # (hits only stagger: knocked out, exit() puts it down)
	if hero.jump_pressed and not lifting and _throw < 0.0:
		return &"OnFoot"

	var wish := Vector3.ZERO
	if _throw < 0.0:
		if not lifting:
			wish = input.move.limit_length(1.0)
			if hero.attack_pressed or hero.grab_pressed:
				_throw = 0.0
				begin_swing()
				manager.preview_aim_locked = true
		if _throw < 0.0 and wish.length() > 0.05:
			hero.face_toward(wish, 12.0 * delta)
	else:
		_throw += delta
		hero.face_toward(manager.aim_direction(), 20.0 * delta)
		if _throw >= RELEASE_AT and held:
			manager.throw(held)
			held = null
			manager.preview_aim_locked = false
		if _throw >= THROW_TIME:
			return &"OnFoot"

	var top := SPEEDS[held.kind] if held else SPEEDS[0]
	var horizontal := Vector3(hero.velocity.x, 0.0, hero.velocity.z).move_toward(wish * top, ACCELERATION * delta)
	var vertical := 0.0 if hero.is_on_floor() else maxf(hero.velocity.y - Hero.GRAVITY * delta, -Hero.MAX_FALL_SPEED)
	hero.velocity = Vector3(horizontal.x, vertical, horizontal.z)
	var intended := hero.velocity
	hero.move_and_slide()
	LedgeClimb.climb(hero, intended, delta)
	return &""
