extends Node
## Issue #777 rework (owner 2026-12-05): "the game doesn't begin when
## I run it (New game or Lan game) in the Godot, but the github pages
## build works" — the start-of-match watchdog that CANNOT be paused.
##
## Every reproduction harness on dev tip begins cleanly (the full menu
## flow with real clicks, all levels, all spawn regimes, the LAN
## regression pairs), so the owner's wedge is environment-specific and
## left NO trace to debug from. This autoload closes that gap: while a
## level is staged and no turn has begun, it watches — always, even
## while the tree is PAUSED (a paused TurnController stops watching by
## design, and a wedged pause is exactly one of the suspects) — and
## when the wait exceeds STUCK_START_DIAG it dumps EVERYTHING about the
## start state:
##   - on screen through DebugInfo.log (debug mode) — the owner sees
##     it the moment the game wedges;
##   - through print() — the editor's console / remote debugger;
##   - into user://logs/start_diag.log — survives the session, one
##     block per wedged start.
## The dump records the environment itself (engine version, editor /
## debug / web features, viewport size) plus the whole match-flow
## state, so the NEXT owner repro answers "why" on its own.
##
## It only ever OBSERVES — no state is changed, nothing recovers, no
## input is consumed. Legitimate waits are excluded: the CHOOSE
## regime's placement phase (the tree is paused WITH a live chooser),
## the in-game menu's own pause, and a LAN client awaiting the host's
## world broadcast.

## Seconds without a first turn (beyond every legitimate wait) that
## trip the dump: twice ROLL_WATCHDOG plus the roll's own flicker —
## a healthy start is well under 4 s.
const STUCK_START_DIAG := 8.0
## Where the durable dump lands (one block per wedged start).
const DIAG_PATH := "user://logs/start_diag.log"

## Seconds accumulated in the current not-yet-begun state.
var _wait := 0.0
## One dump per wedged start (re-armed when a turn begins or the level
## goes away).
var _fired := false

## The last fired dump's lines — public for tests (and for the owner's
## immediate on-screen read).
var last_dump: Array[String] = []


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var level: Node = tree.get_first_node_in_group("level")
	if level == null or TurnController.active_team != "" \
			or TurnController.game_over:
		_wait = 0.0
		_fired = false
		return
	# Legitimate waits: the chooser's placement pause, the player's own
	# pause menu, a LAN client waiting for the host's world.
	if tree.paused:
		var chooser := tree.get_first_node_in_group("spawn_chooser")
		var panel = InGameMenu.get("_panel")
		if chooser != null or (panel != null and panel.visible):
			_wait = 0.0
			return
	if TurnController.get("_lan_awaiting_world"):
		_wait = 0.0
		return
	_wait += delta
	if _wait < STUCK_START_DIAG or _fired:
		return
	_fired = true
	last_dump = _dump()
	for line in last_dump:
		DebugInfo.log(line)
		print(line)
	_write_file(last_dump)


## The full state snapshot of a wedged start.
func _dump() -> Array[String]:
	var tree := get_tree()
	var lines: Array[String] = []
	var level: Node = tree.get_first_node_in_group("level")
	lines.append("=== #777 stuck-start diagnostic %s ===" \
			% Time.get_datetime_string_from_system())
	lines.append("engine=%s editor=%s debug_build=%s web=%s platform=%s"
			% [Engine.get_version_info().get("string", "?"),
			OS.has_feature("editor"), OS.is_debug_build(),
			OS.has_feature("web"), OS.get_name()])
	lines.append("viewport=%s paused=%s scene=%s spawn_regime=%s"
			% [str(tree.root.size), tree.paused,
			tree.current_scene.name if tree.current_scene != null else "<none>",
			GameConfig.spawn_regime])
	var players := tree.get_nodes_in_group("player_team")
	var enemies := tree.get_nodes_in_group("enemy_team")
	lines.append("player_figures=%d enemy_figures=%d level=%s"
			% [players.size(), enemies.size(),
			str(level.scene_file_path if level != null else "<freed>")])
	var visible_enemies := 0
	for fig in enemies:
		if fig is CanvasItem and (fig as CanvasItem).visible:
			visible_enemies += 1
	lines.append("visible_enemies=%d teams_scanned=%s saw_enemy=%s"
			% [visible_enemies,
			str(TurnController.get("_teams")),
			str(TurnController.get("_saw_enemy_team"))])
	lines.append("switching=%s stall_wait=%s roll_wait=%s chooser=%s"
			% [TurnController._switching,
			str(TurnController.get("_stall_wait")),
			str(TurnController.get("_roll_wait")),
			str(tree.get_first_node_in_group("spawn_chooser") != null)])
	var panel = InGameMenu.get("_panel")
	lines.append("menu_open=%s lan: in_match=%s host=%s awaiting_world=%s host_started=%s"
			% [str(panel != null and panel.visible),
			LanSession.in_match, LanSession.is_host,
			str(TurnController.get("_lan_awaiting_world")),
			str(LanSession.get("host_started"))])
	var peer := multiplayer.multiplayer_peer
	lines.append("lan_peer=%s peer_status=%s configured_teams=%d"
			% [str(peer),
			str((peer as MultiplayerPeer).get_connection_status()) if peer != null else "-",
			GameConfig.teams.size()])
	lines.append("level_path=%s" % GameConfig.level_path)
	return lines


## Append the dump block to user://logs/start_diag.log (created on
## first write; the logs directory already exists for engine logs).
func _write_file(lines: Array[String]) -> void:
	var mode := FileAccess.WRITE_READ \
			if FileAccess.file_exists(DIAG_PATH) else FileAccess.WRITE
	var f := FileAccess.open(DIAG_PATH, mode)
	if f == null:
		print("#777 diag: could not write ", DIAG_PATH,
				" (", FileAccess.get_open_error(), ")")
		return
	f.seek_end()
	for line in lines:
		f.store_line(line)
	f.close()
