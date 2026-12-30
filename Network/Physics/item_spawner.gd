extends Node
## Trusted scenes are registered locally, never loaded from network paths.
const CUBE = preload("res://Games/3D Shooter/Items/cube.tscn")
const Body = preload("res://Network/Physics/network_body.gd")
const MAX_ITEMS := 64
const REACH := 3.6
const HOLD_DISTANCE := 2.1
var _catalog := {}
var _sync
var _container: Node3D
var _types := {} # persistent id -> catalog id
var _hands := {} # peer id -> persistent id
var _pending := {}
var _last_action := {}

func _ready() -> void:
	register_scene("cube", CUBE)
	multiplayer.peer_disconnected.connect(_disconnected)

func register_scene(key: String, scene: PackedScene) -> bool:
	if not key.is_valid_identifier() or scene == null: return false
	if _catalog.has(key): return _catalog[key] == scene
	_catalog[key] = scene
	return true

func bind_world(manager: Node) -> void:
	_sync = manager
	_container = manager.get_node("../DynamicItems")
	_types.clear()
	reset_hands()

func unbind_world(manager: Node) -> void:
	if manager != _sync: return
	_sync = null
	_container = null
	_types.clear()
	_hands.clear()
	_pending.clear()

func reset_hands() -> void:
	for id in _hands.keys(): _release(id)
	_pending.clear()
	_last_action.clear()

func _connected() -> bool:
	return multiplayer.has_multiplayer_peer() and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func held_item(peer_id := 0) -> Body:
	if not _sync: return null
	if peer_id == 0 and not _connected(): return null
	if peer_id == 0: peer_id = multiplayer.get_unique_id()
	return _sync.bodies.get(_hands.get(peer_id, ""))

func spawn(scene: PackedScene, in_hand := true) -> bool:
	var kind = _catalog.find_key(scene)
	if not _sync or kind == null or (in_hand and held_item()): return false
	return _send(kind, in_hand)

func toggle_grab() -> void:
	if _sync: _send("", true)

func _send(kind: String, in_hand: bool) -> bool:
	if not _connected(): return false
	if multiplayer.is_server(): _queue_action(1, kind, in_hand)
	else: _request.rpc_id(1, kind, in_hand)
	return true

@rpc("any_peer", "call_remote", "reliable")
func _request(kind: String, in_hand: bool) -> void:
	if not _sync or not multiplayer.is_server(): return
	var id := multiplayer.get_remote_sender_id()
	if _sync._clients.has(id): _queue_action(id, kind, in_hand)

func _queue_action(id: int, kind: String, in_hand: bool) -> void:
	if kind != "" and not _catalog.has(kind): return
	var now := Time.get_ticks_msec()
	if _pending.has(id) or now - _last_action.get(id, -1000) < 70: return
	_last_action[id] = now
	_pending[id] = [kind, in_hand]

func _actor(id: int) -> CharacterBody3D:
	for player in get_tree().get_nodes_in_group("physics_players"):
		if player.get_multiplayer_authority() == id and _sync.get_parent().is_ancestor_of(player): return player
	return null

func _physics_process(_delta: float) -> void:
	if not _sync or not _connected() or not multiplayer.is_server(): return
	for id in _pending.keys():
		var action: Array = _pending[id]
		_pending.erase(id)
		var player := _actor(id)
		if player and _act(player, id, action[0], action[1]): _sync.publish_items()
	for id in _hands.keys():
		var body := held_item(id)
		var player := _actor(id)
		if not body or not player or not _carry(player, body):
			_release(id)
			_sync.publish_items()

func _view(player: CharacterBody3D) -> Camera3D:
	# Usar la cámara del actor solicitante, no la cámara activa del anfitrión.
	if player is Player3D:
		return player.camera
	return player.get_node_or_null("Head/CamaraPlayer") as Camera3D

func _act(player: CharacterBody3D, id: int, kind: String, in_hand: bool) -> bool:
	if kind.is_empty() and held_item(id):
		_release(id)
		return true
	if in_hand and held_item(id): return false
	var cam := _view(player)
	if not cam: return false
	var dir := -cam.global_basis.z.normalized()
	var start := cam.global_position
	var space := player.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(start, start + dir * REACH, 0xffffffff, [player.get_rid()])
	var hit := space.intersect_ray(ray)
	var body: Body
	if kind.is_empty():
		body = hit.get("collider") as Body
		if not body or body.held_by or not body.grabbable or _sync.bodies.get(body.persistent_id) != body: return false
	else:
		if _types.size() >= MAX_ITEMS: return false
		if not hit.is_empty() and start.distance_to(hit.position) < HOLD_DISTANCE: return false
		var pos := start + dir * HOLD_DISTANCE
		var key := "item_" + Crypto.new().generate_random_bytes(12).hex_encode()
		body = _instantiate(kind, key, Transform3D(Basis.IDENTITY, pos), true, in_hand)
		if not body: return false
	if in_hand: _hold(id, body)
	return true

func _instantiate(kind: String, key: String, pose: Transform3D, check_space: bool, in_hand: bool) -> Body:
	if not _catalog.has(kind) or not key.begins_with("item_") or not key.is_valid_identifier() or _sync.bodies.has(key): return null
	var instance = _catalog[kind].instantiate()
	if not instance is Body:
		instance.free()
		return null
	var body: Body = instance
	if check_space:
		var shape := body.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if not shape or not shape.shape or (in_hand and not body.grabbable):
			body.free()
			return null
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape.shape
		query.transform = pose * shape.transform
		if not _container.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			body.free()
			return null
	body.name = key
	body.persistent_id = key
	body.transform = _container.global_transform.affine_inverse() * pose
	_container.add_child(body)
	_sync.register_body(body)
	_types[key] = kind
	return body

func _carry(player: CharacterBody3D, body: Body) -> bool:
	var cam := _view(player)
	if not cam or cam.global_position.distance_to(body.global_position) > REACH + 0.6: return false
	var destination := cam.global_position - cam.global_basis.z.normalized() * HOLD_DISTANCE
	var ray := PhysicsRayQueryParameters3D.create(cam.global_position, body.global_position, 0xffffffff, [player.get_rid(), body.get_rid()])
	if not player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(): return false
	# The solver still handles walls; never teleport a held object through them.
	body.sleeping = false
	body.linear_velocity = ((destination - body.global_position) * 14.0 + Vector3.UP * 0.16).limit_length(12.0)
	body.angular_velocity *= 0.8
	return true

func _hold(id: int, body: Body) -> void:
	_hands[id] = body.persistent_id
	body.held_by = id
	var actor := _actor(id)
	if actor: body.add_collision_exception_with(actor)

func _release(id: int) -> void:
	var body := held_item(id)
	if body:
		body.held_by = 0
		var actor := _actor(id)
		if actor: body.remove_collision_exception_with(actor)
		if not body.freeze:
			body.linear_velocity = Vector3.ZERO
			body.sleeping = false
	_hands.erase(id)

func _disconnected(id: int) -> void:
	_pending.erase(id)
	_last_action.erase(id)
	if _sync and _hands.has(id):
		_release(id)
		if _connected() and multiplayer.is_server(): _sync.publish_items.call_deferred()

func despawn(body: Body) -> bool:
	if not _sync or not multiplayer.is_server() or not body or not _types.has(body.persistent_id): return false
	_remove(body.persistent_id)
	_sync.publish_items()
	return true

func _remove(key: String) -> void:
	var body: Body = _sync.bodies.get(key)
	if body:
		if body.held_by: _release(body.held_by)
		_container.remove_child(body)
		body.queue_free()
	_types.erase(key)

func manifest(saving := false) -> Dictionary:
	var types := {}
	for key in _types:
		if _sync.bodies.has(key) and (not saving or _sync.bodies[key].persist): types[key] = _types[key]
	return {"types": types, "hands": {} if saving else _hands.duplicate()}

func reconcile(info: Dictionary, states: Dictionary) -> void:
	var types: Dictionary = info.get("types", {})
	var hands: Dictionary = info.get("hands", {})
	for key in _types.keys():
		if types.get(key) != _types[key]: _remove(key)
	for key in types:
		if not _sync.bodies.has(key) and states.has(key):
			var data = states[key]
			if data is Array and data.size() == 4 and data[0] is Transform3D and data[0].is_finite():
				_instantiate(types[key], key, data[0], false, false)
	for id in _hands.keys():
		if hands.get(id) != _hands[id]: _release(id)
	for id in hands:
		if not _hands.has(id) and _sync.bodies.has(hands[id]): _hold(id, _sync.bodies[hands[id]])
