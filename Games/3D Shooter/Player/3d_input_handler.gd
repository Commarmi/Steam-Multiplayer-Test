extends Node

@export var P: Player3D

func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority(): return
	if NetworkManager.MenuPausa.visible:
		P.MoveInDirection(Vector2.ZERO, false, delta)
		return
	var input_dir := Input.get_vector("Izquierda", "Derecha", "Arriva", "Abajo")
	if Input.is_action_just_pressed("Espacio"): P.Jump()
	P.MoveInDirection(input_dir, Input.is_action_pressed("Control"), delta,
		Input.is_action_pressed("Espacio"), Input.is_action_pressed("slide"))
	if Input.is_action_just_pressed("grab_item"):
		ItemSpawner.toggle_grab()
	elif Input.is_action_just_pressed("spawn_cube") and not ItemSpawner.held_item():
		ItemSpawner.spawn(ItemSpawner.CUBE, true)
	elif Input.is_action_pressed("Ataque") and not ItemSpawner.held_item():
		P.Interactuar()
