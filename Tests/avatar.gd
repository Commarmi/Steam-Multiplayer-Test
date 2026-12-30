extends SceneTree

const AVATAR := "res://Games/3D Shooter/Player/Avatar/Avatar.tscn"

func _initialize() -> void:
	check.call_deferred()

func check() -> void:
	if not ResourceLoader.exists(AVATAR):
		push_error("Missing avatar scene")
		quit(1)
		return
	var parent := Node3D.new()
	root.add_child(parent)
	parent.rotation.y = -1.4
	var body = load(AVATAR).instantiate()
	parent.add_child(body)
	if not body.find_child("characterLargeMale",true,false) or body.find_child("Visor",true,false):
		printerr("FAIL expected Large without visor")
		quit(1)
		return
	body.present(0, 0.0, 0.0, true, 1)
	assert(not body.visible)
	body.present(0, 0.0, 0.6, false, 1)
	assert(body.visible and body.global_basis.is_equal_approx(Basis(Vector3.UP, 0.6)))
	var players := parent.find_children("*", "AnimationPlayer", true, false)
	assert(players.size() == 1, "No animated character")
	var player: AnimationPlayer = players[0]
	var expected := ["Idle", "Walk", "Run", "Jump", "Jump", "Crouch", "Run", "Run", "Jump"]
	for state in expected.size():
		body.present(state, 6.0, 0.0, false, 2)
		assert(body.clip == expected[state] and player.assigned_animation == body.clip)
		player.advance(0.12)
		var cursor := player.current_animation_position
		body.present(state, 6.0, 0.0, false, 2)
		assert(cursor > 0 and is_equal_approx(cursor, player.current_animation_position))
	var pose: Node3D = body.get_node("Pose")
	body.present(6, 8, 0, false, 1)
	for frame in 15:
		await process_frame
	var left := pose.rotation.z
	body.present(7, 8, 0, false, 2)
	for frame in 15:
		await process_frame
	assert(left * pose.rotation.z < -0.05, "Expected opposing wall banks")
	var face = body.find_children("*", "BoneAttachment3D", true, false)
	assert(face.size() == 1 and face[0].bone_name == "Head")
	body.present(0, 0, 0, false, 1)
	for frame in 30:
		await process_frame
	var eye: Node3D = face[0].get_node("EyeLeft")
	assert(eye.global_position.z < -0.15 and eye.global_position.y > 0.4)
	var rig: Skeleton3D = face[0].get_parent()
	body.present(5, 9, 0, false, 1)
	for frame in 35:
		await process_frame
	var foot := rig.get_bone_global_pose(rig.find_bone("LeftFoot")).origin
	var hips := rig.get_bone_global_pose(rig.find_bone("Hips")).origin
	assert(foot.z - hips.z > 0.85, "Slide should kick the front boot forward")
	var boot_height: float = body.to_local(rig.to_global(foot)).y
	assert(boot_height < -0.75 and boot_height > -1.02, "Sliding boot height: %s" % boot_height)
	print("PASS avatar")
	quit()
