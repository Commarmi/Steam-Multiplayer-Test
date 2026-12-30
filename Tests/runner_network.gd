extends Node
# Solo en copia de pruebas: registrar como autoload RunnerProbe después de NetworkManager.
var seen := {}
var done := false
var other_done := false

@rpc("any_peer", "reliable")
func report(states: Dictionary):
	print("REMOTE ", multiplayer.get_remote_sender_id(), " verified ", states)
	other_done = true

func _ready():
	get_tree().create_timer(18).timeout.connect(func(): print("FAIL timeout ",seen); get_tree().quit(1))
	await get_tree().create_timer(0.35).timeout
	if not NetworkManager.debug_child:
		var err := NetworkManager.start_local_debug()
		if err != "": print(err); get_tree().quit(1); return
	while not NetworkManager.match_world or NetworkManager.match_world.get_node("Players").get_child_count() < 2:
		await get_tree().physics_frame
	var me
	for actor in NetworkManager.match_world.get_node("Players").get_children():
		if actor.is_multiplayer_authority(): me = actor
	if not me.has_node("Avatar") or me.get("motion_state") == null:
		print("FAIL missing player avatar or state")
		get_tree().quit(1)
		return
	if InputMap.action_get_events("slide")[0].physical_keycode != KEY_SHIFT or InputMap.action_get_events("Control")[0].physical_keycode != KEY_CTRL:
		print("FAIL keys")
		get_tree().quit(1)
		return
	me.global_position = Vector3(5 if NetworkManager.debug_child else 7,1.3,1)
	me.head.global_rotation.y = PI
	me.velocity = Vector3.ZERO
	await get_tree().create_timer(0.58).timeout
	Input.action_press("Arriva")
	await get_tree().create_timer(0.35).timeout
	Input.action_press("Control")
	await get_tree().create_timer(0.42).timeout
	Input.action_press("slide")
	await get_tree().create_timer(0.32).timeout
	Input.action_release("slide")
	Input.action_press("Espacio")
	await get_tree().create_timer(0.1).timeout
	Input.action_release("Espacio")
	Input.action_release("Arriva")
	Input.action_release("Control")
	await get_tree().create_timer(0.18).timeout
	Input.action_press("Espacio")
	await get_tree().create_timer(0.12).timeout
	Input.action_release("Espacio")
	await get_tree().create_timer(1.3).timeout
	for side in [-1,1]:
		var wall := StaticBody3D.new()
		wall.collision_layer = 2
		var col := CollisionShape3D.new()
		col.shape = BoxShape3D.new()
		col.shape.size = Vector3(1,20,40)
		wall.add_child(col)
		var start := Vector3(50*side, 8, 0)
		wall.position = start + Vector3.RIGHT * side * 1.1
		add_child(wall)
		me.global_position = start
		me.velocity = Vector3.FORWARD * 8
		me.head.global_rotation.y = 0
		Input.action_press("Arriva")
		await get_tree().create_timer(0.6).timeout
		Input.action_release("Arriva")
		wall.queue_free()
		await get_tree().create_timer(0.55).timeout

func _process(_delta):
	if done or not is_instance_valid(NetworkManager.match_world): return
	for actor in NetworkManager.match_world.get_node("Players").get_children():
		if not actor.has_node("Avatar"): continue
		var avatar = actor.get_node("Avatar")
		if actor.is_multiplayer_authority():
			if avatar.visible: print("FAIL local avatar"); get_tree().quit(1)
			continue
		var anim = avatar.get_node("Pose/Runner/AnimationPlayer")
		var s = actor.motion_state
		var expected := {0:"Idle",2:"Run",5:"Crouch",3:"Jump",4:"Jump",1:"Walk",6:"Run",7:"Run",8:"Jump"}
		if s == 5 and actor.head.position.y > 0.41: continue
		if avatar._state == s and expected.has(s) and avatar.visible and anim.assigned_animation == expected[s] and anim.current_animation_position > 0.015 and (s != 2 or actor.motion_speed > 6): seen[s] = anim.assigned_animation
		if seen.size() == expected.size():
			done = true
			report.rpc(seen)
			while not other_done: await get_tree().process_frame
			print("PASS BOTH ",seen)
			await get_tree().create_timer(0.45 if NetworkManager.debug_child else 0.9).timeout
			get_tree().quit()
