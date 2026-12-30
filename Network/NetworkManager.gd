extends Node
class_name NetworkManagerClass

# Señales para comunicar a las interfaces visuales
signal player_list_updated
signal search_results_updated(lobbies: Array)
signal lobby_joined_success 

const APP_ID = 480
const GAME_GUID_FILTER = "TestMultiGameV1"

# IMPORTANTE: Ahora empieza en null para evitar el ERR_ALREADY_IN_USE
var peer: SteamMultiplayerPeer = null 
var current_lobby_id: int = 0
var connected_players: Dictionary = {}
var active_game := ""
var hot_join := true
var _loaded := {}
var _ack := {}
var _removing := {}
var match_world: Node
var notice := ""
var steam_ready := false
const CREATING_LOBBY := -1
var _pending_lobby_id := 0 # 0: libre, -1: creando, positivo: sala solicitada
var local_debug := false
var debug_child := false
var _waiting_local := false
const LOCAL_ADDRESS := "127.0.0.1"
const CLIENT_FLAG := "--local-client"

func is_host() -> bool:
	var transport := multiplayer.multiplayer_peer
	return transport != null and transport.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and multiplayer.is_server()

func set_hot_join(enabled: bool) -> void:
	if not is_host() or active_game.is_empty(): return
	hot_join = enabled
	_publish_lobby()
	if not multiplayer.get_peers().is_empty(): _join_policy.rpc(enabled)
	player_list_updated.emit()

@rpc("authority", "reliable")
func _join_policy(enabled: bool) -> void:
	hot_join = enabled
	player_list_updated.emit()

func _publish_lobby() -> void:
	if not current_lobby_id or not is_host(): return
	Steam.setLobbyData(current_lobby_id, "match_game", active_game)
	Steam.setLobbyData(current_lobby_id, "match_state", "waiting" if active_game.is_empty() else "playing")
	Steam.setLobbyData(current_lobby_id, "hot_join", "1" if hot_join else "0")
	Steam.setLobbyJoinable(current_lobby_id, active_game.is_empty() or hot_join)

func _clear_match() -> void:
	active_game = ""
	hot_join = true
	_loaded.clear()
	_ack.clear()
	_removing.clear()
	match_world = null
	player_votes.clear()
	forced_game = ""
	MenuPausa.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _ready() -> void:
	MenuPausa=MenuPausa.instantiate()
	add_child(MenuPausa)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	var args := OS.get_cmdline_user_args()
	if OS.is_debug_build() and args.has(CLIENT_FLAG):
		debug_child = true
		var index := args.find(CLIENT_FLAG) + 1
		_connect_local.call_deferred(int(args[index]) if index < args.size() else 0)
		return
	var init_response: Dictionary = Steam.steamInitEx(false, APP_ID)
	steam_ready = init_response.get("status", -1) == 0
	if not steam_ready: return
	Steam.lobby_created.connect(_on_lobby_created)
	Steam.lobby_match_list.connect(_on_lobby_match_list)
	Steam.lobby_joined.connect(_on_lobby_joined)
	Steam.join_requested.connect(_invite_accepted)

func start_local_debug() -> String:
	if not OS.is_debug_build() or debug_child or local_debug or current_lobby_id or _pending_lobby_id:
		return "No se puede iniciar otra partida local"
	var net := ENetMultiplayerPeer.new()
	net.set_bind_ip(LOCAL_ADDRESS)
	if net.create_server(0, 1) != OK: return "No se pudo abrir el servidor local"
	cleanup_network(true)
	multiplayer.multiplayer_peer = net
	_register_self_player()
	var args := PackedStringArray()
	if OS.has_feature("editor"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://").trim_suffix("/")])
	if DisplayServer.get_name() == "headless": args.append("--headless")
	args.append_array(["--", CLIENT_FLAG, str(net.host.get_local_port())])
	if OS.create_process(OS.get_executable_path(), args) < 0:
		cleanup_network()
		return "No se pudo abrir la segunda instancia"
	iniciar_partida_rpc("3D Shooter")
	_watch_local_start(net)
	return ""

func _connect_local(port: int) -> void:
	local_debug = true
	var net := ENetMultiplayerPeer.new()
	if port <= 0 or port > 65535 or net.create_client(LOCAL_ADDRESS, port) != OK:
		get_tree().quit(1)
		return
	multiplayer.connection_failed.connect(get_tree().quit.bind(1), CONNECT_ONE_SHOT)
	multiplayer.multiplayer_peer = net
	_watch_local_start(net)

func _watch_local_start(net: ENetMultiplayerPeer) -> void:
	_waiting_local = true
	await get_tree().create_timer(30).timeout
	if multiplayer.multiplayer_peer != net or not _waiting_local: return
	_leave_to_menu("No se pudo conectar la segunda instancia")

func _process(_delta: float) -> void:
	if steam_ready and not local_debug: Steam.run_callbacks()

# ==========================================
# FUNCIÓN CENTRAL DE LIMPIEZA
# ==========================================
func cleanup_network(starting_local := false) -> void:
	local_debug = starting_local
	_clear_match()
	print("Limpiando estado de la red...")
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	
	peer = null
	current_lobby_id = 0
	connected_players.clear()
	player_list_updated.emit()

# ==========================================
# FUNCIONES QUE LLAMA EL MENU PRINCIPAL
# ==========================================
func _begin_lobby_request(target: int) -> bool:
	if not steam_ready or debug_child or local_debug or current_lobby_id or _pending_lobby_id: return false
	_pending_lobby_id = target
	cleanup_network()
	return true

func start_hosting() -> void:
	if not _begin_lobby_request(CREATING_LOBBY): return
	print("Creando lobby...")
	Steam.createLobby(Steam.LOBBY_TYPE_PUBLIC, 4)

func start_searching() -> void:
	print("Buscando...")
	Steam.addRequestLobbyListStringFilter("game_guid", GAME_GUID_FILTER, Steam.LOBBY_COMPARISON_EQUAL)
	Steam.addRequestLobbyListDistanceFilter(Steam.LOBBY_DISTANCE_FILTER_WORLDWIDE)
	Steam.requestLobbyList()

func _invite_accepted(lobby_id: int, _friend_id: int) -> void:
	if not current_lobby_id and active_game.is_empty(): join_lobby_by_id(lobby_id)

func join_lobby_by_id(lobby_id: int) -> void:
	if lobby_id <= 0 or not _begin_lobby_request(lobby_id): return
	print("Uniéndose al lobby: ", lobby_id)
	Steam.joinLobby(lobby_id)

# ==========================================
# RESPUESTAS DE STEAM Y CONEXIÓN
# ==========================================
func _on_lobby_created(response: int, lobby_id: int) -> void:
	if _pending_lobby_id != CREATING_LOBBY: return
	_pending_lobby_id = 0
	if response == 1:
		current_lobby_id = lobby_id
		Steam.setLobbyData(lobby_id, "game_guid", GAME_GUID_FILTER)
		Steam.setLobbyData(lobby_id, "name", "Sala de " + Steam.getPersonaName())
		
		peer = SteamMultiplayerPeer.new() # Creamos el peer fresco
		var error: Error = peer.create_host(0)
		if error == OK:
			multiplayer.multiplayer_peer = peer
			_register_self_player()
			_publish_lobby()
			lobby_joined_success.emit() 
		else:
			print("Error fatal al crear Host: ", error)

func _on_lobby_match_list(lobbies: Array) -> void:
	search_results_updated.emit(lobbies)

func _on_lobby_joined(lobby_id: int, _permissions: int, _locked: bool, response: int) -> void:
	if lobby_id <= 0 or _pending_lobby_id != lobby_id: return
	_pending_lobby_id = 0
	if response == 1:
		current_lobby_id = lobby_id
		var host_steam_id: int = Steam.getLobbyOwner(lobby_id)
		
		if host_steam_id == Steam.getSteamID(): return
		
		peer = SteamMultiplayerPeer.new()
		var error: Error = peer.create_client(host_steam_id, 0)
		if error == OK:
			multiplayer.multiplayer_peer = peer
			print("Cliente esperando conexión P2P...")
			# Wait for host admission: lobby or current match, never both.

# ==========================================
# MIGRACIÓN DE HOST Y DESCONEXIONES
# ==========================================
func _on_peer_disconnected(id_red: int) -> void:
	_loaded.erase(id_red)
	_ack.erase(id_red)
	_removing.erase(id_red)
	# Alguien se fue (o lo echamos). Lo borramos de la lista visual.
	for s_id in connected_players.keys():
		if connected_players[s_id].peer_id == id_red:
			print("Jugador desconectado: ", connected_players[s_id].nombre)
			player_votes.erase(s_id)
			connected_players.erase(s_id)
			break
	player_list_updated.emit()

func _on_server_disconnected() -> void:
	if debug_child:
		get_tree().quit()
		return
	if not current_lobby_id:
		if not active_game.is_empty(): _leave_to_menu("Conexión cerrada")
		return
	print("El Host original se ha ido. Comprobando migración...")
	await get_tree().process_frame # Esperamos un microsegundo a que Steam asigne al nuevo dueño
	
	var nuevo_host_id = Steam.getLobbyOwner(current_lobby_id)
	
	if nuevo_host_id == Steam.getSteamID():
		print("¡Soy el nuevo Host! Migrando servidor...")
		_become_new_host()
	else:
		print("El nuevo Host es: ", nuevo_host_id, ". Reconectando...")
		_reconnect_to_new_host(nuevo_host_id)

func _become_new_host() -> void:
	var lobby_actual = current_lobby_id # Guardamos la ID del lobby porque no nos salimos de Steam
	multiplayer.multiplayer_peer = null
	
	peer = SteamMultiplayerPeer.new()
	var error = peer.create_host(0)
	if error == OK:
		multiplayer.multiplayer_peer = peer
		connected_players.clear()
		_loaded.clear()
		_ack.clear()
		_register_self_player()
		_publish_lobby()
		if is_instance_valid(match_world): world_loaded(match_world)
		print("Ahora eres el anfitrión de la partida.")
		player_list_updated.emit()

func _reconnect_to_new_host(new_host_steam_id: int) -> void:
	multiplayer.multiplayer_peer = null
	peer = SteamMultiplayerPeer.new()
	var error = peer.create_client(new_host_steam_id, 0)
	if error == OK:
		multiplayer.multiplayer_peer = peer

# ==========================================
# GESTION DE RECURSOS (RPCs - HANDSHAKE CORREGIDO)
# ==========================================
func _register_self_player() -> void:
	var mi_id = Steam.getSteamID() if steam_ready and not local_debug else 1
	var mi_nombre = Steam.getPersonaName() if steam_ready and not local_debug else "Jugador 1"
	var mi_peer_id = multiplayer.get_unique_id() 
	
	var mi_perfil = OnlinePlayer.new()
	mi_perfil.configurar(mi_id, mi_peer_id, mi_nombre)
	
	connected_players[mi_id] = mi_perfil
	player_list_updated.emit()

func _on_peer_connected(id_red: int) -> void:
	if not multiplayer.is_server() and id_red == 1:
		if local_debug:
			registrar_nuevo_jugador.rpc_id(1, 2, "Jugador 2")
		else:
			registrar_nuevo_jugador.rpc_id(1, Steam.getSteamID(), Steam.getPersonaName())

func _profile(id: int) -> OnlinePlayer:
	for p in connected_players.values():
		if p.peer_id == id: return p
	return null

@rpc("any_peer", "call_remote", "reliable")
func registrar_nuevo_jugador(steam_id: int, p_name: String) -> void:
	if not is_host(): return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 1 or _profile(sender) or _removing.has(sender): return
	if peer != null:
		steam_id = peer.get_steam_id_for_peer_id(sender)
		var member := false
		for i in Steam.getNumLobbyMembers(current_lobby_id):
			if Steam.getLobbyMemberByIndex(current_lobby_id, i) == steam_id: member = true
		if not member:
			_reject(sender, "No perteneces a esta sala")
			return
	if steam_id <= 0 or connected_players.has(steam_id) or connected_players.size() >= 4 or (not active_game.is_empty() and not hot_join):
		_reject(sender, "La partida no admite más jugadores")
		return
	var profile := OnlinePlayer.new()
	profile.configurar(steam_id, sender, p_name.left(48))
	connected_players[steam_id] = profile
	var rows := []
	for p in connected_players.values(): rows.append([p.steam_id, p.peer_id, p.nombre, p.is_ready])
	for p in connected_players.values():
		if p.peer_id != 1: _roster.rpc_id(p.peer_id, rows, hot_join)
	player_list_updated.emit()
	_admitted.rpc_id(sender, active_game)

@rpc("authority", "reliable")
func _roster(rows: Array, allow_join: bool) -> void:
	connected_players.clear()
	for row in rows:
		var player := OnlinePlayer.new()
		player.configurar(row[0], row[1], row[2])
		player.is_ready = row[3]
		connected_players[row[0]] = player
	hot_join = allow_join
	player_list_updated.emit()

@rpc("authority", "reliable")
func _admitted(game: String) -> void:
	if game.is_empty(): lobby_joined_success.emit()
	elif game == active_game and is_instance_valid(match_world): world_loaded(match_world)
	else: iniciar_partida_rpc(game)

# First enter the map, then create avatars, then enable movement replication.
func world_loaded(world: Node) -> void:
	match_world = world
	if is_host(): _mark_loaded(1)
	else: _map_ready.rpc_id(1, active_game)

@rpc("any_peer", "reliable")
func _map_ready(game: String) -> void:
	if is_host() and game == active_game: _mark_loaded(multiplayer.get_remote_sender_id())

func _mark_loaded(id: int) -> void:
	if not _profile(id) or _removing.has(id): return
	_loaded[id] = true
	if not _loaded.has(1) or not is_instance_valid(match_world): return
	var positions: Dictionary = match_world.install_players(_loaded.keys(), {})
	for target in _loaded:
		if target != 1: _install.rpc_id(target, positions, match_world.get_node("Escalera").visible, match_world.get_node("Acensor").position)
	_ack[1] = true
	_publish_visibility()

@rpc("authority", "reliable")
func _install(positions: Dictionary, stairs: bool, lift: Vector3) -> void:
	if not is_instance_valid(match_world): return
	match_world.get_node("Escalera").visible = stairs
	match_world.get_node("Acensor").position = lift
	match_world.install_players(positions.keys(), positions)
	_installed.rpc_id(1)

@rpc("any_peer", "reliable")
func _installed() -> void:
	var id := multiplayer.get_remote_sender_id()
	if not is_host() or not _loaded.has(id): return
	_ack[id] = true
	_publish_visibility()

func _publish_visibility() -> void:
	_enable_sync(_ack.keys())
	for id in _ack:
		if id != 1: _enable_sync.rpc_id(id, _ack.keys())

@rpc("authority", "reliable")
func _enable_sync(ids: Array) -> void:
	if local_debug and ids.size() == 2: _waiting_local = false
	if is_instance_valid(match_world): match_world.enable_movement(ids)

func kick_player(target_steam_id: int) -> void:
	if not is_host() or not connected_players.has(target_steam_id): return
	var id: int = connected_players[target_steam_id].peer_id
	if id <= 1 or _removing.has(id): return
	_reject(id, "El anfitrión te ha expulsado de la partida")

func kick_all() -> void:
	if not is_host(): return
	for sid in connected_players.keys(): kick_player(sid)

func _reject(id: int, reason: String) -> void:
	_removing[id] = true
	if is_instance_valid(match_world): match_world.stop_replication(id)
	_force_disconnect_and_leave.rpc_id(id, reason)
	var transport := multiplayer.multiplayer_peer
	await get_tree().create_timer(0.45).timeout
	if transport == multiplayer.multiplayer_peer and _removing.has(id) and id in multiplayer.get_peers():
		transport.disconnect_peer(id)

@rpc("authority", "reliable")
func _force_disconnect_and_leave(reason: String) -> void:
	_leave_to_menu.call_deferred(reason)

func _leave_to_menu(reason: String) -> void:
	if debug_child:
		get_tree().quit()
		return
	notice = reason
	if current_lobby_id > 0: Steam.leaveLobby(current_lobby_id)
	cleanup_network()
	get_tree().change_scene_to_file("uid://bab52ebjkkhah")

# ==========================================
# GESTIÓN DE ESTADOS (READY)
# ==========================================
@rpc("any_peer", "call_local", "reliable")
func toggle_ready_state(steam_id: int) -> void:
	if not active_game.is_empty(): return
	var caller := _profile(multiplayer.get_remote_sender_id())
	if not caller or caller.steam_id != steam_id: return
	if connected_players.has(steam_id):
		var jugador: OnlinePlayer = connected_players[steam_id]
		jugador.is_ready = not jugador.is_ready
		
		print(jugador.nombre, " ha cambiado su estado Ready a: ", jugador.is_ready)
		player_list_updated.emit()

		# --- NUEVA LÓGICA DE AUTO-INICIO ---
		# Solo el servidor decide si se empieza
		if multiplayer.is_server():
			if estan_todos_listos():
				print("¡Todos listos! Iniciando cuenta atrás o partida...")
				# Aquí podrías llamar directamente al inicio, 
				# pero es mejor llamar a la lógica que calcula el ganador
				_intentar_inicio_automatico()

func _intentar_inicio_automatico() -> void:
	# 1. Esperar un segundo (opcional) para que no sea un inicio brusco
	# await get_tree().create_timer(1.0).timeout 
	
	# 2. Obtenemos el ganador (puedes mover la lógica de conteo que hicimos antes aquí)
	# Suponiendo que la lógica de obtener_juego_ganador está accesible:
	var lobby_script = get_tree().current_scene # Si la escena actual es el Lobby
	if lobby_script.has_method("_obtener_juego_ganador"):
		var juego = lobby_script._obtener_juego_ganador()
		iniciar_partida_rpc.rpc(juego)

# ==========================================
# GESTIÓN DE VOTACIÓN DE MAPAS/JUEGOS
# ==========================================
signal votes_updated

# Diccionario para saber qué votó cada quién. Clave: steam_id -> Valor: nombre_del_juego
var player_votes: Dictionary = {} 
var forced_game: String = "" # Si el host fuerza un juego, se guarda aquí

@rpc("any_peer", "call_local", "reliable")
func cast_vote(steam_id: int, game_name: String) -> void:
	var caller := _profile(multiplayer.get_remote_sender_id())
	if not active_game.is_empty() or not caller or caller.steam_id != steam_id: return
	if game_name != "" and not game_name in DirAccess.get_directories_at("res://Games"): return
	if forced_game != "": return 
	
	# Si el nombre del juego está vacío, significa que el jugador retiró su voto
	if game_name == "":
		player_votes.erase(steam_id)
		print("El jugador ", steam_id, " ha retirado su voto.")
	else:
		player_votes[steam_id] = game_name
		print("El jugador ", steam_id, " votó por: ", game_name)
		
	votes_updated.emit()

@rpc("authority", "call_local", "reliable")
func force_game(game_name: String) -> void:
	forced_game = game_name
	print("El Host ha forzado el juego: ", game_name)
	votes_updated.emit()

# Comprueba si todos los jugadores conectados están listos
func estan_todos_listos() -> bool:
	# Si no hay nadie, no se puede empezar
	if connected_players.is_empty(): 
		return false
	
	for s_id in connected_players:
		if not connected_players[s_id].is_ready:
			return false # En cuanto uno no esté listo, devolvemos false
			
	return true

func PlayerLeave():
	if debug_child:
		get_tree().quit()
		return
	if current_lobby_id > 0:
		if multiplayer.is_server():
			# BUG 3 FIX: Hacemos la sala invisible/cerrada antes de salir para que nadie más la encuentre
			Steam.setLobbyJoinable(current_lobby_id, false)
			
		Steam.leaveLobby(current_lobby_id)
		
	cleanup_network()
	get_tree().change_scene_to_file("uid://bab52ebjkkhah")


#_____________________________________________________________________
#                  Inicio de partida
#_____________________________________________________________________
# Esta será la función que el Host llamará para que todos cambien de escena

@rpc("authority", "call_local", "reliable")
func iniciar_partida_rpc(nombre_juego: String) -> void:
	if not active_game.is_empty() or not nombre_juego in DirAccess.get_directories_at("res://Games"): return
	print("--- INICIANDO PARTIDA: ", nombre_juego, " ---")
	
	# 1. Definimos la ruta a la carpeta del juego
	var ruta_carpeta = "res://Games/" + nombre_juego + "/"
	var dir = DirAccess.open(ruta_carpeta)
	
	if dir:
		dir.list_dir_begin()
		var file_name = dir.get_next()
		var recurso_juego: GameClass = null
		
		# 2. Buscamos el archivo del recurso
		while file_name != "":
			if not dir.current_is_dir():
				# En juegos exportados, los recursos pueden acabar en .remap
				if file_name.ends_with(".tres") or file_name.ends_with(".tres.remap"):
					var ruta_archivo = ruta_carpeta + file_name.replace(".remap", "")
					var recurso_cargado = load(ruta_archivo)
					
					# 3. Comprobamos si el recurso es tu GameClass
					if recurso_cargado is GameClass:
						recurso_juego = recurso_cargado
						break # Lo encontramos, salimos del bucle
			file_name = dir.get_next()
			
		# 4. Si lo hemos encontrado, llamamos a tu método
		if recurso_juego != null:
			print("Recurso GameClass encontrado. Arrancando...")
			active_game = nombre_juego
			_publish_lobby()
			player_list_updated.emit()
			recurso_juego.IniciarJuego()
		else:
			print("ERROR: No se encontró ningún archivo GameClass en ", ruta_carpeta)
			
	else:
		print("ERROR: No se pudo abrir la carpeta del juego: ", ruta_carpeta)



func _physics_process(_delta):
	if not is_instance_valid(match_world): return
	if Input.is_action_just_pressed("Pausa"): AlternarPausa()
	elif Input.is_action_just_pressed("multiplayer_menu"):
		if MenuPausa.visible: MenuPausa.AlternarEstado()
		else: MenuPausa.open_multiplayer()

var MenuPausa=preload("uid://b8e41sk5fd26j")

func AlternarPausa():
	MenuPausa.AlternarEstado()
	
