class_name BlockMode
extends HeroMode
## Guarding: hold block to brace. A thug's punch that lands in the first
## moments after raising the guard is parried (no damage, the thug reels, the
## counter window opens); later, a guard just soaks most of the damage. Block
## can't be tapped over and over to parry: letting go locks it out briefly.

## Seconds after raising the guard in which a punch is parried.
@export var parry_window := 0.3
## Share of a punch's damage a guard soaks up.
@export var guard_soak := 0.7
@export var walk_speed := 3.2
## The guard stays up at least this long, so a tap still commits.
@export var min_time := 0.25

## Seconds since the guard went up.
var time := 0.0
## Whether this guard can still parry (not just after the last one).
var can_parry := true


func can_start() -> bool:
	return hero.is_on_floor() and not hero.is_in_water() and hero.hurt_time <= 0.0


func enter(_previous: StringName) -> void:
	hero.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	time = 0.0
	can_parry = hero.defense.block_lockout <= 0.0


func exit() -> void:
	hero.defense.block_lockout = HeroDefense.BLOCK_LOCKOUT


## Within the parry window of a guard that can still parry.
func parrying() -> bool:
	return can_parry and time <= parry_window


func physics_update(delta: float) -> StringName:
	time += delta
	if hero.input.fly_toggle_pressed:
		return &"Flight"
	if hero.hurt_time > 0.0 or not hero.is_on_floor():
		return &"OnFoot"
	if hero.dodge_pressed and (hero.get_mode(&"Dodge") as DodgeMode).can_start():
		return &"Dodge"
	if hero.attack_pressed and hero.defense.counter_ready():
		return &"Melee"
	if hero.jump_pressed:
		(hero.get_mode(&"OnFoot") as OnFootMode).begin_jump()
		return &"OnFoot"
	if not hero.input.block_held and time >= min_time:
		return &"OnFoot"

	# Sidestep slowly, eyes on whoever is swinging (else where the camera looks).
	var wish := hero.input.move.limit_length(1.0)
	var horizontal := Vector3(hero.velocity.x, 0.0, hero.velocity.z).move_toward(wish * walk_speed, 40.0 * delta)
	var attacker := _threat()
	if attacker:
		hero.face_toward(attacker.global_position - hero.global_position, 18.0 * delta)
	elif hero.input.aim.length() > 0.1:
		hero.face_toward(hero.input.aim, 12.0 * delta)
	hero.velocity = Vector3(horizontal.x, 0.0, horizontal.z)
	hero.move_and_slide()
	return &""


## The nearest thug that's swinging, or else standing near enough to be about to.
func _threat() -> Thug:
	var swinging := hero.defense.find_attacker()
	if swinging:
		return swinging
	var best: Thug = null
	var best_distance := 4.0
	for thug in Combat.thugs:
		var distance := thug.global_position.distance_to(hero.global_position)
		if not thug.is_down() and distance < best_distance:
			best_distance = distance
			best = thug
	return best


func filter_hit(damage: float, _push: Vector3) -> float:
	var attacker := hero.defense.find_attacker()
	# Hit from behind: the guard is no help.
	if attacker:
		var to_attacker := attacker.global_position - hero.global_position
		to_attacker.y = 0.0
		if hero.forward().dot(to_attacker.normalized()) < -0.2:
			return damage
	if parrying():
		hero.defense.reward(&"parry", attacker)
		return 0.0
	Combat.show_parry(hero.world_position() + hero.forward() * 0.6 + Vector3.UP * 1.2, &"guard", 0, 0.0)
	return damage * (1.0 - guard_soak)
