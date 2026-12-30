extends Node3D

var failed := false
var player: Player3D

func check(ok: bool, label: String):
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok

func block(center: Vector3, size: Vector3):
	var body := StaticBody3D.new()
	body.collision_layer = 2
	body.position = center
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	add_child(body)

func place(at: Vector3):
	if player: player.queue_free()
	player = preload("res://Games/3D Shooter/Player/Player.tscn").instantiate()
	player.position = at
	add_child(player)
	player.head.global_rotation.y = -PI / 2
	for i in 25: await get_tree().physics_frame

func traverse(run: bool, descending: bool, diagonal := false):
	await place(Vector3(6.82, 2.7, -1.7) if descending else Vector3(-1.5, 1.1, -2.7))
	if diagonal: player.head.global_rotation.y -= 0.22
	var action := "Abajo" if descending else "Arriva"
	Input.action_press(action)
	if run: Input.action_press("Control")
	var air := 0
	var peak := 0.0
	var steps := 0
	while steps < 180 and (player.position.x > -1.35 if descending else player.position.x < 6.75):
		var y: float = player.camera.global_position.y
		await get_tree().physics_frame
		peak = maxf(peak, absf(player.camera.global_position.y - y))
		if not player.is_on_floor(): air += 1
		steps += 1
	Input.action_release(action)
	Input.action_release("Control")
	var reached := player.position.y < 1.05 if descending else player.position.y > 2.47
	check(reached and steps < (71 if run else 110) and air == 0 and peak < 0.09,
		"stairs run=%s down=%s diagonal=%s ticks=%d air=%d camera=%.3f end=%s" % [run,descending,diagonal,steps,air,peak,player.position])

func _ready():
	var map := preload("res://Games/3D Shooter/Root3DGame.tscn").instantiate()
	var stairs := map.get_node("Escalera")
	map.remove_child(stairs)
	map.free()
	stairs.position = Vector3(0,0.5,0)
	add_child(stairs)
	block(Vector3(0,-0.5,0), Vector3(40,1,40))
	await traverse(false,false)
	await traverse(true,false)
	await traverse(true,true)
	await traverse(false,false,true)
	block(Vector3(1,0.4,5),Vector3(2,0.8,3))
	block(Vector3(1,0.15,10),Vector3(2,0.3,3))
	block(Vector3(0,2.25,10),Vector3(5,0.3,3))
	for z in [5,10]:
		await place(Vector3(-2,1.05,z))
		Input.action_press("Arriva")
		for i in 45: await get_tree().physics_frame
		Input.action_release("Arriva")
		check(player.position.x < -0.3 and player.position.y < 1.11, "blocked lane %d" % z)
	await place(Vector3(-2,1.05,0))
	await get_tree().process_frame
	Input.action_press("Espacio")
	await get_tree().physics_frame
	check(Input.is_action_just_pressed("Espacio") and player.is_on_floor(), "jump starts grounded")
	await get_tree().physics_frame
	Input.action_release("Espacio")
	check(player.position.y > 1.04 and not player.is_on_floor(), "jump on input tick")
	for i in 75: await get_tree().physics_frame
	check(player.is_on_floor() and player.position.y < 1.02, "land after jump")
	block(Vector3(1,0.16,15), Vector3(2,0.32,3))
	await place(Vector3(-2,1.05,15))
	Input.action_press("Arriva")
	for i in 27: await get_tree().physics_frame
	Input.action_release("Arriva")
	check(player.is_on_floor() and player.position.y > 1.31, "32 cm step")
	for i in 55: await get_tree().physics_frame
	check(player.velocity.is_zero_approx() and player.is_on_floor(), "stop without drifting")
	# Subir pegado a una pared aunque se mantenga dirección hacia ella.
	block(Vector3(0, 1.5, 16.5), Vector3(12, 3, 1))
	await place(Vector3(-2, 1.05, 15.45))
	player.head.global_rotation.y -= 0.4
	Input.action_press("Arriva")
	for i in 36: await get_tree().physics_frame
	Input.action_release("Arriva")
	check(player.position.x > 0.3 and player.position.y > 1.31 and player.position.z < 15.51, "step beside wall %s" % player.position)
	var ramp := StaticBody3D.new()
	ramp.collision_layer = 2
	ramp.position = Vector3(0,0.45,-10)
	ramp.rotation.z = deg_to_rad(15)
	var slope := CollisionShape3D.new()
	slope.shape = BoxShape3D.new()
	slope.shape.size = Vector3(5,0.2,3)
	ramp.add_child(slope)
	add_child(ramp)
	await place(Vector3(-3,1.05,-10))
	Input.action_press("Arriva")
	for i in 50: await get_tree().physics_frame
	Input.action_release("Arriva")
	check(player.position.y > 1.7 and player.is_on_floor(), "walkable slope")
	get_tree().quit(int(failed))
