extends Node
## LAN session autoload (issue #649): the ENet peer and the player
## roster of a LAN game, OUTLIVING the menu scenes. The LAN menu
## starts/joins the game (every player with a NICKNAME), and the level
## setup menu (LevelConfigMenu) becomes the SHARED lobby the host and
## the connected players all sit in while the host builds the match.
##
## The host is the authority: a joining client submits its nickname,
## the host owns the team set (GameConfig.teams) and the per-team
## driver assignments (team index → peer id in team_peers) and
## broadcasts the whole setup after every change. A connected player
## may edit exactly the teams the host assigned to them (name, color,
## members) — the edit travels to the host as a request and comes
## back inside the next setup broadcast. Issue #756: the broadcast
## carries the MATCH PARAMETERS too (turn time, night regime, spawn
## regime — the clients' read-only form fields follow the host).
## Issue #761: the lobby hand-off became the real one — the host's
## START keeps the connection OPEN and every connected player ENTERS
## the same match: the host owns the turn order and broadcasts the
## turn state (plus the authoritative figure snapshot at every turn
## boundary); exactly the peer assigned to a team drives it (the host
## can no longer play a team assigned to a connected player); the
## acting peer's shot is replicated so every machine re-simulates the
## same shot from the same pose. Relayed movement and full physics/
## terrain state replication remain follow-up work.

signal players_changed
signal setup_changed
signal client_connected
signal connection_lost(reason: String)
## Issue #756 (sub-issue #760): emitted on a CLIENT when the host
## hands the match over — since #761 this is the REAL hand-off: the
## broadcast has already filled GameConfig, and the client enters the
## same level the host runs.
signal match_started

## The nickname persists between runs (user://lan_settings.cfg).
const SETTINGS_PATH := "user://lan_settings.cfg"
const NICK_KEY := "nickname"
const NICK_MAX := 16
## Room for a comfortable local lobby (host + 7 joiners) — mirrors
## the LanMenu constant.
const MAX_CLIENTS := 7

## True while a LAN game is live (hosted or joined).
var active := false
## True on the hosting machine — the authority of the lobby.
var is_host := false
## This player's nickname, set when hosting/joining.
var nickname := ""
## The host's driver assignments: team index → peer id (1 = the
## host). A team without an entry is computer-driven.
var team_peers: Dictionary = {}
## The host's last broadcast level pick (clients mirror it).
var setup_level: Dictionary = {}
## Issue #756 (sub-issue #759): the host's last broadcast match
## parameters — {turn_time: float, night_regime: bool,
## spawn_regime: int} — so a client mirrors the host's form.
var setup_params: Dictionary = {}
## Issue #756 (sub-issue #760): true on a client once the host
## handed the match over (kept for the lobby's Back-guard; the match
## itself is issue #761).
var host_started := false

## Issue #761: true while a SYNCHRONIZED LAN match runs — set by the
## host's begin_match() and by the clients' _sync_match_start, and
## reset by shutdown(). While true the connection stays open and the
## match flows over the wire (turn state, snapshots, shot relays).
var in_match := false
## Issue #761: the level scene the synchronized match runs in (the
## host's resolved pick, mirrored by the clients).
var match_level_path := ""
## Issue #761: the host's match world — {order: Array[String],
## spawns: {lan_id: Vector2}} — broadcast once the host's level is
## staged; a client buffers it here until its own level is up.
var match_world := {}
## Issue #777: the host's LAST turn broadcast — {team, member, snap}.
## A client whose lobby menu opened AFTER the host's START (the
## match_started signal was lost to the race — see LevelConfigMenu's
## catch-up) enters the level late; the turn broadcasts that flew by
## while it had no level are otherwise gone, and it would sit in its
## own first-team roll until the host's NEXT turn boundary. The last
## payload is kept here so the late client aligns the moment its
## level stages.
var match_turn := {}
## Issue #761: the team id whose turn it is, published by the host's
## TurnController so the shot relay can reject out-of-turn shots.
var act_team := ""
## Issue #761: set right before connection_lost fires when the loss
## happened DURING a synchronized match (the match cannot continue
## without the host — TurnController shows the end state instead of
## grinding on locally).
var lost_during_match := false

var _players: Dictionary = {}
var _setup_open := false


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


# ------------------------------------------------------ host / join --

func host_game(port: int, nick: String) -> bool:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port, MAX_CLIENTS) != OK:
		return false
	_set_nickname(nick)
	multiplayer.multiplayer_peer = peer
	active = true
	is_host = true
	team_peers = {}
	setup_level = {}
	setup_params = {}
	host_started = false
	in_match = false
	match_level_path = ""
	match_world = {}
	match_turn = {}
	act_team = ""
	lost_during_match = false
	_setup_open = false
	_players = {1: nickname}
	players_changed.emit()
	return true


func join_game(address: String, port: int, nick: String) -> bool:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, port) != OK:
		return false
	_set_nickname(nick)
	multiplayer.multiplayer_peer = peer
	active = true
	is_host = false
	team_peers = {}
	setup_level = {}
	setup_params = {}
	host_started = false
	in_match = false
	match_level_path = ""
	match_world = {}
	match_turn = {}
	act_team = ""
	lost_during_match = false
	_setup_open = false
	_players = {}
	return true


func shutdown() -> void:
	var peer := multiplayer.multiplayer_peer
	if peer is ENetMultiplayerPeer:
		peer.close()
	# Back to a clean offline api: a closed ENet peer must not linger
	# as the active peer (assigning null does not reset it).
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	active = false
	is_host = false
	team_peers = {}
	setup_level = {}
	setup_params = {}
	host_started = false
	in_match = false
	match_level_path = ""
	match_world = {}
	match_turn = {}
	act_team = ""
	lost_during_match = false
	_setup_open = false
	_players = {}


# --------------------------------------------------------- identity --

## The nickname stored from the previous run ("" when none).
func saved_nickname() -> String:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) == OK:
		var stored := str(config.get_value("lan", NICK_KEY, ""))
		if not stored.is_empty():
			return stored
	return ""


func _set_nickname(nick: String) -> void:
	var cleaned := nick.strip_edges().substr(0, NICK_MAX)
	if cleaned.is_empty():
		cleaned = "Player"
	nickname = cleaned
	var config := ConfigFile.new()
	config.set_value("lan", NICK_KEY, cleaned)
	config.save(SETTINGS_PATH)


func my_peer_id() -> int:
	return multiplayer.get_unique_id()


## Every participant, the host first then the joiners by peer id:
## [{peer: int, nick: String}, ...].
func participants() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var ids := _players.keys()
	ids.sort()
	for id in ids:
		list.append({"peer": int(id), "nick": str(_players[id])})
	return list


## The nickname of one peer ("" when not known yet).
func player_nickname(peer_id: int) -> String:
	return str(_players.get(peer_id, ""))


## The peer driving a team (0 = the computer / nobody).
func team_peer(team_index: int) -> int:
	return int(team_peers.get(team_index, 0))


# ------------------------------------------------- host (authority) --

## Host: broadcast the whole setup (team set + driver assignments +
## the level pick + the match parameters, issue #756) so every
## client's setup menu mirrors this one.
func push_setup(level_choice: Dictionary) -> void:
	if not (active and is_host):
		return
	_setup_open = true
	setup_level = level_choice.duplicate(true)
	setup_params = {
		"turn_time": GameConfig.turn_time,
		"night_regime": GameConfig.night_regime,
		"spawn_regime": GameConfig.spawn_regime,
	}
	_sync_setup.rpc(GameConfig.teams.duplicate(true), setup_level,
		team_peers.duplicate(true), setup_params.duplicate(true))


## Client: send an edit of an assigned team to the host — the host
## applies it and rebroadcasts the setup.
func submit_team_change(team_index: int, team: Dictionary) -> void:
	if active and not is_host:
		_request_team_change.rpc_id(1, team_index, team)


@rpc("any_peer", "call_remote", "reliable")
func _submit_nickname(nick: String) -> void:
	if not (active and is_host):
		return
	var sender := multiplayer.get_remote_sender_id()
	# Issue #761: a late joiner while the match is live is turned away
	# — the lobby is gone; the match belongs to the connected players.
	if in_match:
		if sender > 0:
			_notify_match_busy.rpc_id(sender)
		return
	var cleaned := nick.strip_edges().substr(0, NICK_MAX)
	if cleaned.is_empty():
		cleaned = "Player %d" % sender
	_players[sender] = cleaned
	_sync_players.rpc(_players.duplicate(true))
	players_changed.emit()
	# A late joiner (the host already in the setup menu) gets the
	# current setup right away.
	if _setup_open:
		push_setup(setup_level)


@rpc("any_peer", "call_remote", "reliable")
func _request_team_change(team_index: int, team: Dictionary) -> void:
	if not (active and is_host):
		return
	var sender := multiplayer.get_remote_sender_id()
	if team_index < 0 or team_index >= GameConfig.teams.size():
		return
	# Only the player the host ASSIGNED to this team may edit it — and
	# never the driver choice itself.
	if int(team_peers.get(team_index, 0)) != sender:
		return
	team["controller"] = str(GameConfig.teams[team_index].get("controller", "computer"))
	GameConfig.teams[team_index] = team
	setup_changed.emit()
	push_setup(setup_level)


## Issue #761: the host's START — hand the RESOLVED match to every
## connected player and KEEP the connection open: the clients enter
## the same level (their _sync_match_start fills GameConfig and fires
## match_started), and the match then flows over the wire (turn state
## + snapshots from this host, shot relays from the acting peers).
## Call AFTER the teams are resolved (LevelConfigMenu's Start runs
## its set preparation first) and BEFORE the level scene change.
## The interactive CHOOSE spawn regime degrades to RANDOM here: the
## chooser has no per-peer placement relay yet, and every machine
## must resolve the SAME layout (the host's broadcast is the layout).
func begin_match(level_path: String) -> void:
	if not (active and is_host):
		return
	if GameConfig.spawn_regime == SpawnRegime.REGIME_CHOOSE:
		GameConfig.spawn_regime = SpawnRegime.REGIME_RANDOM
	in_match = true
	match_level_path = level_path
	act_team = ""
	match_world = {}
	match_turn = {}
	_sync_match_start.rpc(GameConfig.teams.duplicate(true),
		team_peers.duplicate(true),
		{
			"turn_time": GameConfig.turn_time,
			"night_regime": GameConfig.night_regime,
			"spawn_regime": GameConfig.spawn_regime,
		},
		level_path, GameConfig.custom_level_name)

## Issue #761: host — publish the match world (turn order + the
## resolved spawn spots) once the host's level is staged; the clients
## buffer it and align before their first turn. Called by the host's
## TurnController at the start of its roll.
func push_world(order: Array, spawns: Dictionary) -> void:
	if not (active and is_host and in_match):
		return
	match_world = {"order": order.duplicate(),
		"spawns": spawns.duplicate(true)}
	_sync_world.rpc(match_world.duplicate(true))

## Issue #761: host — publish the authoritative turn state at every
## turn boundary (team, acting member, counters and the figure
## snapshot). Called by the host's TurnController from _begin_turn.
func push_turn_state(payload: Dictionary) -> void:
	if not (active and is_host and in_match):
		return
	_sync_turn.rpc(payload.duplicate(true))

## Issue #761: host — publish the match outcome ("" = draw). Called
## by the host's TurnController when its win check ends the match.
func push_match_over(winner: String) -> void:
	if not (active and is_host and in_match):
		return
	_sync_match_over.rpc(winner)

## Issue #761: host — publish the reassigned driver map (a connected
## player left mid-match: their teams fall to the host, the
## authority, so the match keeps going instead of idling).
func push_team_peers() -> void:
	if not (active and is_host):
		return
	_sync_team_peers.rpc(team_peers.duplicate(true))

## Issue #761: the acting peer reports its OWN shot — the host
## validates it really is that peer's turn and rebroadcasts it so
## every machine re-simulates the same shot. The state dictionary:
## {id, power, view, face, pos, slot, team, origin} (built by
## note_local_fire).
func note_local_fire(figure: Node2D, power: float, weapon: Node) -> void:
	if not in_match or not is_local_driver(figure):
		return
	var state := {
		"id": int(figure.get("lan_id")),
		"power": power,
		"view": float(figure.get("view_angle")),
		"face": float(weapon.get("facing_sign")) if weapon != null else 1.0,
		"pos": figure.global_position,
		"slot": int(weapon.get("selected_weapon")) if weapon != null else 0,
		"team": TurnController.team_id_of(figure),
		"origin": my_peer_id(),
	}
	if is_host:
		_sync_shot.rpc(state)
	else:
		_submit_shot.rpc_id(1, state)

## Issue #761: true when THIS machine's peer drives the given figure's
## team (the host id is 1; a team with no assignment is nobody's —
## computer/idle, never locally driven).
func is_local_driver(figure: Node) -> bool:
	if not in_match:
		return false
	var color = figure.get("team_color")
	if not (color is Color):
		return false
	for i in GameConfig.teams.size():
		var team_color = GameConfig.teams[i].get("color")
		if team_color is Color \
				and (team_color as Color).is_equal_approx(color):
			return int(team_peers.get(i, 0)) == my_peer_id()
	return false

## Issue #761: apply a remote shot on this machine — snap the acting
## figure to the driver's pose (position, aim, facing, weapon slot)
## and trigger the same fire. The local simulation then runs the same
## shot (positions/hp are re-aligned by the host's next turn
## snapshot; terrain carving may drift — see the issue's follow-ups).
func apply_remote_shot(state: Dictionary) -> void:
	var figure := _figure_by_lan(int(state.get("id", 0)))
	if figure == null or not is_instance_valid(figure):
		return
	var pos = state.get("pos")
	if pos is Vector2:
		figure.global_position = pos
		if figure is CharacterBody2D:
			(figure as CharacterBody2D).velocity = Vector2.ZERO
	figure.set("view_angle", float(state.get("view", 0.0)))
	var weapon: Node = figure.get_node_or_null("Weapon")
	if weapon != null:
		weapon.set("selected_weapon",
				clampi(int(state.get("slot", 0)), 0, 10))
		# The weapon's facing sign drives the aim direction (see
		# Weapon._process) — set it straight, bypassing the walk-derived
		# update, so the replicated shot points the same way.
		weapon.set("_facing", 1.0 if float(state.get("face", 1.0)) >= 0.0 else -1.0)
	figure.call("fire", float(state.get("power", 1.0)))

## Issue #761: the figure with the given LAN id (figures enter the
## tree in the same order on every machine — see Character.lan_id).
func _figure_by_lan(id: int) -> Node2D:
	if id <= 0:
		return null
	for group in ["player_team", "enemy_team"]:
		for figure in get_tree().get_nodes_in_group(group):
			if is_instance_valid(figure) \
					and int(figure.get("lan_id")) == id:
				return figure
	return null


# --------------------------------------------------- client (mirror) --

@rpc("authority", "call_remote", "reliable")
func _sync_players(players: Dictionary) -> void:
	if is_host:
		return
	_players = players.duplicate(true)
	players_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _sync_setup(teams: Array, level: Dictionary, peers: Dictionary,
		params: Dictionary) -> void:
	if is_host:
		return
	GameConfig.teams = teams
	team_peers = peers.duplicate(true)
	setup_level = level.duplicate(true)
	GameConfig.level_path = str(level.get("path", ""))
	GameConfig.custom_level_name = str(level.get("custom_stem", ""))
	# Issue #756 (sub-issue #759): the host's match parameters ride
	# the broadcast — the client's GameConfig mirrors them so the
	# (read-only) form fields can follow the host's edits.
	if params.has("turn_time"):
		GameConfig.turn_time = clampf(float(params["turn_time"]), 5.0, 120.0)
	if params.has("night_regime"):
		GameConfig.night_regime = bool(params["night_regime"])
	if params.has("spawn_regime"):
		GameConfig.spawn_regime = clampi(int(params["spawn_regime"]), 0,
				SpawnRegime.REGIME_LABELS.size() - 1)
	setup_changed.emit()


## Issue #761: the host's match hand-off — the RESOLVED teams, the
## driver assignments, the match parameters and the level scene.
## The client applies everything to GameConfig (exactly what the
## host's Start resolved), marks the session as IN the match and
## enters the level: the menu's match_started handler changes the
## scene. A custom level this device does not have is caught by the
## menu (its user://levels/<stem>.json is local to the host).
@rpc("authority", "call_remote", "reliable")
func _sync_match_start(teams: Array, peers: Dictionary, params: Dictionary,
		level_path: String, custom_stem: String) -> void:
	if is_host:
		return
	GameConfig.teams = teams
	team_peers = peers.duplicate(true)
	GameConfig.level_path = level_path
	GameConfig.custom_level_name = custom_stem
	GameConfig.menu_team_sizes = true
	if params.has("turn_time"):
		GameConfig.turn_time = clampf(float(params["turn_time"]), 5.0, 120.0)
	if params.has("night_regime"):
		GameConfig.night_regime = bool(params["night_regime"])
	if params.has("spawn_regime"):
		GameConfig.spawn_regime = clampi(int(params["spawn_regime"]), 0,
				SpawnRegime.REGIME_LABELS.size() - 1)
	GameConfig._sync_from_teams()
	in_match = true
	match_level_path = level_path
	act_team = ""
	match_world = {}
	match_turn = {}
	host_started = true
	match_started.emit()

## Issue #761: the host's match world (turn order + spawn spots) —
## buffered here; the client's TurnController applies it once its own
## level is staged (whichever of the two happens first).
@rpc("authority", "call_remote", "reliable")
func _sync_world(world: Dictionary) -> void:
	if is_host:
		return
	match_world = world.duplicate(true)

## Issue #761: the host's authoritative turn state — the client's
## TurnController aligns its active team/member with it and applies
## the figure snapshot (hp + positions).
@rpc("authority", "call_remote", "reliable")
func _sync_turn(payload: Dictionary) -> void:
	if is_host:
		return
	# Issue #777: keep the last turn state for a client whose level is
	# not up yet (the late hand-off race) — TurnController applies it
	# once the level stages.
	match_turn = payload.duplicate(true)
	TurnController.lan_apply_turn(payload)

## Issue #761: the host's match outcome ("" = draw) — the client's
## TurnController shows the same end state the host rolled.
@rpc("authority", "call_remote", "reliable")
func _sync_match_over(winner: String) -> void:
	if is_host:
		return
	TurnController.lan_match_over(winner)

## Issue #761: the reassigned driver map (a player left mid-match).
@rpc("authority", "call_remote", "reliable")
func _sync_team_peers(peers: Dictionary) -> void:
	if is_host:
		return
	team_peers = peers.duplicate(true)

## Issue #761: a client's shot relay — the host is the authority: the
## sender must be the peer ASSIGNED to the shot's team and it must
## be that team's turn. Valid shots are rebroadcast (every client
## re-simulates them; the host applies it locally right away).
@rpc("any_peer", "call_remote", "reliable")
func _submit_shot(state: Dictionary) -> void:
	if not (active and is_host and in_match):
		return
	var sender := multiplayer.get_remote_sender_id()
	var team := str(state.get("team", ""))
	var index := _team_index_for_id(team)
	if sender <= 0 or index < 0 or int(team_peers.get(index, 0)) != sender:
		return
	if act_team != team:
		return
	_sync_shot.rpc(state)
	apply_remote_shot(state)

## Issue #761: a replicated shot — every machine EXCEPT the one that
## fired it re-simulates it from the driver's pose (the origin peer
## already ran its own fire; the host applied the relay directly).
@rpc("authority", "call_remote", "reliable")
func _sync_shot(state: Dictionary) -> void:
	if is_host:
		return
	if int(state.get("origin", 0)) == my_peer_id():
		return
	apply_remote_shot(state)

## Issue #761: the host is mid-match — a late joiner is turned away
## with a clear reason instead of landing in a dead lobby.
@rpc("any_peer", "call_remote", "reliable")
func _notify_match_busy() -> void:
	if is_host:
		return
	shutdown()
	lost_during_match = false
	connection_lost.emit("The host is already in a match — try again later.")

## Issue #761: the configured team index of a LAN team id (the hero
## team is index 0; an enemy-color id resolves through the team
## colors). Returns -1 when unknown.
func _team_index_for_id(team_id: String) -> int:
	if team_id == TurnController.TEAM_PLAYER:
		return 0
	for team in GameConfig.teams:
		var color = team.get("color")
		if color is Color and "enemy:%s" % (color as Color).to_html() == team_id:
			return GameConfig.teams.find(team)
	return -1


# ---------------------------------------------------- ENet callbacks --

func _on_peer_connected(_id: int) -> void:
	# The newcomer's nickname arrives with its _submit_nickname RPC.
	players_changed.emit()


func _on_peer_disconnected(id: int) -> void:
	if is_host:
		_players.erase(id)
		if in_match:
			# Issue #761: a player leaving MID-MATCH — their teams fall to
			# the HOST (the authority): the match keeps going with every
			# team driven, instead of a remote team idling forever.
			var reassigned := false
			for team_index in team_peers.keys():
				if int(team_peers[team_index]) == id:
					team_peers[team_index] = 1
					reassigned = true
			if reassigned:
				push_team_peers()
			players_changed.emit()
			return
		# Teams the leaving player drove fall back to the computer.
		for team_index in team_peers.keys():
			if int(team_peers[team_index]) == id:
				team_peers.erase(team_index)
				if team_index < GameConfig.teams.size():
					GameConfig.teams[team_index]["controller"] = "computer"
		_sync_players.rpc(_players.duplicate(true))
		if _setup_open:
			push_setup(setup_level)
		setup_changed.emit()
	players_changed.emit()


func _on_connected_to_server() -> void:
	# The client is in — hand the host its nickname right away and
	# move into the shared level setup menu (issue #649).
	_submit_nickname.rpc_id(1, nickname)
	if not is_host:
		client_connected.emit()


func _on_connection_failed() -> void:
	shutdown()
	connection_lost.emit(
		"Could not connect — check the address and port, and that a game is hosted.")


func _on_server_disconnected() -> void:
	# Issue #761: a loss DURING a synchronized match means the match
	# itself is over (the host owned the turn flow) — the flag is
	# captured first: shutdown() resets it.
	var was_in_match := in_match
	shutdown()
	if was_in_match:
		lost_during_match = true
		connection_lost.emit("The host left the match.")
	else:
		connection_lost.emit("The host closed the game.")
