extends Node

func tap(code: Key) -> void:
	# El servidor limita las órdenes por reloj real incluso con --fixed-fps.
	OS.delay_msec(90)
	for down in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		await get_tree().physics_frame
		await get_tree().physics_frame

func _ready() -> void:
	if InputMap.action_get_events("spawn_cube")[0].physical_keycode != KEY_C or InputMap.action_get_events("grab_item")[0].physical_keycode != KEY_Q:
		printerr("FAIL: physical key bindings")
		get_tree().quit(1)
		return
	print("PASS: C/Q key bindings")
	var scene := load("res://Games/3D Shooter/Root3DGame.tscn") as PackedScene
	var slot := "cycle_" + str(Time.get_ticks_usec())
	var location := Vector3(21, 33, 5)
	var key := ""
	var saved_pos := Vector3.ZERO
	for stage in 2:
		var world := scene.instantiate()
		var sync = world.get_node("PhysicsSync")
		sync.slot = slot
		sync.autosave_seconds = 0.1
		add_child(world)
		var box = world.get_node("RigidBody3D")
		if stage == 0:
			var player = world.get_node("Players").get_child(0)
			player.global_position = Vector3(0, 40, 0)
			player.gravity = 0.0
			await tap(KEY_C)
			await get_tree().create_timer(0.2).timeout
			var item = ItemSpawner.held_item()
			if not item:
				printerr("FAIL: create with real player input")
				get_tree().quit(1)
				return
			print("PASS: real player spawn input")
			key = item.persistent_id
			item.gravity_scale = 0.0 # No perder el objetivo al esperar el enfriamiento en el aire.
			await tap(KEY_Q)
			await get_tree().create_timer(0.08).timeout
			if ItemSpawner.held_item():
				printerr("FAIL: Q drop")
				get_tree().quit(1)
				return
			await tap(KEY_Q)
			await get_tree().create_timer(0.15).timeout
			if ItemSpawner.held_item() != item:
				printerr("FAIL: Q regrab")
				get_tree().quit(1)
				return
			print("PASS: Q drop and regrab")
			var before: Vector3 = item.global_position
			player.head.rotate_y(0.8)
			box.gravity_scale = 0
			box.global_position = location
			box.sleeping = true
			sync.store.put_section("inventory", {"test": 11})
			await get_tree().create_timer(0.35).timeout
			if not FileAccess.file_exists(sync.store.path):
				printerr("FAIL: autosave")
				get_tree().quit(1)
				return
			print("PASS: autosave")
			saved_pos = item.global_position
			if before.distance_to(saved_pos) < 0.7:
				printerr("FAIL: held item follows view")
				get_tree().quit(1)
				return
			print("PASS: held item follows view")
			location += Vector3.RIGHT
			box.global_position = location
		else:
			if not sync.bodies.has(key) or not sync.bodies[key].global_position.is_equal_approx(saved_pos) or ItemSpawner.held_item():
				printerr("FAIL: dynamic cube restore")
				get_tree().quit(1)
				return
			print("PASS: restored cube with empty hands")
			if not box.global_position.is_equal_approx(location) or sync.store.section("inventory").get("test") != 11:
				printerr("FAIL: scene reload ", box.global_position)
				get_tree().quit(1)
				return
			print("PASS: restore after closing real scene")
		var path: String = sync.store.path
		remove_child(world)
		world.free()
		if stage == 1:
			for suffix in ["", ".bak"]: DirAccess.remove_absolute(path + suffix)
		await get_tree().process_frame
	get_tree().quit()
