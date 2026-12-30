extends SceneTree

func _initialize():
	run.call_deferred()

func toggle():
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = KEY_F5
		event.physical_keycode = KEY_F5
		event.pressed = down
		Input.parse_input_event(event)
		for i in 6: await physics_frame

func run():
	var world = load("res://Games/3D Shooter/Root3DGame.tscn").instantiate()
	world.get_node("PhysicsSync").slot = "cam_test_" + str(Time.get_ticks_usec())
	world.get_node("PhysicsSync").autosave_seconds = 0
	root.add_child(world)
	var player = world.get_node("Players").get_child(0)
	player.global_position = Vector3(7,1.2,5)
	player.head.global_rotation.y = PI
	for i in 32: await physics_frame
	assert(player.camera.current and not player.get_node("Avatar").visible)
	await toggle()
	var cam := root.get_camera_3d()
	if cam == player.camera or not player.get_node("Avatar").visible:
		printerr("FAIL F5")
		quit(1)
		return
	assert(cam.global_position.distance_to(player.global_position)>2.0)
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		var err := root.get_texture().get_image().save_png("user://third.png")
		if err != OK: quit(1); return
	Input.action_press("Arriva")
	var start := cam.global_position
	for i in 24: await physics_frame
	Input.action_release("Arriva")
	assert(cam.global_position.z > start.z + 1.4)
	var wall := StaticBody3D.new()
	wall.collision_layer = 2
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(6,5,0.2)
	wall.add_child(shape)
	wall.position = player.global_position + Vector3.FORWARD * 1.7
	root.add_child(wall)
	for i in 10: await physics_frame
	assert(cam.global_position.z > wall.global_position.z + 0.1)
	await toggle()
	assert(player.camera.current and not player.get_node("Avatar").visible)
	print("PASS F5 local follow collision return")
	quit()
