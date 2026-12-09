class_name DodgeMode
extends HeroMode
## A dodge roll: a quick dash along the stick direction (straight back with no
## stick), untouchable for most of it. Roll out of a thug's punch as it lands
## and it whiffs, leaving the thug off balance for a counter (see HeroDefense).

@export var duration := 0.45
@export var speed := 16.0
@export var end_speed := 3.0
## Seconds into the roll between which hits pass through the hero.
@export var invulnerable_from := 0.03
@export var invulnerable_until := 0.4
@export var cooldown := 0.6

## Seconds since the roll began.
var time := 0.0
var direction := Vector3.BACK

var _rewarded := false
## Thugs that were winding up a punch at us when the roll began.
var _threats: Array[Thug] = []


func can_start() -> bool:
	return hero.defense.dodge_cooldown <= 0.0 and hero.is_on_floor() and not hero.is_in_water() \
		and hero.hurt_time <= 0.0


func is_invulnerable() -> bool:
	return time >= invulnerable_from and time <= invulnerable_until


func enter(_previous: StringName) -> void:
	hero.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	time = 0.0
	_rewarded = false
	hero.defense.dodge_cooldown = cooldown
	_threats.clear()
	for thug in Combat.thugs:
		if thug.is_swinging() and thug.global_position.distance_to(hero.global_position) < HeroDefense.SENSE_RANGE:
			_threats.append(thug)
	var wish := hero.input.move.limit_length(1.0)
	if wish.length() > 0.2:
		direction = wish.normalized()
		hero.face_toward(direction)
	else:
		direction = -hero.forward()  # hop back, still facing the thug
	GameAudio.play(&"whoosh_swing", hero.global_position + Vector3.UP, -3.0, 1.2)


func physics_update(delta: float) -> StringName:
	time += delta
	var fraction := clampf(time / duration, 0.0, 1.0)
	var horizontal := direction * lerpf(speed, end_speed, fraction * fraction)
	var vertical := 0.0 if hero.is_on_floor() else hero.velocity.y - Hero.GRAVITY * delta
	hero.velocity = Vector3(horizontal.x, vertical, horizontal.z)
	var intended := hero.velocity
	hero.move_and_slide()
	var before := hero.global_position.y
	if LedgeClimb.climb(hero, intended, delta):
		hero.eased_step(hero.global_position.y - before)

	# A punch that was aimed at us and lands while we're untouchable is a perfect dodge,
	# whether it reached us (see filter_hit) or we'd already slipped out of reach.
	if not _rewarded and is_invulnerable():
		for thug in _threats:
			if is_instance_valid(thug) and thug.punch_just_landed():
				_rewarded = true
				hero.defense.reward(&"dodge", thug)
				break

	if hero.attack_pressed:
		return &"Melee"  # a counter, if the window is open
	if hero.input.fly_toggle_pressed:
		return &"Flight"
	if hero.jump_pressed:
		(hero.get_mode(&"OnFoot") as OnFootMode).begin_jump()
		return &"OnFoot"
	if time >= duration:
		return &"OnFoot"
	return &""


func filter_hit(damage: float, _push: Vector3) -> float:
	if not is_invulnerable():
		return damage
	if not _rewarded:
		_rewarded = true
		hero.defense.reward(&"dodge", hero.defense.find_attacker())
	return 0.0
