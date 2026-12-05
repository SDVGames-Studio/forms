extends Node
## Issue #777 regression — the HOST side of the race: the host presses
## START right after the client joins, so the match hand-off RPC lands
## while the client's lobby menu is still loading (the match_started
## signal fires with nobody listening — the pre-fix client never
## entered the level and its game never began).
##
## The host then runs its match and keeps the connection open while
## the client finishes its (late) entry.
## Exit 0 = the host's match ran (a turn began).

const PORT := 24601

func _ready() -> void:
	var driver := HostDriver.new()
	get_tree().root.add_child.call_deferred(driver)
	for i in 3:
		await get_tree().process_frame
	driver.run()

class HostDriver extends Node:
	func run() -> void:
		if not LanSession.host_game(PORT, "HostNick"):
			print("777 HOST: could not host")
			get_tree().quit(2)
			return
		GameConfig.load_teams()
		# The owner-like assignment: team 0 -> the host, team 1 -> the
		# client (the peers are 1 = host and 777 = the test client).
		GameConfig.teams[0]["controller"] = "player"
		GameConfig.teams[1]["controller"] = "player"
		LanSession.team_peers = {0: 1, 1: 777}
		var menu = load("res://scenes/menus/LevelConfigMenu.tscn").instantiate()
		get_tree().root.add_child.call_deferred(menu)
		for i in 8:
			await get_tree().process_frame
		# Wait for the client to join (generously — the import lock
		# serializes the two processes).
		var joined := false
		for i in 30000:
			await get_tree().process_frame
			if LanSession.participants().size() >= 2:
				joined = true
				break
		print("777 HOST: client joined=", joined)
		if not joined:
			print("777 HOST VERDICT: infra (no join)")
			get_tree().quit(5)
			return
		# THE RACE: START immediately — the hand-off must land while the
		# client's lobby menu is still loading (issue #777).
		menu._on_start_pressed()
		print("777 HOST: start pressed (racing the client's lobby)")
		# Run the match; a turn must begin.
		var figures := -1
		for i in 1200:
			await get_tree().process_frame
			if i % 60 == 0:
				figures = get_tree().get_nodes_in_group("enemy_team").size() \
					+ get_tree().get_nodes_in_group("player_team").size()
			if TurnController.active_team != "" or TurnController.game_over:
				break
		print("777 HOST VERDICT: active='", TurnController.active_team,
			"' figures=", figures)
		if TurnController.active_team == "" and not TurnController.game_over:
			print("777 HOST VERDICT: FAIL — no turn began")
			get_tree().quit(1)
			return
		# Stay alive so the client can finish its own late entry.
		for i in 3600:
			await get_tree().process_frame
			if get_tree().get_first_node_in_group("level") == null \
					and not LanSession.in_match:
				break
		print("777 HOST: done")
		get_tree().quit(0)
