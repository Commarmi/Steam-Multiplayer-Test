extends Node

# Run this scene with --headless, first with -- host then -- client.
const SLOT = "test_network_physics"
var net := ENetMultiplayerPeer.new()
var server := false
var world
var box
var sync
var port := 24689

func check(condition: bool, label: String) -> bool:
	if not condition:
		printerr("FAIL: ", label)
		get_tree().quit(1)
	else:
		print("PASS: ", label)
	return condition

func _ready():
	var args := OS.get_cmdline_user_args()
	if not (args.has("host") or args.has("client")):
		printerr("Expected -- host or -- client")
		get_tree().quit(1)
		return
	# ENet tests must not trigger Steam lobby registration or migration.
	multiplayer.peer_connected.disconnect(NetworkManager._on_peer_connected)
	multiplayer.server_disconnected.disconnect(NetworkManager._on_server_disconnected)
	server = args.has("host")
	if args.size() > 1: port = int(args[1])
	get_tree().create_timer(24).timeout.connect(func(): check(false, "timeout"))
	var scene = load("res://Games/3D Shooter/Root3DGame.tscn")
	world = scene.instantiate()
	sync = world.get_node_or_null("PhysicsSync")
	if not check(sync != null, "physics manager in real game"): return
	box = world.get_node("RigidBody3D")
	sync.slot = SLOT + str(port)
	sync.autosave_seconds = 0.0
	if server:
		net.set_bind_ip("127.0.0.1")
		if not check(net.create_server(port) == OK, "host listening"): return
	else:
		net.create_client("127.0.0.1", port)
	multiplayer.multiplayer_peer = net
	if not server: await multiplayer.connected_to_server
	# Test the production scene without the Steam player roster.
	world.set_script(null)
	add_child(world)
	var items = get_node_or_null("/root/ItemSpawner")
	if not check(items != null, "ItemSpawner autoload"): return
	if not check(box.has_method("request_push"), "push interface"): return
	if server:
		if not check(not box.freeze and sync.bodies.size() == 2, "host simulates both"): return
		box.gravity_scale = 0
		box.global_position = Vector3(15, 30, 0)
		box.sleeping = true
		await get_tree().physics_frame
		await get_tree().physics_frame
		var inventory := {"coins": 18, "items": ["apple"], "steam": 76561198234567891}
		sync.store.put_section("inventory", inventory)
		if not check(sync.save_world(), "save game"): return
		var other = sync.store.get_script().new(sync.slot)
		if not check(other.load_disk() and other.section("inventory") == inventory, "inventory roundtrip"): return
		box.global_position = Vector3.ZERO
		if not check(sync.restore_world() and box.global_position.is_equal_approx(Vector3(15,30,0)), "restore transform"): return
		if not check(sync.save_world() and sync.save_world(), "save rotation"): return
		var broken := FileAccess.open(sync.store.path, FileAccess.WRITE)
		broken.store_string("truncated")
		broken.close()
		if not check(sync.restore_world() and sync.store.section("inventory") == inventory and sync.save_world(), "backup recovery"): return
		multiplayer.peer_connected.connect(_make_actor)
		print("READY HOST")
	else:
		if not check(box.freeze and not sync.save_world(), "client is read only"): return
		await get_tree().create_timer(1.0).timeout
		if not check(box.global_position.distance_to(Vector3(15,30,0)) < 0.02, "late join sleeping body"): return
		if not check(box.last_state[3] and not box.blending, "resting before drift"): return
		var previous: int = box.last_tick
		box.global_position += Vector3(7,0,0)
		box.rotation.y += 1.0
		await get_tree().create_timer(3.0).timeout
		if not check(box.global_position.distance_to(Vector3(15,30,0)) < 0.02 and abs(box.rotation.y) < 0.02, "sleep drift repaired"): return
		if not check(box.last_tick > previous, "received host checkpoints"): return
		box.receive(box.last_tick - 1, [Transform3D.IDENTITY, Vector3.ZERO, Vector3.ZERO, false])
		if not check(box.global_position.x > 14.9, "reject stale state"): return
		box.request_push()
		await get_tree().create_timer(0.9).timeout
		if not check(box.global_position.x > 15.4, "live motion"): return
		var cube = load("res://Games/3D Shooter/Items/cube.tscn")
		items.spawn(cube, true)
		await get_tree().create_timer(0.45).timeout
		var item = items.held_item()
		if not check(item != null and item.freeze and sync.bodies.size() == 3, "client spawned held cube"): return
		var key: String = item.persistent_id
		items.spawn(cube, true)
		await get_tree().create_timer(0.3).timeout
		if not check(items.held_item() == item and sync.bodies.size() == 3, "no second cube"): return
		items.toggle_grab()
		await get_tree().create_timer(0.12).timeout
		if not check(items.held_item() == null, "dropped"): return
		items.toggle_grab()
		await get_tree().create_timer(0.3).timeout
		if not check(items.held_item() == item, "grab existing body"): return
		remove_item.rpc_id(1, key)
		await get_tree().create_timer(0.3).timeout
		if not check(not sync.bodies.has(key) and items.held_item() == null, "replicated despawn"): return
		finish.rpc_id(1)
		await get_tree().create_timer(0.25).timeout
		get_tree().quit()

func _make_actor(id: int):
	var actor := CharacterBody3D.new()
	actor.set_multiplayer_authority(id)
	world.add_child(actor)
	actor.add_to_group("physics_players")
	actor.global_position = Vector3(13.45,30,0)
	var head := Node3D.new()
	head.name = "Head"
	actor.add_child(head)
	var cam := Camera3D.new()
	cam.name = "CamaraPlayer"
	head.add_child(cam)

@rpc("any_peer", "reliable")
func remove_item(key: String):
	if server:
		var items = get_node("/root/ItemSpawner")
		if check(items.held_item(multiplayer.get_remote_sender_id()) == sync.bodies.get(key) and sync.bodies.has(key), "host assigned correct peer"):
			items.despawn(sync.bodies[key])

@rpc("any_peer", "reliable")
func finish():
	if server:
		print("PASS: client confirmed convergence")
		for suffix in ["", ".bak"]: DirAccess.remove_absolute(sync.store.path + suffix)
		get_tree().quit()
