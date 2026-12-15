extends RigidBody3D
class_name NetworkRigidBody3D

@export var persistent_id: String
@export var pushable := true
@export var grabbable := true
var held_by := 0
@export var persist := true
@export var snap_distance := 1.5
var last_tick := -1
var target := Transform3D.IDENTITY
var last_state: Array = []
var blending := false
var _next_push := {}
var _next_request := 0

func request_push() -> void:
	var now := Time.get_ticks_msec()
	if not pushable or now < _next_request: return
	_next_request = now + 150
	if multiplayer.is_server(): _try_push(1)
	else: _push_request.rpc_id(1)

@rpc("any_peer", "call_remote", "unreliable")
func _push_request() -> void:
	if multiplayer.is_server(): _try_push(multiplayer.get_remote_sender_id())

func _try_push(sender: int) -> void:
	var now := Time.get_ticks_msec()
	if held_by or not pushable or freeze or now < _next_push.get(sender, 0): return
	for player in get_tree().get_nodes_in_group("physics_players"):
		if player.get_multiplayer_authority() != sender: continue
		var offset: Vector3 = global_position - player.global_position
		if offset.length() > 2.6 or absf(offset.y) > 1.25: return
		var ray := PhysicsRayQueryParameters3D.create(player.global_position, global_position, collision_mask, [player.get_rid()])
		if get_world_3d().direct_space_state.intersect_ray(ray).get("collider") != self: return
		offset.y = 0
		var direction := offset.normalized()
		var impulse := clampf((4.0 - linear_velocity.dot(direction)) * mass, 0, 2.0)
		_next_push[sender] = now + 130
		apply_central_impulse(direction * impulse)
		return

func _ready() -> void:
	freeze_mode = FREEZE_MODE_KINEMATIC
	freeze = not multiplayer.is_server()

func capture() -> Array:
	return [global_transform, linear_velocity, angular_velocity, sleeping]

func valid(data: Variant) -> bool:
	return data is Array and data.size() == 4 and data[0] is Transform3D \
		and data[1] is Vector3 and data[2] is Vector3 and data[3] is bool \
		and data[0].is_finite() and data[1].is_finite() and data[2].is_finite() \
		and data[0].basis.determinant() > 0.0001

func restore(state: Array) -> void:
	global_transform = state[0]
	linear_velocity = state[1]
	angular_velocity = state[2]
	sleeping = state[3]
	reset_physics_interpolation()

func receive(tick: int, state: Array) -> void:
	if tick <= last_tick or not valid(state): return
	var first := last_tick < 0
	last_tick = tick
	last_state = state
	target = state[0]
	var error := global_position.distance_to(target.origin)
	var angle := global_basis.get_rotation_quaternion().angle_to(target.basis.get_rotation_quaternion())
	if first or error > snap_distance or angle > 1.4:
		global_transform = target
		reset_physics_interpolation()
		blending = false
	else:
		blending = error > 0.0001 or angle > 0.0001

func _physics_process(delta: float) -> void:
	if not freeze or not blending: return
	global_transform = global_transform.interpolate_with(target, 1.0 - exp(-28.0 * delta))
	if global_transform.is_equal_approx(target):
		global_transform = target
		blending = false
