class_name PlayerInput
extends Node
## Feeds keyboard, mouse, gamepad and touch to the local Hero every physics
## tick. Runs before the hero (negative physics priority).

@export var hero: Hero
@export var camera_rig: ThirdPersonCamera

var enabled := true:
	set(on):
		if enabled and not on:
			_clear_controls()
		enabled = on

var _toggle_sprint := false
var _toggle_web := false
var _toggle_jump := false
var _toggle_flight := true
var _sprinting := false
var _webbing := false
var _charging_jump := false
var _leave_held_flight := false
var _previous_mode: StringName


func _ready() -> void:
	process_physics_priority = -10
	_read_modes()
	Settings.changed.connect(func(key: String) -> void:
		if key == InputBindings.MODES:
			_read_modes())


func _notification(what: int) -> void:
	if is_node_ready() and (what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT):
		_clear_controls()


func _physics_process(_delta: float) -> void:
	var input := hero.input
	if not enabled or hero.frozen:
		input.clear()
		return
	input.stick = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	input.move = Basis(Vector3.UP, camera_rig.yaw) * Vector3(input.stick.x, 0.0, input.stick.y)
	input.aim = camera_rig.aim_direction()
	input.vertical = Input.get_axis("descend", "jump")
	input.attack_held = Input.is_action_pressed("attack")

	var mode := hero.mode.name
	if Input.is_action_just_pressed(&"sprint"):
		_sprinting = not _sprinting
	if (_previous_mode == &"Swing" and mode != &"Swing") or mode in [&"Flight", &"Dive"]:
		_webbing = false
	elif Input.is_action_just_pressed(&"web"):
		_webbing = not _webbing
	input.sprint_held = Input.is_action_pressed(&"touch_sprint") or (
		_sprinting if _toggle_sprint else Input.is_action_pressed(&"sprint"))
	input.web_held = _webbing if _toggle_web else Input.is_action_pressed(&"web")

	# The toggle belongs to the ground charge. Flight, swimming and coyote
	# jumps still read the physical input and cannot latch the climb control.
	var jump_down := Input.is_action_pressed(&"jump")
	var can_charge := hero.is_on_floor() and not hero.is_in_water() and mode in [&"OnFoot", &"Melee"]
	if not can_charge:
		_charging_jump = false
	elif Input.is_action_just_pressed(&"jump"):
		_charging_jump = not _charging_jump
	input.jump_held = _charging_jump if _toggle_jump and can_charge else jump_down

	if _toggle_flight:
		input.fly_toggle_pressed = Input.is_action_just_pressed(&"fly_toggle")
	else:
		var fly_down := Input.is_action_pressed(&"fly_toggle")
		if mode == &"Flight":
			input.fly_toggle_pressed = not fly_down or _leave_held_flight
		else:
			input.fly_toggle_pressed = fly_down and Input.is_action_just_pressed(&"fly_toggle")
		_leave_held_flight = false
	_previous_mode = mode


func _read_modes() -> void:
	_toggle_sprint = InputBindings.toggles(&"sprint")
	_toggle_web = InputBindings.toggles(&"web")
	_toggle_jump = InputBindings.toggles(&"jump")
	_toggle_flight = InputBindings.toggles(&"fly_toggle")


func _clear_controls() -> void:
	_sprinting = false
	_webbing = false
	_charging_jump = false
	_leave_held_flight = true
	hero.input.clear()
	var foot := hero.get_mode(&"OnFoot") as OnFootMode
	if foot:
		foot.cancel_jump_charge()
