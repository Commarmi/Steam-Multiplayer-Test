extends CharacterBody3D
class_name Player3D

const Parkour := preload("res://Games/3D Shooter/Player/Parkour.gd")
var motor := Parkour.new()
# Instantánea continua: también sirve a quien se conecta a mitad del salto.
var motion_state: int = Parkour.IDLE
var motion_speed := 0.0
var _jump_requested := false
const SENSITIVITY = 0.005

@export_range(0.05, 0.6, 0.01) var step_height := 0.35
const STEP_MARGIN := 0.005
const CAMERA_RESPONSE := 13.0
var _step_hit := KinematicCollision3D.new()


var gravity = 9.8

@onready var head = $Head
@onready var camera = $Head/Head2/CamaraPlayer
@onready var InteractCast = $Head/Head2/InteractCast
var Id
@onready var _eye_y: float = camera.position.y

func _enter_tree():
	var mi_steam_id = name.to_int()
	
	if NetworkManager.connected_players.has(mi_steam_id):
		var id_de_red_real = NetworkManager.connected_players[mi_steam_id].peer_id
		set_multiplayer_authority(id_de_red_real)
		Id=id_de_red_real

@onready var follow_arm: SpringArm3D = $Head/Head2/CamaraPlayer/FollowArm
@onready var follow_camera: Camera3D = follow_arm.get_node("FollowCamera")

func _ready():
	follow_arm.add_excluded_object(get_rid())
	follow_arm.process_mode = Node.PROCESS_MODE_DISABLED
	add_to_group("physics_players")
	_present()
	if is_multiplayer_authority() and not NetworkManager.MenuPausa.visible:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	
	if is_multiplayer_authority():
		# 1. SOY EL JUGADOR LOCAL
		camera.current = true
		$Label3D.visible = false
		
		var mi_nombre = "Jugador Local"
		if NetworkManager.connected_players.has(name.to_int()):
			mi_nombre = NetworkManager.connected_players[name.to_int()].nombre
			
		# Me asigno el nombre a mí mismo
		Iniciar(mi_nombre)
		
		# El host ya ha enviado el perfil antes de crear este avatar.
		
	else:
		# 2. ES EL CLON DE OTRO JUGADOR
		camera.current = false
		
		# Intento inicial (por si el nombre ya está en el diccionario de forma local)
		var steam_id = name.to_int()
		if NetworkManager.connected_players.has(steam_id):
			Iniciar(NetworkManager.connected_players[steam_id].nombre)
		else:
			# Ponemos un nombre temporal de carga. El RPC "SincronizarNombre" lo sobreescribirá enseguida
			Iniciar("Cargando...")

# Esta función la reciben todos los clientes a través de la red
@rpc("any_peer", "call_remote", "reliable")
func SincronizarNombre(nombre_recibido: String):
	Iniciar(nombre_recibido)

func Iniciar(Nombre: String):
	$Label3D.text = Nombre

@onready var _standing_height: float = head.position.y

func _physics_process(delta: float) -> void:
	# El host también baja la cámara del cliente para el rayo de agarre.
	var weight := 1.0 - exp(-16.0 * delta)
	var height := _standing_height - (0.62 if motion_state == Parkour.SLIDE else 0.0)
	head.position.y = lerpf(head.position.y, height, weight)
	var bank := 0.0
	if motion_state == Parkour.WALL_LEFT: bank = -0.10
	if motion_state == Parkour.WALL_RIGHT: bank = 0.10
	camera.rotation.z = lerpf(camera.rotation.z, bank, weight)

func _process(_delta: float) -> void:
	_present()

func _present() -> void:
	var local := is_multiplayer_authority()
	$Label3D.visible = not local
	$Avatar.present(clampi(motion_state, Parkour.IDLE, Parkour.DOUBLE_JUMP), motion_speed,
		head.global_rotation.y, local and (not follow_camera.current or follow_arm.get_hit_length() < 0.55), name.to_int())

@onready var head_2 = $Head/Head2

func _unhandled_input(event):
	if not is_multiplayer_authority():
		return
	# Mantener CamaraPlayer como origen del agarre en ambos modos.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F5 and not NetworkManager.MenuPausa.visible:
		if follow_camera.current:
			camera.make_current()
			follow_arm.process_mode = Node.PROCESS_MODE_DISABLED
		else:
			follow_arm.process_mode = Node.PROCESS_MODE_INHERIT
			# Evitar la saturación de luz indirecta sin alterar el entorno compartido.
			var env := get_world_3d().environment
			if env and not follow_camera.environment:
				follow_camera.environment = env.duplicate()
				follow_camera.environment.sdfgi_enabled = false
				follow_camera.environment.glow_enabled = false
				follow_camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
				follow_camera.environment.ambient_light_color = Color(0.54, 0.58, 0.68)
			follow_camera.make_current()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and Input.mouse_mode==2:
		head.rotate_y(-event.relative.x * SENSITIVITY)
		head_2.rotate_x(-event.relative.y * SENSITIVITY)
		head_2.rotation.x = clamp(head_2.rotation.x, deg_to_rad(-80), deg_to_rad(80))
		
func Jump() -> void:
	_jump_requested = true

func MoveInDirection(input_dir: Vector2, sprinting: bool, delta: float, jump_held := false, slide := false) -> void:
	if not is_multiplayer_authority(): return
	var direction: Vector3 = head.global_basis * Vector3(input_dir.x, 0, input_dir.y)
	motor.tick(self, direction.limit_length(), sprinting, _jump_requested, jump_held, slide, delta)
	_jump_requested = false
	var grounded := is_on_floor() and velocity.y <= 0.0
	var horizontal := Vector3(velocity.x, 0, velocity.z)
	var before := global_position.y
	floor_snap_length = step_height + STEP_MARGIN if grounded else 0.0
	if grounded and not horizontal.is_zero_approx():
		_try_step(horizontal * delta)
	move_and_slide()
	motor.after_move(self)
	motion_state = motor.state
	motion_speed = Vector2(velocity.x, velocity.z).length()
	# Suavizar la vista local, nunca la posición física replicada.
	if grounded and is_on_floor():
		var rise := global_position.y - before
		if absf(rise) > STEP_MARGIN and absf(rise) <= step_height + STEP_MARGIN:
			camera.position.y = clampf(camera.position.y - rise, _eye_y - step_height, _eye_y + step_height)
	camera.position.y = lerpf(camera.position.y, _eye_y, 1.0 - exp(-CAMERA_RESPONSE * delta))
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var body := hit.get_collider()
		if body is NetworkRigidBody3D and direction.dot(hit.get_normal()) < -0.3:
			body.request_push()

# Barrer el volumen real: obstáculo, espacio superior, avance y apoyo.
# move_and_slide consume el desplazamiento horizontal una sola vez.
func _try_step(motion: Vector3) -> void:
	var start := global_transform
	if not test_move(start, motion, _step_hit): return
	var walkable := cos(floor_max_angle)
	if _step_hit.get_normal().y >= walkable or not _step_hit.get_collider() is StaticBody3D: return
	var up := Vector3.UP * (step_height + STEP_MARGIN)
	if test_move(start, up, _step_hit): up = _step_hit.get_travel()
	if up.y <= STEP_MARGIN: return
	var raised := start.translated(up)
	var step_velocity := velocity
	if test_move(raised, motion, _step_hit):
		# Una pared lateral no impide avanzar en paralelo a ella. Probar
		# solo el recorrido libre, sin ganar velocidad ni saltar esquinas.
		var normal := _step_hit.get_normal()
		if absf(normal.y) >= walkable or not _step_hit.get_collider() is StaticBody3D: return
		normal.y = 0.0
		normal = normal.normalized()
		motion = motion.slide(normal)
		step_velocity = velocity.slide(normal)
		if motion.length() <= safe_margin or test_move(raised, motion): return
	if not test_move(raised.translated(motion), -up, _step_hit): return
	if _step_hit.get_normal().y < walkable or not _step_hit.get_collider() is StaticBody3D: return
	var rise := up.y + _step_hit.get_travel().y
	if rise <= STEP_MARGIN or rise > step_height + safe_margin: return
	var lift := Vector3.UP * minf(up.y, rise + STEP_MARGIN)
	if not test_move(start.translated(lift), motion):
		global_position += lift
		velocity = step_velocity

func Interactuar():
	if InteractCast.is_colliding():
		var objeto_golpeado = InteractCast.get_collider()
		
		
		# 1. Comprobamos si el objeto golpeado directamente es interactuable
		if objeto_golpeado is NetworkRigidBody3D:
			objeto_golpeado.request_push()
		elif objeto_golpeado is Interactable:
			objeto_golpeado.activar.rpc()
			
		# 2. ¡AQUÍ ESTABA EL ERROR! Usamos 'elif' en lugar de 'else:if'
		elif (objeto_golpeado.get_parent()) is Interactable:
			
			objeto_golpeado.get_parent().activar.rpc()
