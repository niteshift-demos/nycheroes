extends MeshInstance3D
## Draws the web from the hero's hand to its swing anchor or aimed web target.
## The mesh is a 1 m tall cylinder along Y, stretched between the two points.

@export var hero: Hero
@export var animator: HeroAnimator


var _shot_shown := false


func _process(_delta: float) -> void:
	var shot := not hero.frozen and (hero.mode.name == &"WebZip" or hero.web_zip.yank_time > 0.0)
	visible = shot or hero.mode.name == &"Swing"
	if shot and not _shot_shown:
		GameAudio.play(&"thwip", hero.global_position + Vector3.UP * SwingMode.HAND_HEIGHT)
	_shot_shown = shot
	if not visible:
		return
	var from := animator.hand_position()
	var to := WorldOrigin.to_local(hero.web_zip.line_world) if shot else (hero.get_mode(&"Swing") as SwingMode).web_point
	var length := from.distance_to(to)
	if length < 0.01:
		return
	var y := (to - from) / length
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	var width := 1.75 if shot else 1.0
	global_transform = Transform3D(Basis(x * width, y * length, x.cross(y) * width), (from + to) * 0.5)
