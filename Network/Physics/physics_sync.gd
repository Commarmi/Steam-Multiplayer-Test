extends Node
## Only the host simulates. Reliable checkpoints include sleeping bodies.
const Body = preload("res://Network/Physics/network_body.gd")
const Store = preload("res://Network/Persistence/save_store.gd")
@export var slot := "world"
@export_range(1, 60) var send_hz := 20
@export_range(0.25, 10.0) var checkpoint_seconds := 2.0
@export var autosave_seconds := 30.0
var bodies := {}
var store: Store
var _host := false
var _peer: MultiplayerPeer
var _clients := {}
var _asleep := {}
var _sequence := 0
var _send := 0.0
var _check := 0.0
var _save := 0.0
var _received := false
var _retry := 0.0

func _ready() -> void:
	if NetworkManager.local_debug: slot = "debug_local"
	for body in get_parent().find_children("*", "RigidBody3D", true, false):
		if body is Body: register_body(body)
	multiplayer.peer_disconnected.connect(func(id): _clients.erase(id))
	ItemSpawner.bind_world(self)
	_configure_peer(true)

func register_body(body: Body) -> void:
	var key := body.persistent_id
	if key.is_empty() or bodies.has(key):
		push_error("Missing or duplicate physics ID: " + key)
		return
	bodies[key] = body
	body.tree_exiting.connect(func():
		bodies.erase(key)
		_asleep.erase(key))

func _configure_peer(initial: bool) -> void:
	if not initial: ItemSpawner.reset_hands()
	_peer = multiplayer.multiplayer_peer
	_host = multiplayer.is_server()
	_clients.clear()
	_received = false
	_retry = 0.0
	for b in bodies.values():
		b.freeze = not _host
		b.last_tick = -1
		if _host and not b.last_state.is_empty(): b.restore(b.last_state)
	if _host:
		# During handoff keep the replicated world, not a local unrelated save.
		store = Store.new(slot if initial else slot + "_migrated")
		if initial: restore_world()
		else: store.load_disk()
	else: store = null

func _physics_process(delta: float) -> void:
	var peer := multiplayer.multiplayer_peer
	if not peer or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED: return
	if peer != _peer: _configure_peer(false)
	if not _host:
		_retry -= delta
		if _retry <= 0.0:
			_request_full.rpc_id(1)
			_retry = checkpoint_seconds * 2.0 if _received else 0.75
		return
	_save += delta
	if autosave_seconds > 0 and _save >= autosave_seconds:
		_save = 0.0
		if not save_world(): push_warning("Could not autosave " + slot)
	if _clients.is_empty(): return
	_send += delta
	_check += delta
	if _check >= checkpoint_seconds:
		_check = 0.0
		_broadcast(true)
	elif _send >= 1.0 / send_hz:
		_send = fmod(_send, 1.0 / send_hz)
		_broadcast(false)

func _snapshot(full: bool, saving := false) -> Dictionary:
	var data := {}
	for key in bodies:
		var b: Body = bodies[key]
		if saving and not b.persist: continue
		if not full:
			if b.sleeping and _asleep.get(key, false): continue
			_asleep[key] = b.sleeping
		data[key] = b.capture()
	return data

func publish_items() -> void:
	if _host and is_inside_tree() and not _clients.is_empty(): _broadcast(true)

func _broadcast(full: bool) -> void:
	var data := _snapshot(full)
	if data.is_empty() and not full: return
	_sequence += 1
	for id in _clients:
		if full: _checkpoint.rpc_id(id, _sequence, data, ItemSpawner.manifest())
		else: _motion.rpc_id(id, _sequence, data)

@rpc("any_peer", "call_remote", "reliable")
func _request_full() -> void:
	if not _host: return
	var id := multiplayer.get_remote_sender_id()
	var now := Time.get_ticks_msec()
	if now - _clients.get(id, -1000) < 500: return
	_clients[id] = now
	_sequence += 1
	_checkpoint.rpc_id(id, _sequence, _snapshot(true), ItemSpawner.manifest())

@rpc("authority", "call_remote", "reliable")
func _checkpoint(tick: int, states: Dictionary, items: Dictionary) -> void:
	if _host: return
	ItemSpawner.reconcile(items, states)
	_received = true
	_retry = checkpoint_seconds * 2.0
	_apply(tick, states)

@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _motion(tick: int, states: Dictionary) -> void:
	_apply(tick, states)

func _apply(tick: int, states: Dictionary) -> void:
	if _host: return
	for key in states:
		if bodies.has(key): bodies[key].receive(tick, states[key])

func save_world() -> bool:
	if not _host or store == null: return false
	store.put_section("physics", _snapshot(true, true))
	store.put_section("dynamic_items", ItemSpawner.manifest(true))
	return store.commit()

func restore_world() -> bool:
	if not _host or not store.load_disk(): return false
	var data := store.section("physics")
	ItemSpawner.reconcile(store.section("dynamic_items"), data)
	for key in data:
		if bodies.has(key) and bodies[key].persist and bodies[key].valid(data[key]):
			bodies[key].restore(data[key])
	_asleep.clear()
	_check = checkpoint_seconds
	return true

func _exit_tree() -> void:
	if _host and autosave_seconds > 0.0 and not save_world():
		push_warning("Could not save " + slot)
	ItemSpawner.unbind_world(self)
