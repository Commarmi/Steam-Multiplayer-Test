extends RefCounted

# Orden compartido con la animación y la red.
enum { IDLE, WALK, SPRINT, JUMP, FALL, SLIDE, WALL_LEFT, WALL_RIGHT, DOUBLE_JUMP }

const WALK_SPEED := 5.0
const SPRINT_SPEED := 8.0
const MAX_SPEED := 16.0

const JUMP_SPEED := 4.8

const WALL_DURATION := 1.5
const WALL_COOLDOWN := 0.35
const WALL_REACH := 0.85

var _wall_side := 0
var _wall_time := 0.0
var _cooldown := 0.0
var _double_used := false
var state: int = IDLE

# Acelerar solo la componente en la dirección solicitada.
func _accelerate(v: Vector3, wish: Vector3, target: float, gain: float) -> Vector3:
	var remaining := target - v.dot(wish)
	return (v + wish * clampf(remaining, 0.0, gain)).limit_length(MAX_SPEED)

func tick(body: CharacterBody3D, wish: Vector3, sprint: bool, jump_pressed: bool, jump_held: bool, slide: bool, delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	var v := Vector3(body.velocity.x, 0, body.velocity.z)
	var speed := SPRINT_SPEED if sprint else WALK_SPEED
	var grounded := body.is_on_floor() and body.velocity.y <= 0.0
	if grounded:
		_double_used = false
		_wall_side = 0
		_wall_time = 0.0
		_cooldown = 0.0
		if jump_pressed or jump_held:
			state = JUMP
		elif slide and v.length() >= (2.0 if state == SLIDE else 6.0):
			state = SLIDE
		else:
			state = SPRINT if sprint else WALK
	if grounded and state == JUMP:
		body.velocity.y = JUMP_SPEED
		v = _accelerate(v, wish, speed, 120.0 * delta)
	elif grounded and state == SLIDE:
		v = v.move_toward(Vector3.ZERO, 3.0 * delta)
	elif grounded:
		v = v.move_toward(Vector3.ZERO, maxf(18.0, v.length() * 9.0) * delta)
		# Arranque inmediato: conservar el recorrido por tick sobre escalones.
		if v.is_zero_approx() or body.is_on_wall():
			v = wish * speed
		else:
			v = _accelerate(v, wish, speed, 120.0 * delta).limit_length(speed)
	else:
		var normal := _wall_normal(body, wish, v)
		if not normal.is_zero_approx():
			_wall_time += delta
			var along := wish.slide(normal).normalized()
			v = along * clampf(v.dot(along), SPRINT_SPEED, MAX_SPEED)
			if jump_pressed:
				v = (v + normal * 6.0).limit_length(MAX_SPEED)
				body.velocity.y = JUMP_SPEED
				_double_used = false
				_end_wall()
			else:
				body.velocity.y = maxf(body.velocity.y, -1.5) - body.gravity * 0.2 * delta
		else:
			_end_wall()
			v = _accelerate(v, wish, speed, 18.0 * delta)
			if jump_pressed and not _double_used:
				_double_used = true
				body.velocity.y = JUMP_SPEED
			else:
				body.velocity.y -= body.gravity * delta
	body.velocity.x = v.x
	body.velocity.z = v.z

func after_move(body: CharacterBody3D) -> void:
	if not body.is_on_floor():
		if _wall_side != 0:
			state = _wall_side
		elif body.velocity.y <= 0:
			state = FALL
		else:
			state = DOUBLE_JUMP if _double_used else JUMP
	elif Vector2(body.velocity.x, body.velocity.z).is_zero_approx():
		state = IDLE
	else:
		if state not in [SLIDE, SPRINT, WALK]: state = WALK

func _end_wall() -> void:
	if _wall_side != 0:
		_wall_side = 0
		_wall_time = 0.0
		_cooldown = WALL_COOLDOWN

func _wall_normal(body: CharacterBody3D, wish: Vector3, v: Vector3) -> Vector3:
	if _cooldown > 0 or _wall_time >= WALL_DURATION or v.dot(wish) < WALK_SPEED:
		return Vector3.ZERO
	var view: Basis = body.head.global_basis
	if wish.dot(-view.z) < 0.5:
		return Vector3.ZERO
	var origin := body.global_position
	var space := body.get_world_3d().direct_space_state
	for side in [-1, 1]:
		var ray: Vector3 = view.x * side
		var query := PhysicsRayQueryParameters3D.create(origin, origin + ray * WALL_REACH,
			body.collision_mask, [body.get_rid()])
		var hit := space.intersect_ray(query)
		if hit.is_empty() or not hit.collider is StaticBody3D:
			continue
		var normal: Vector3 = hit.normal
		if absf(normal.y) > 0.15 or normal.dot(ray) > -0.7 or absf(normal.dot(wish)) > 0.75:
			continue
		_wall_side = WALL_LEFT if side < 0 else WALL_RIGHT
		return normal.slide(Vector3.UP).normalized()
	return Vector3.ZERO
