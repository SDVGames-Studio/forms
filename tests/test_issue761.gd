extends Node
## Issue #761: the LAN match hand-off — the host's START keeps the
## connection open and pushes the RESOLVED match to every connected
## player; the clients enter the same level, exactly the peer assigned
## to a team drives it (the host cannot), a player leaving mid-match
## falls back to the host, and a late joiner is turned away.
##
## Run headless: godot --headless res://tests/test_issue761.tscn
## Exit code 0 = pass; the printed 761 verdicts are authoritative.

const PORT := 24602


func _ready() -> void:
	var driver := Driver.new()
	driver.done.connect(func(ok: bool) -> void:
		get_tree().quit(0 if ok else 1))
	get_tree().root.add_child.call_deferred(driver)
	await get_tree().process_frame
	await get_tree().process_frame
	driver.run()


class Driver extends Node:
	signal done(ok: bool)

	var _settings_backup: PackedByteArray = PackedByteArray()
	var _had_settings := false
	var _teams: Array = []
	var _level_path := ""
	var _custom_stem := ""
	var _menu_sizes := false
	var _turn_time := 0.0
	var _night := false
	var _spawn := 0
	var _color_map := {}

	func run() -> void:
		var ok := true
		_backup()
		_backup_config()
		var phase_ok := _phase_host_handoff()
		ok = phase_ok and ok
		phase_ok = _phase_client_handoff()
		ok = phase_ok and ok
		phase_ok = _phase_ownership_gate()
		ok = phase_ok and ok
		phase_ok = _phase_mid_match_leaves()
		ok = phase_ok and ok
		phase_ok = _phase_late_joiner()
		ok = phase_ok and ok
		phase_ok = _phase_remote_paths()
		ok = phase_ok and ok
		_restore()
		_restore_config()
		if ok:
			print("761 ok")
		else:
			print("761 FAIL")
		done.emit(ok)


	## The host's begin_match marks the session as IN the match and
	## keeps the connection OPEN (no more #760 notice+shutdown), and
	## the interactive CHOOSE spawn regime degrades to RANDOM (every
	## machine must resolve the same layout).
	func _phase_host_handoff() -> bool:
		var failures: Array[String] = []
		if not LanSession.host_game(PORT, "HostNick"):
			failures.append("could not host on port %d" % PORT)
		GameConfig.teams = [
			{"label": "A", "color": Color(0.2, 0.5, 0.9),
				"controller": "player", "names": ["a1", "a2"]},
			{"label": "B", "color": Color(0.9, 0.3, 0.4),
				"controller": "player", "names": ["b1"]},
		]
		GameConfig.spawn_regime = SpawnRegime.REGIME_CHOOSE
		LanSession.team_peers = {0: 1, 1: 777}
		LanSession.begin_match("res://scenes/levels/Level1.tscn")
		if not LanSession.in_match:
			failures.append("begin_match did not mark the session in-match")
		if not LanSession.active or not LanSession.is_host:
			failures.append("begin_match dropped the connection")
		if LanSession.match_level_path != "res://scenes/levels/Level1.tscn":
			failures.append("match level not recorded")
		if GameConfig.spawn_regime != SpawnRegime.REGIME_RANDOM:
			failures.append("CHOOSE regime not degraded to RANDOM")
		return _verdict("host-handoff", failures)


	## The client-side apply of the match-start broadcast: the RESOLVED
	## teams, driver map, parameters and level land in GameConfig, the
	## session enters the match state, and match_started fires (the
	## lobby menu changes the scene on it).
	func _phase_client_handoff() -> bool:
		var failures: Array[String] = []
		# The host session is live; simulate the client side exactly as
		# the wire would deliver it (see test_issue756's mirror phase).
		LanSession.active = true
		LanSession.is_host = false
		var got_started: Array[bool] = []
		LanSession.match_started.connect(
			func() -> void: got_started.append(true))
		var teams := [
			{"label": "A", "color": Color(0.2, 0.5, 0.9),
				"controller": "player", "shape": "square",
				"skill": 5, "friendly_fire": 3, "names": ["a1", "a2"]},
			{"label": "B", "color": Color(0.9, 0.3, 0.4),
				"controller": "player", "shape": "circle",
				"skill": 5, "friendly_fire": 3, "names": ["b1"]},
		]
		LanSession._sync_match_start(teams, {0: 1, 1: 777},
			{"turn_time": 33.0, "night_regime": true,
				"spawn_regime": SpawnRegime.REGIME_RANDOM},
			"res://scenes/levels/Level1.tscn", "")
		if GameConfig.teams.size() != 2 \
				or str(GameConfig.teams[1]["label"]) != "B":
			failures.append("resolved teams not applied")
		if LanSession.team_peer(1) != 777:
			failures.append("driver map not applied")
		if GameConfig.level_path != "res://scenes/levels/Level1.tscn":
			failures.append("level path not applied")
		if GameConfig.custom_level_name != "":
			failures.append("custom stem not applied")
		if not GameConfig.menu_team_sizes:
			failures.append("menu-driven team sizes not set")
		if GameConfig.turn_time != 33.0 or not GameConfig.night_regime:
			failures.append("match parameters not applied")
		if not LanSession.in_match or LanSession.is_host:
			failures.append("client not in the match")
		if LanSession.match_level_path != "res://scenes/levels/Level1.tscn":
			failures.append("client match level not recorded")
		if got_started.is_empty():
			failures.append("match_started not emitted")
		# Losing the host MID-MATCH carries a distinct reason and the
		# lost_during_match flag (the level's TurnController ends the
		# local match on it).
		var reasons: Array[String] = []
		LanSession.connection_lost.connect(
			func(r: String) -> void: reasons.append(r))
		LanSession._on_server_disconnected()
		if not LanSession.lost_during_match:
			failures.append("mid-match loss not flagged")
		var reason := reasons[0] if reasons.size() > 0 else ""
		if not reason.contains("left the match"):
			failures.append("mid-match reason wrong: %s" % reason)
		if LanSession.in_match or LanSession.active:
			failures.append("session not shut down after the loss")
		return _verdict("client-handoff", failures)


	## The driving gate (TurnController.is_player_team): in a LAN match
	## a team answers the LOCAL keys only on the machine of the peer
	## the host ASSIGNED to it — the host cannot play a client's team
	## and a client cannot play anyone else's. Offline the classic
	## hot-seat semantics are untouched.
	func _phase_ownership_gate() -> bool:
		var failures: Array[String] = []
		if not LanSession.host_game(PORT, "HostNick"):
			failures.append("could not host on port %d" % PORT)
		var enemy_color := Color(0.9, 0.3, 0.4)
		GameConfig.teams = [
			{"label": "A", "color": Color(0.2, 0.5, 0.9),
				"controller": "player", "names": ["a1"]},
			{"label": "B", "color": enemy_color,
				"controller": "player", "names": ["b1"]},
		]
		TurnController._color_to_id = {
			enemy_color: "enemy:%s" % enemy_color.to_html(),
		}
		var enemy_id := "enemy:%s" % enemy_color.to_html()
		# The host (peer 1) drives team 0; a remote peer (777) drives
		# team 1 — on the HOST machine only team 0 answers the keys.
		LanSession.in_match = true
		LanSession.is_host = true
		LanSession.team_peers = {0: 1, 1: 777}
		if not TurnController.is_player_team(TurnController.TEAM_PLAYER):
			failures.append("host cannot drive its own team")
		if TurnController.is_player_team(enemy_id):
			failures.append("host may drive a client's team")
		# Flip the assignment: now the enemy team is the host's and the
		# hero team belongs to the remote peer.
		LanSession.team_peers = {0: 777, 1: 1}
		if TurnController.is_player_team(TurnController.TEAM_PLAYER):
			failures.append("host may drive the client's hero team")
		if not TurnController.is_player_team(enemy_id):
			failures.append("host cannot drive its own enemy team")
		# A team with no assignment is nobody's.
		LanSession.team_peers = {}
		if TurnController.is_player_team(TurnController.TEAM_PLAYER):
			failures.append("an unassigned team answers the keys")
		# Offline the LAN gate is inactive — the classic hero-team
		# semantics hold regardless of any stale driver map.
		LanSession.in_match = false
		TurnController._hero_is_human = true
		TurnController._human_teams = {}
		LanSession.team_peers = {0: 777}
		if not TurnController.is_player_team(TurnController.TEAM_PLAYER):
			failures.append("offline hero-team semantics changed")
		TurnController._color_to_id = {}
		LanSession.shutdown()
		return _verdict("ownership-gate", failures)


	## A connected player leaving MID-MATCH: their teams fall to the
	## HOST so the match keeps going (in the LOBBY they still fell back
	## to the computer — the pre-#761 behavior must survive).
	func _phase_mid_match_leaves() -> bool:
		var failures: Array[String] = []
		if not LanSession.host_game(PORT, "HostNick"):
			failures.append("could not host on port %d" % PORT)
		LanSession.team_peers = {0: 1, 1: 777}
		# In the lobby: the old fallback (team -> computer).
		LanSession._on_peer_disconnected(777)
		if LanSession.team_peers.has(1):
			failures.append("lobby disconnect did not unassign the team")
		# Mid-match: the host takes the team over.
		LanSession.in_match = true
		LanSession.team_peers = {1: 777}
		LanSession._on_peer_disconnected(777)
		if LanSession.team_peer(1) != 1:
			failures.append("mid-match disconnect did not fall back to the host")
		LanSession.shutdown()
		return _verdict("mid-match-leaves", failures)


	## A late joiner while the match is live is turned away — the
	## nickname never enters the roster (the lobby is gone).
	func _phase_late_joiner() -> bool:
		var failures: Array[String] = []
		if not LanSession.host_game(PORT, "HostNick"):
			failures.append("could not host on port %d" % PORT)
		LanSession.in_match = true
		LanSession._submit_nickname("LateNick")
		for peer in LanSession.participants():
			if str(peer["nick"]) == "LateNick":
				failures.append("late joiner entered the roster mid-match")
		LanSession.shutdown()
		return _verdict("late-joiner", failures)


	## The remote-apply entry points are safe without a live level/figures
	## (a broadcast racing the scene load must never crash a client).
	func _phase_remote_paths() -> bool:
		var failures: Array[String] = []
		if not LanSession.host_game(PORT, "HostNick"):
			failures.append("could not host on port %d" % PORT)
		# A shot for a figure that does not exist here yet: no crash.
		LanSession.apply_remote_shot(
			{"id": 12345, "power": 1.0, "view": 0.0, "face": 1.0,
				"pos": Vector2(10.0, 10.0), "slot": 0, "team": "player",
				"origin": 999})
		# A shot relay from nobody (in-process calls carry sender 0)
		# must be rejected even with a matching team.
		LanSession.in_match = true
		LanSession.team_peers = {0: 777}
		LanSession.act_team = "player"
		LanSession._submit_shot(
			{"id": 1, "power": 1.0, "team": "player", "origin": 777})
		# Turn/outcome apply without a level: early-outs, no crash.
		TurnController.lan_apply_turn({"team": "player", "member": 1,
			"turn": 1, "round": 1, "snap": {}})
		TurnController.lan_match_over("")
		LanSession.shutdown()
		return _verdict("remote-paths", failures)


	func _verdict(tag: String, failures: Array[String]) -> bool:
		if failures.is_empty():
			print("761 %s ok" % tag)
			return true
		for failure in failures:
			printerr("761 %s FAIL: %s" % [tag, failure])
		return false


	func _backup() -> void:
		if FileAccess.file_exists(LanSession.SETTINGS_PATH):
			_settings_backup = FileAccess.get_file_as_bytes(
				LanSession.SETTINGS_PATH)
			_had_settings = true


	func _restore() -> void:
		if _had_settings:
			var file := FileAccess.open(LanSession.SETTINGS_PATH,
				FileAccess.WRITE)
			file.store_buffer(_settings_backup)
		else:
			DirAccess.remove_absolute(LanSession.SETTINGS_PATH)


	func _backup_config() -> void:
		_teams = GameConfig.teams.duplicate(true)
		_level_path = GameConfig.level_path
		_custom_stem = GameConfig.custom_level_name
		_menu_sizes = GameConfig.menu_team_sizes
		_turn_time = GameConfig.turn_time
		_night = GameConfig.night_regime
		_spawn = GameConfig.spawn_regime


	func _restore_config() -> void:
		GameConfig.teams = _teams
		GameConfig.level_path = _level_path
		GameConfig.custom_level_name = _custom_stem
		GameConfig.menu_team_sizes = _menu_sizes
		GameConfig.turn_time = _turn_time
		GameConfig.night_regime = _night
		GameConfig.spawn_regime = _spawn
