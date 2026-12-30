extends MarginContainer
class_name PlayersContainer

@onready var n_players = %NPlayers
@onready var player_list = $PanelContainer/MarginContainer/ScrollContainer/VBoxContainer/PlayerList
@onready var player_container_template = $PanelContainer/MarginContainer/ScrollContainer/VBoxContainer/PlayerContainer
@onready var kick_all = %KickAll




func _ready():
	NetworkManager.player_list_updated.connect(actualizar_lista_jugadores)
	var confirm := ConfirmationDialog.new()
	confirm.title = "Expulsar al resto de jugadores"
	confirm.dialog_text = "¿Expulsar a todos los demás jugadores de la sala?"
	confirm.ok_button_text = "Expulsar"
	confirm.cancel_button_text = "Cancelar"
	add_child(confirm)
	confirm.confirmed.connect(NetworkManager.kick_all)
	kick_all.text = "Expulsar a todos"
	kick_all.pressed.connect(func(): confirm.popup_centered())
	actualizar_lista_jugadores()

func actualizar_lista_jugadores() -> void:
	for child in player_list.get_children():
		player_list.remove_child(child)
		child.queue_free()
	var roster: Dictionary = NetworkManager.connected_players
	var host: bool = NetworkManager.is_host()
	kick_all.visible = host and roster.size() > 1
	n_players.text = str(roster.size()) + "/4"
	var owner_profile: OnlinePlayer = NetworkManager._profile(1)
	for id in roster:
		var row = player_container_template.duplicate()
		row.visible = true
		player_list.add_child(row)
		row.configurar_panel(roster[id], host, owner_profile.steam_id if owner_profile else 0)
