extends CanvasLayer

@onready var regular := $PanelContainer/ButonContainer
@onready var roster := $PlayersContainer
@onready var panel := $Multiplayer
@onready var status := $Multiplayer/Stack/Status
@onready var hot_join := $Multiplayer/Stack/HotJoin
@onready var invite := $Multiplayer/Stack/Invite
var previous_mouse := Input.MOUSE_MODE_VISIBLE

func _ready() -> void:
	NetworkManager.player_list_updated.connect(_refresh)
	hot_join.toggled.connect(NetworkManager.set_hot_join)
	invite.pressed.connect(_invite)
	$Multiplayer/Stack/Back.pressed.connect(_on_resume_pressed)
	$PanelContainer/ButonContainer/MarginContainer/VBoxContainer/Multiplayer.pressed.connect(open_multiplayer)
	_show_panel(false)

func _refresh() -> void:
	var game: String = NetworkManager.active_game
	var policy := "Entrada abierta" if NetworkManager.hot_join else "Entrada cerrada"
	status.text = "En curso  ·  %s  ·  %s" % [game, policy] if game != "" else "Partida local"
	hot_join.visible = NetworkManager.is_host() and game != ""
	hot_join.set_pressed_no_signal(NetworkManager.hot_join)
	invite.visible = NetworkManager.current_lobby_id > 0
	invite.disabled = not NetworkManager.hot_join or NetworkManager.connected_players.size() >= 4

func _invite() -> void:
	if NetworkManager.current_lobby_id and NetworkManager.hot_join:
		Steam.activateGameOverlayInviteDialog(NetworkManager.current_lobby_id)

func _show_panel(show_players: bool) -> void:
	regular.visible = not show_players
	panel.visible = show_players
	roster.visible = show_players
	if show_players:
		_refresh()
		roster.actualizar_lista_jugadores()

func open_multiplayer() -> void:
	if not visible: AlternarEstado()
	_show_panel(true)

func AlternarEstado() -> void:
	if visible:
		hide()
		Input.mouse_mode = previous_mouse
	else:
		previous_mouse = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_show_panel(false)
		show()

func _on_resume_pressed():
	NetworkManager.AlternarPausa()

func _on_quit_pressed():
	NetworkManager.PlayerLeave()

func _on_close_pressed():
	NetworkManager.PlayerLeave()
	get_tree().quit()
