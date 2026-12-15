extends Node

var host: bool
var net := ENetMultiplayerPeer.new()
var port: int
var nm
var world
var slot: String

func check(ok: bool, label: String) -> bool:
	print(('PASS: ' if ok else 'FAIL: ') + label)
	if not ok: get_tree().quit(1)
	return ok

func _ready():
	var args := OS.get_cmdline_user_args()
	if args.size() < 2: return
	host = args[0] == 'host'
	port = int(args[1])
	get_tree().node_added.connect(func(n):
		if n.name == 'PhysicsSync':
			n.slot = 'test_join_' + str(port)
			n.autosave_seconds = 0.0)
	nm = NetworkManager
	if not check(nm.has_method('set_hot_join'), 'match controls available'): return
	# Stay alive through the real lobby -> map transition.
	get_tree().current_scene = null
	get_tree().create_timer(22).timeout.connect(func(): check(false,'timeout'))
	if host:
		net.set_bind_ip('127.0.0.1')
		if not check(net.create_server(port) == OK,'listen'): return
		multiplayer.multiplayer_peer = net
		var profile := OnlinePlayer.new()
		profile.configurar(12345,1,'Local host')
		nm.connected_players[12345] = profile
		nm.iniciar_partida_rpc('3D Shooter')
		await get_tree().scene_changed
		world = get_tree().current_scene
		if not check(world is Root3dGame and nm.active_game == '3D Shooter', 'match started'): return
		nm.AlternarPausa()
		var pause = nm.MenuPausa
		pause.open_multiplayer()
		if not check(pause.visible and pause.hot_join.visible and pause.status.text.contains('En curso'), 'admin menu in game'): return
		pause.hot_join.button_pressed = false
		if not check(not nm.hot_join, 'close hot join'): return
		pause.hot_join.button_pressed = true
		if not check(nm.hot_join, 'reopen hot join'): return
		nm.AlternarPausa()
		var actor = world.get_node('Players/12345')
		actor.gravity = 0
		actor.global_position = Vector3(3,30,1)
		ItemSpawner.spawn(ItemSpawner.CUBE)
		await get_tree().create_timer(0.5).timeout
		if not check(ItemSpawner.held_item() != null,'preexisting held cube'): return
		print('READY HOST')
	else:
		net.create_client('127.0.0.1',port)
		multiplayer.multiplayer_peer = net
		await get_tree().scene_changed
		world = get_tree().current_scene
		await get_tree().create_timer(1.2).timeout
		if not check(world is Root3dGame and world.get_node('Players').get_child_count() == 2,'late client has both players'): return
		if not check(world.get_node('Players/12345').global_position.y > 28 and ItemSpawner.held_item(1) != null,'existing player and held cube'): return
		if not check(world.get_node('Players/'+str(Steam.getSteamID())).is_multiplayer_authority(),'local control'): return
		nm.AlternarPausa()
		nm.MenuPausa.open_multiplayer()
		nm.set_hot_join(false)
		if not check(nm.hot_join and not nm.MenuPausa.hot_join.visible, 'client admin denied'): return
		confirm.rpc_id(1)
		await get_tree().scene_changed
		if not check(get_tree().current_scene is StarMenu and nm.active_game == '' and not nm.MenuPausa.visible,'kick returns to start'): return
		get_tree().quit()

@rpc('any_peer','reliable')
func confirm():
	if not host: return
	if not check(get_tree().current_scene == world and world.get_node('Players').get_child_count() == 2,'same host map'): return
	nm.AlternarPausa()
	nm.MenuPausa.open_multiplayer()
	await get_tree().process_frame
	var rows = nm.MenuPausa.get_node('PlayersContainer').player_list
	var kicked := false
	for row in rows.get_children():
		if row.kick.visible:
			row.kick.pressed.emit()
			kicked = true
			break
	if not check(kicked,'host kick via UI'): return
	await get_tree().create_timer(1.2).timeout
	if not check(world.get_node('Players').get_child_count() == 1 and nm.connected_players.size() == 1 and multiplayer.get_peers().is_empty(),'cleanup after kick'): return
	get_tree().quit()
