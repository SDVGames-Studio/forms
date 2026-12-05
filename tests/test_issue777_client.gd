extends Node
## Issue #777 regression — the CLIENT side of the race: the client
## joins, then opens the REAL lobby menu LATE (after the host's START
## has already landed — exactly the window where the pre-fix client
## lost the match_started signal). The fixed client must catch up:
## enter the level, field its figures and align with the host's turn.
## Exit 0 = the client's game began (a turn is active, figures staged).

const PORT := 24601

func _ready() -> void:
	var driver := ClientDriver.new()
	get_tree().root.add_child.call_deferred(driver)
	for i in 3:
		await get_tree().process_frame
	driver.run()

class ClientDriver extends Node:
	func run() -> void:
		# Join (retrying while the host is still booting).
		var joined := false
		for attempt in 300:
			if LanSession.join_game("127.0.0.1", PORT, "ClientNick"):
				for i in 180:
					await get_tree().process_frame
					var peer := multiplayer.multiplayer_peer
					if peer is ENetMultiplayerPeer:
						var st := (peer as ENetMultiplayerPeer).get_connection_status()
						if st == MultiplayerPeer.CONNECTION_CONNECTED:
							joined = true
						if st == MultiplayerPeer.CONNECTION_DISCONNECTED:
							break
				if joined:
					break
				LanSession.shutdown()
			if not joined:
				await get_tree().create_timer(1.0).timeout
		if not joined:
			print("777 CLIENT: could not join (infra)")
			get_tree().quit(2)
			return
		print("777 CLIENT: joined; opening the lobby LATE (the #777 race)...")
		# Hold the lobby back: the host's START (pressed the moment we
		# joined) lands while no menu is connected yet.
		for i in 120:
			await get_tree().process_frame
		var menu = load("res://scenes/menus/LevelConfigMenu.tscn").instantiate()
		get_tree().root.add_child.call_deferred(menu)
		for i in 10:
			await get_tree().process_frame
		print("777 CLIENT: lobby up; host_started=", LanSession.host_started,
			" in_match=", LanSession.in_match)
		if not LanSession.host_started:
			print("777 CLIENT VERDICT: FAIL — the hand-off never arrived")
			get_tree().quit(3)
			return
		# The fixed client catches up in _ready — the level must stage.
		for i in 600:
			await get_tree().process_frame
			if get_tree().get_first_node_in_group("level") != null:
				break
		var level := get_tree().get_first_node_in_group("level")
		if level == null:
			print("777 CLIENT VERDICT: FAIL — the level never staged ",
				"(lost hand-off, the game never begins — #777)")
			get_tree().quit(4)
			return
		# The match must begin: figures staged, a turn active.
		var began := false
		var figures := 0
		for i in 1500:
			await get_tree().process_frame
			figures = get_tree().get_nodes_in_group("enemy_team").size() \
				+ get_tree().get_nodes_in_group("player_team").size()
			if TurnController.active_team != "" or TurnController.game_over:
				began = true
				break
		print("777 CLIENT VERDICT: began=", began,
			" active='", TurnController.active_team,
			"' figures=", figures,
			" over=", TurnController.game_over)
		if not began or figures == 0:
			print("777 CLIENT VERDICT: FAIL — no turn/figures")
			get_tree().quit(1)
			return
		get_tree().quit(0)
