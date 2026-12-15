extends Node3D
class_name Root3dGame

@onready var contenedor_jugadores = $Players
var player_scene = preload("uid://bn7lxkjl8npq0")

@export var PuntosDeSpawn:Array[PuntoSpawnBase3D]


func _ready() -> void:
	if multiplayer.is_server() and NetworkManager.connected_players.is_empty():
		NetworkManager._register_self_player()
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	NetworkManager.world_loaded(self)

func install_players(ids: Array, positions: Dictionary) -> Dictionary:
	var snapshot := {}
	for id in ids:
		var profile := NetworkManager._profile(id)
		if not profile: continue
		var key := str(profile.steam_id)
		var actor = contenedor_jugadores.get_node_or_null(key)
		if actor == null:
			actor = player_scene.instantiate()
			actor.name = key
			var start: Vector3 = positions[id] if positions.has(id) else _spawn_point()
			actor.position = contenedor_jugadores.to_local(start)
			contenedor_jugadores.add_child(actor)
		elif actor.get_multiplayer_authority() != id:
			actor.set_multiplayer_authority(id)
			actor.Id = id
			actor.camera.current = actor.is_multiplayer_authority()
		snapshot[id] = actor.global_position
	return snapshot

func _spawn_point() -> Vector3:
	for point in PuntosDeSpawn:
		if point.IsAvailable():
			point.InitCode()
			return point.global_position
	return PuntosDeSpawn[0].global_position if not PuntosDeSpawn.is_empty() else global_position

func enable_movement(ids: Array) -> void:
	if multiplayer.is_server():
		for id in ids:
			if id != 1: $Acensor/MultiplayerSynchronizer.set_visibility_for(id, true)
	for actor in contenedor_jugadores.get_children():
		if not actor.is_multiplayer_authority(): continue
		var sync: MultiplayerSynchronizer = actor.get_node("MultiplayerSynchronizer")
		for id in ids:
			if id != multiplayer.get_unique_id(): sync.set_visibility_for(id, true)

func stop_replication(id: int) -> void:
	$PhysicsSync._clients.erase(id)
	$Acensor/MultiplayerSynchronizer.set_visibility_for(id, false)
	for actor in contenedor_jugadores.get_children():
		if actor.is_multiplayer_authority(): actor.get_node("MultiplayerSynchronizer").set_visibility_for(id, false)

func _on_peer_disconnected(id: int) -> void:
	for actor in contenedor_jugadores.get_children():
		if actor.Id == id: actor.queue_free()

