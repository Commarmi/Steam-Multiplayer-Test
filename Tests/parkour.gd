extends SceneTree

const Parkour = preload("res://Games/3D Shooter/Player/Parkour.gd")
const DT := 1.0 / 60.0
const F := Vector3.FORWARD

class Runner extends CharacterBody3D:
	var gravity := 9.8
	var head := Node3D.new()

var body := Runner.new()
var motor := Parkour.new()
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", label, " state=", motor.state, " v=", body.velocity)

func block(center: Vector3, size: Vector3) -> void:
	var wall := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	wall.add_child(collider)
	wall.position = center
	root.add_child(wall)

func step(wish := Vector3.ZERO, sprint := false, press := false, held := false, slide := false) -> void:
	await physics_frame
	motor.tick(body, wish, sprint, press, held, slide, DT)
	body.move_and_slide()
	motor.after_move(body)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	block(Vector3.DOWN * 0.5, Vector3(100, 1, 100))
	var collider := CollisionShape3D.new()
	collider.shape = CylinderShape3D.new()
	body.add_child(collider)
	body.add_child(body.head)
	body.position.y = 1.01
	root.add_child(body)
	for i in 10: await step()
	check(body.is_on_floor() and motor.state == 0, "settle")
	for i in 27: await step(F)
	check(motor.state == 1 and body.position.z < -2 and is_equal_approx(-body.velocity.z, 5), "walk")
	for i in 8: await step(F, true)
	check(motor.state == 2 and is_equal_approx(-body.velocity.z, 8), "sprint")
	for i in 55: await step()
	check(motor.state == 0 and body.velocity.is_zero_approx(), "stop")
	for i in 8: await step(F, true)
	for i in 12: await step(Vector3.ZERO, false, false, false, true)
	check(motor.state == 5 and -body.velocity.z > 6 and -body.velocity.z < 8, "slide coasts")
	await step(F, true)
	check(motor.state == 2, "release slide")
	for i in 8: await step(F, true)
	await step(F, true, true, true)
	check(motor.state == 3 and body.velocity.y >= 4.8 and -body.velocity.z >= 8, "launch")
	await step(Vector3.RIGHT, true, false, true)
	check(body.velocity.x > 0 and -body.velocity.z >= 8 and body.velocity.y < 4.8, "strafe while held")
	for i in 32: await step(Vector3.ZERO, false, false, true)
	check(motor.state == 4, "fall without automatic double jump")
	for i in 40:
		await step(Vector3.ZERO, false, false, true)
		if motor.state == 3: break
	check(motor.state == 3 and -body.velocity.z >= 8, "hop preserves momentum")
	await step()
	await step(F, false, true)
	check(motor.state == 8 and body.velocity.y >= 4.8, "double jump")
	await step()
	await step(F, false, true)
	check(body.velocity.y < 4.7, "no triple jump")
	body.gravity = 0
	var vy := body.velocity.y
	body.velocity.x = 15.99
	body.velocity.z = 0
	await step(F)
	check(body.velocity.y == vy and body.velocity.slide(Vector3.UP).length() < 16.001, "zero gravity and cap")
	body.head.rotation.y = -PI / 2
	for side in [-1, 1]:
		var z: float = side * 10.0
		block(Vector3(0, 10, z + side * 1.1), Vector3(80, 20, 1))
		body.position = Vector3(0, 10, z)
		body.velocity = Vector3.RIGHT * 8
		motor = Parkour.new()
		body.gravity = 9.8
		for i in 12: await step(Vector3.RIGHT, true)
		var expected := 6 if side < 0 else 7
		check(motor.state == expected and body.velocity.y > -1 and body.velocity.x >= 8, "wall %d" % side)
		if side < 0:
			await step(Vector3.RIGHT, true, true)
			check(motor.state == 3 and body.velocity.z > 3 and body.velocity.y >= 4.8, "wall jump")
			await step(Vector3.RIGHT, true)
			check(motor.state == 3 and body.velocity.z > 3, "wall jump cooldown")
		else:
			for i in 150:
				await step(Vector3.RIGHT, true)
				if motor.state != expected: break
			check(motor.state == 4, "wall timeout")
			for i in 8: await step(Vector3.RIGHT, true)
			check(motor.state == 4, "timeout cooldown")
	print("PARKOUR failures=", failures)
	quit(int(failures > 0))
