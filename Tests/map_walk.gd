extends SceneTree

## Ejecutar con --headless --fixed-fps 60 --script res://Tests/map_walk.gd [-- sprint].
var actor
var failed := 0
var routes := 0

func _initialize():
	run.call_deferred()

func walk(label: String, start: Vector3, finish: Vector3):
	routes += 1
	actor.global_position = start
	actor.velocity = Vector3.ZERO
	var dir := (finish-start) * Vector3(1,0,1)
	var distance := dir.length()
	dir = dir.normalized()
	actor.head.global_rotation.y = atan2(-dir.x,-dir.z)
	for i in 35: await physics_frame
	var initial: Vector3 = actor.global_position
	Input.action_press("Arriva")
	var stuck := 0
	var ticks := 0
	for i in int(distance*19)+25:
		var prev: Vector3 = actor.global_position
		await physics_frame
		ticks += 1
		if (actor.global_position-initial).dot(dir) >= distance-0.04: break
		stuck = stuck+1 if (actor.global_position-prev).dot(dir)<0.003 else 0
		if stuck >= 10 or actor.global_position.y < -2: break
	Input.action_release("Arriva")
	var end: Vector3 = actor.global_position
	var ok: bool = Vector2(end.x-finish.x,end.z-finish.z).length() < 0.35 and (end-initial).dot(dir) >= distance-0.04 and absf(end.y-finish.y)<0.4 and actor.is_on_floor()
	if not ok:
		failed += 1
		var hits := []
		for i in actor.get_slide_collision_count():
			var hit = actor.get_slide_collision(i)
			hits.append([hit.get_collider().name,hit.get_normal()])
		print("FAIL ",label,initial," -> ",end," ",hits)
	else: print("PASS ",label," ",ticks," ",end)

func run():
	var world = load("res://Games/3D Shooter/Root3DGame.tscn").instantiate()
	var sync = world.get_node("PhysicsSync")
	sync.slot = "walk_" + str(Time.get_ticks_usec())
	sync.autosave_seconds = 0
	root.add_child(world)
	actor = world.get_node("Players").get_child(0)
	for i in 90: await physics_frame
	if OS.get_cmdline_user_args().has("sprint"): Input.action_press("Control")
	for x in [-2, 0, 3, 5, 7, 9, 12, 14, 17]:
		await walk("larga+", Vector3(x,1.3,14.99), Vector3(x,4.71,27))
		await walk("larga-", Vector3(x,4.9,27), Vector3(x,1.12,15))
	for x in [-1,0,1]:
		await walk("corta+",Vector3(x,1.3,3.8),Vector3(x,4.13,12))
		await walk("corta-",Vector3(x,4.3,12),Vector3(x,1.12,3.8))
	for x in [2.4,3.2,3.9]:
		await walk("retorno",Vector3(x,4.4,12.9),Vector3(x,7.19,3.7))
	for z in [-3.8,-3,-2,-1,0,0.4]:
		await walk("escalera+",Vector3(13,1.3,z),Vector3(22.1,2.62,z))
		await walk("escalera-",Vector3(22.1,2.8,z),Vector3(13,1.12,z))
	for x in [-12.7,-12,-11.3]:
		await walk("puente",Vector3(x,4.8,30),Vector3(x,7.25,12))
	for z in [-3,-2,-1]:
		await walk("superior",Vector3(-12,7.5,z),Vector3(5,15.48,z))
	for z in [3.1,4.0,5.1]:
		await walk("pasarela+", Vector3(-14,7.5,z),Vector3(3,7.19,z))
		await walk("pasarela-", Vector3(3,7.5,z),Vector3(-14,7.25,z))
	for z in [28.6,29.8,30.4]:
		await walk("union+",Vector3(-11,4.9,z),Vector3(4,4.71,z))
		await walk("union-",Vector3(4,4.9,z),Vector3(-11,4.57,z))
	for x in [-12.7,-12,-11.3]:
		await walk("puente inverso",Vector3(x,7.5,12),Vector3(x,4.57,30))
	for z in [-3,-2,-1]:
		await walk("superior inversa",Vector3(5,15.7,z),Vector3(-12,7.25,z))
	for x in [2.4,3.2,3.9]:
		await walk("retorno inverso",Vector3(x,7.5,3.7),Vector3(x,4.13,12.9))
	for x in [5,6,7,8,13,14]:
		await walk("desde inicio",Vector3(x,1.4,0),Vector3(x,4.71,27))
	for sign_dir in [-1,1]:
		await walk("larga diagonal", Vector3(7+4*sign_dir,4.9,27),Vector3(7-4*sign_dir,1.12,15))
		await walk("escalera diagonal",Vector3(13,1.3,-1.7+1.6*sign_dir),Vector3(22.1,2.62,-1.7-1.6*sign_dir))
		await walk("puente diagonal",Vector3(-12+0.8*sign_dir,7.5,12),Vector3(-12-0.8*sign_dir,4.57,30))
		await walk("superior diagonal",Vector3(5,15.7,-2+sign_dir),Vector3(-12,7.25,-2-sign_dir))
	var path: String = sync.store.path
	Input.action_release("Control")
	world.free()
	for suffix in ["", ".bak"]: DirAccess.remove_absolute(path+suffix)
	print("WALK routes=",routes," failures=",failed)
	quit(int(failed>0))
