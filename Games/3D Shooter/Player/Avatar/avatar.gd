extends Node3D

enum { IDLE, WALK, RUN, JUMP, FALL, SLIDE, LEFT_WALL, RIGHT_WALL, DOUBLE_JUMP }
const CLIPS := ["Idle", "Walk", "Run", "Jump", "Jump", "Crouch", "Run", "Run", "Jump"]

var clip: String = ""
var _state := -1
var _time := 0.0
var _blink := 0.0
var _suit := StandardMaterial3D.new()
var _eyes: Array[Node3D] = []
@onready var _pose: Node3D = $Pose
@onready var _rig: Skeleton3D = $Pose/Runner/Root/Skeleton3D
@onready var _anim: AnimationPlayer = $Pose/Runner/AnimationPlayer

func _ready() -> void:
	_anim.mixer_applied.connect(_slide_kick)
	for key in ["Idle", "Walk", "Run"]:
		_anim.get_animation(key).loop_mode = Animation.LOOP_LINEAR

	_suit.vertex_color_use_as_albedo = true
	_suit.roughness = 0.65
	_rig.get_node("characterLargeMale").material_override = _suit
	var face := BoneAttachment3D.new()
	_rig.add_child(face)
	face.bone_name = "Head"
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	white.albedo_color = Color("e8ffff")
	for side in [-1, 1]:
		var eye := _oval(face, "EyeLeft" if side == 1 else "EyeRight",
			Vector3(0.093 * side, 0.245, 0.211), Vector3(0.052, 0.087, 0.042), white)
		_eyes.append(eye)

func _oval(parent: Node3D, part: String, center: Vector3, radii: Vector3, mat: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = part
	var sphere := SphereMesh.new()
	sphere.radial_segments = 24
	sphere.rings = 12
	node.mesh = sphere
	node.material_override = mat
	node.position = center
	node.scale = radii * 2.0
	parent.add_child(node)
	return node

func present(state: int, speed: float, yaw: float, local: bool, peer: int) -> void:
	visible = not local
	if local:
		return
	_suit.albedo_color = Color("ff5348") if peer % 2 else Color("13bbfa")
	global_rotation = Vector3(0, yaw, 0)
	if _state != state:
		_time = 0.0
		_state = state
		clip = CLIPS[state]
		_anim.play(clip, 0.09)
		_anim.seek(0.32 if state == FALL else (0.25 if state == SLIDE else 0.0))
	_anim.speed_scale = 1.0
	if state == WALK or state == RUN or state == LEFT_WALL or state == RIGHT_WALL:
		_anim.speed_scale = clampf(speed / (4.0 if state == WALK else 8.0), 0.75, 1.6)
func _process(delta: float) -> void:
	if not visible or _state < 0:
		return
	_time += delta
	_blink = fmod(_blink + delta, 3.8)
	var target := Vector3.ZERO
	var offset := Vector3.ZERO
	match _state:
		JUMP:
			target.x = -0.16
		FALL:
			target.x = 0.19 + 0.035 * sin(_time * 7.0)
		SLIDE:
			target = Vector3(0.45, 0.12, -0.09)
			offset = Vector3(0, -0.16, 0.02)
		LEFT_WALL, RIGHT_WALL:
			target.z = -0.52 if _state == LEFT_WALL else 0.52
		DOUBLE_JUMP:
			target.z = TAU * smoothstep(0.0, 0.53, _time)
	var weight := 1.0 - exp(-18.0 * delta)
	_pose.position = _pose.position.lerp(offset, weight)
	_pose.rotation.x = lerpf(_pose.rotation.x, target.x, weight)
	_pose.rotation.y = lerpf(_pose.rotation.y, target.y, weight)
	_pose.rotation.z = lerp_angle(_pose.rotation.z, target.z, weight)
	var focused := _state in [RUN, SLIDE, LEFT_WALL, RIGHT_WALL]
	for eye in _eyes:
		eye.scale.y = 0.04 if _blink > 3.68 else (0.115 if focused else 0.174)
		eye.rotation.z = signf(eye.position.x) * 0.55 if focused else 0.0

# Extend one boot out of Kenney's crouch, leaving the other leg folded.
func _slide_kick() -> void:
	if _state != SLIDE:
		return
	var weight := smoothstep(0.0, 0.16, _time)
	for bone in ["LeftUpLeg", "LeftLeg", "LeftFoot"]:
		var idx := _rig.find_bone(bone)
		var parent := _rig.get_bone_global_pose(_rig.get_bone_parent(idx)).basis
		var target := Basis(Vector3.RIGHT, -0.93) * _rig.get_bone_global_rest(idx).basis
		var rotation_local := (parent.inverse() * target).get_rotation_quaternion()
		_rig.set_bone_pose_rotation(idx, _rig.get_bone_pose_rotation(idx).slerp(rotation_local, weight))
