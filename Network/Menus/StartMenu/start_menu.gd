extends MarginContainer
class_name StarMenu

@onready var match_holder = %MatchHolder
@onready var label = $PanelContainer/VBoxContainer/Label

# Exportamos la escena del lobby para arrastrarla en el inspector
@export var lobby_scene: PackedScene 

func _ready() -> void:
	# Escuchamos los resultados de búsqueda
	NetworkManager.search_results_updated.connect(_on_search_results_received)
	%DebugLocal.visible = OS.is_debug_build() and not NetworkManager.debug_child
	$PanelContainer/VBoxContainer/Host.disabled = not NetworkManager.steam_ready
	$PanelContainer/VBoxContainer/Search.disabled = not NetworkManager.steam_ready
	label.text = Steam.getPersonaName() if NetworkManager.steam_ready else "Steam no disponible"
	if NetworkManager.debug_child: label.text = "Conectando a la partida local…"
	if NetworkManager.notice != "":
		label.text = NetworkManager.notice
		NetworkManager.notice = ""
	# Escuchamos cuando la conexión a la sala es exitosa para cambiar de escena
	NetworkManager.lobby_joined_success.connect(_go_to_lobby)

func _on_debug_local_pressed() -> void:
	%DebugLocal.disabled = true
	var error: String = NetworkManager.start_local_debug()
	if not error.is_empty():
		label.text = error
		%DebugLocal.disabled = false

func _on_host_pressed() -> void:
	NetworkManager.start_hosting()

func _on_search_pressed() -> void:
	# Limpiamos resultados anteriores
	for child in match_holder.get_children():
		child.queue_free()
		
	NetworkManager.start_searching()

func _on_search_results_received(lobbies: Array) -> void:
	for child in match_holder.get_children(): child.queue_free()
	label.text = "Salas disponibles" if not lobbies.is_empty() else "No hay salas disponibles"
	for lobby_id in lobbies:
		var lobby_name: String = Steam.getLobbyData(lobby_id, "name")
		
		if lobby_name == "":
			lobby_name = "Sala desconocida"
			
		var btn := Button.new()
		var playing := Steam.getLobbyData(lobby_id, "match_state") == "playing"
		var game := Steam.getLobbyData(lobby_id, "match_game")
		var locked := playing and Steam.getLobbyData(lobby_id, "hot_join") == "0"
		var count := Steam.getNumLobbyMembers(lobby_id)
		var capacity := Steam.getLobbyMemberLimit(lobby_id)
		var state := "En curso · " + game if playing else "En espera"
		btn.text = "%s    %d/%d\n%s  ·  %s" % [lobby_name, count, capacity, state, "Cerrada" if locked else ("Llena" if count >= capacity else "Unirse")]
		btn.disabled = locked or count >= capacity
		btn.custom_minimum_size.y = 68
		btn.clip_text = true
		btn.pressed.connect(NetworkManager.join_lobby_by_id.bind(lobby_id))
		
		match_holder.add_child(btn)

func _go_to_lobby() -> void:
	if lobby_scene != null:
		# Cambiamos de escena. ¡El diccionario está a salvo en el NetworkManager!
		get_tree().change_scene_to_packed(lobby_scene)
	else:
		push_error("ERROR: No has asignado la escena del Lobby en el inspector de StarMenu")
