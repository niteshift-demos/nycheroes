class_name CarryPose
extends SkeletonModifier3D
## Raises the hero's arms over its head to hold something up there, and swings
## them forward for a throw. Runs after the animation (the legs keep walking),
## on the mannequin's skeleton: bones point along their +Y, and the model faces
## +Z in the skeleton's own space.

## 0..1: how far the arms are up (0 leaves the animation alone).
var raise := 0.0
## 0..1: through a throw, from holding it overhead to the follow-through.
var swing := 0.0

const SIDES: Array[String] = ["L", "R"]
## Skeleton-space directions the upper arm and forearm point in, overhead (x is
## mirrored for the other arm), and at the end of a throw.
const UPPER_UP := Vector3(0.2, 1.0, 0.05)
const FOREARM_UP := Vector3(0.05, 1.0, 0.1)
const UPPER_THROWN := Vector3(0.18, 0.15, 1.0)
const FOREARM_THROWN := Vector3(0.08, -0.35, 1.0)

var _bones: Array = []  # [upper, forearm, side sign] per arm


func _process_modification() -> void:
	var skeleton := get_skeleton()
	if skeleton == null or raise <= 0.001:
		return
	if _bones.is_empty():
		for side in SIDES:
			var upper := skeleton.find_bone("DEF-upper_arm." + side)
			var forearm := skeleton.find_bone("DEF-forearm." + side)
			if upper < 0 or forearm < 0:
				_bones.clear()
				return
			# The left arm's shoulder is on the +x side in the skeleton's space.
			var sign := signf(skeleton.get_bone_global_rest(upper).origin.x)
			_bones.append([upper, forearm, sign if sign != 0.0 else 1.0])
	var thrown := smoothstep(0.0, 1.0, swing)
	for arm: Array in _bones:
		var side: float = arm[2]
		var upper_dir := _mirrored(UPPER_UP, side).lerp(_mirrored(UPPER_THROWN, side), thrown).normalized()
		var forearm_dir := _mirrored(FOREARM_UP, side).lerp(_mirrored(FOREARM_THROWN, side), thrown).normalized()
		_aim(skeleton, arm[0], upper_dir)
		_aim(skeleton, arm[1], forearm_dir)


static func _mirrored(direction: Vector3, side: float) -> Vector3:
	return Vector3(direction.x * side, direction.y, direction.z)


## Turns a bone, as far as `raise` says, so that its +Y points along a
## skeleton-space direction.
func _aim(skeleton: Skeleton3D, bone: int, direction: Vector3) -> void:
	var global := skeleton.get_bone_global_pose(bone)
	var turn := Quaternion(global.basis.y.normalized(), direction)
	var aimed := Basis(Quaternion.IDENTITY.slerp(turn, raise)) * global.basis
	var parent := skeleton.get_bone_parent(bone)
	var parent_basis := skeleton.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
	skeleton.set_bone_pose_rotation(bone, (parent_basis.inverse() * aimed).orthonormalized().get_rotation_quaternion())
