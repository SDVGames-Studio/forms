extends Node
## Issue #756 (sub-issues #759 + #760): the LAN lobby must keep the
## connected players in sync with the host — the host's match
## parameters (turn time, night regime, spawn regime) ride the setup
## broadcast and the client's read-only form fields mirror them, and
## the host's START hands the match over instead of dumping the
## clients (the interim #760 notice was REPLACED by issue #761's real
## hand-off: the connection stays open and the clients enter the
## same match — its regression gate is tests/test_issue761.tscn).
##
## Run headless: godot --headless res://tests/test_issue756.tscn
## Exit code 0 = pass; the printed 756 verdicts are authoritative.

const PORT := 24599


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
	var _turn_time := 0.0
	var _night := false
	var _spawn := 0

	func run() -> void:
		var ok := true
		_backup()
		_backup_config()
		var phase_ok := await _phase_host_params()
		ok = phase_ok and ok
		phase_ok = await _phase_client_mirror()
		ok = phase_ok and ok
		phase_ok = await _phase_match_start_notice()
		ok = phase_ok and ok
		phase_ok = _phase_disconnect_reasons()
		ok = phase_ok and ok
		_restore()
		_restore_config()
		if ok:
			print("756 ok")
		else:
			print("756 FAIL")
		done.emit(ok)


	## The host's parameter edits (turn time, night regime, spawn
	## regime) must land in GameConfig AND in the broadcast payload
	## (LanSession.setup_params) so the clients receive them.
	func _phase_host_params() -> bool:
		var failures: Array[String] = []
		if not LanSession.host_game(PORT, "HostNick"):
			failures.append("could not host on port %d" % PORT)
		var menu = load("res://scenes/menus/LevelConfigMenu.tscn").instantiate()
		get_tree().root.add_child.call_deferred(menu)
		await get_tree().process_frame
		await get_tree().process_frame
		await get_tree().process_frame
		# Turn time: setting .value emits value_changed (the host's edit).
		menu._turn_time.value = 42.0
		# Night regime: button_pressed alone does not emit toggled —
		# emit the signal the CheckButton would emit on a real click.
		menu._night_regime.button_pressed = true
		menu._night_regime.emit_signal("toggled", true)
		# Spawn regime: select() alone does not emit item_selected.
		menu._spawn_regime.select(SpawnRegime.REGIME_DESIGNER)
		menu._spawn_regime.emit_signal("item_selected", SpawnRegime.REGIME_DESIGNER)
		await get_tree().process_frame
		if GameConfig.turn_time != 42.0:
			failures.append("host turn time edit lost: %s" % str(GameConfig.turn_time))
		if not GameConfig.night_regime:
			failures.append("host night regime edit lost")
		if GameConfig.spawn_regime != SpawnRegime.REGIME_DESIGNER:
			failures.append("host spawn regime edit lost: %s" % str(GameConfig.spawn_regime))
		var params: Dictionary = LanSession.setup_params
		if params.get("turn_time", 0.0) != 42.0:
			failures.append("turn time not in the broadcast payload: %s" % str(params))
		if not bool(params.get("night_regime", false)):
			failures.append("night regime not in the broadcast payload: %s" % str(params))
		if int(params.get("spawn_regime", -1)) != SpawnRegime.REGIME_DESIGNER:
			failures.append("spawn regime not in the broadcast payload: %s" % str(params))
		# Issue #761: the start hands the match over — the connection
		# must SURVIVE it (no clients are connected here; the client
		# side is test_issue761's scope).
		GameConfig.spawn_regime = SpawnRegime.REGIME_DESIGNER
		LanSession.begin_match("res://scenes/levels/Level1.tscn")
		if not LanSession.in_match:
			failures.append("begin_match did not enter the match state")
		if not LanSession.active:
			failures.append("begin_match closed the connection")
		menu.queue_free()
		LanSession.shutdown()
		if LanSession.setup_params.size() != 0:
			failures.append("shutdown did not reset the broadcast payload")
		if LanSession.in_match:
			failures.append("shutdown did not reset the match state")
		return _verdict("host-params", failures)


	## A connected player's read-only fields must mirror the host's
	## broadcast: _sync_setup applies the parameters to GameConfig and
	## the menu's form fields follow without emitting their signals.
	func _phase_client_mirror() -> bool:
		var failures: Array[String] = []
		# Stale local values — the broadcast must overwrite them.
		GameConfig.turn_time = 7.0
		GameConfig.night_regime = false
		GameConfig.spawn_regime = SpawnRegime.REGIME_GROUPED
		LanSession.active = true
		LanSession.is_host = false
		var menu = load("res://scenes/menus/LevelConfigMenu.tscn").instantiate()
		get_tree().root.add_child.call_deferred(menu)
		await get_tree().process_frame
		await get_tree().process_frame
		await get_tree().process_frame
		if menu._start_button.visible:
			failures.append("client sees the host's START button")
		# The host's broadcast (delivered straight to the client-side
		# handler, as the wire would).
		LanSession._sync_setup(GameConfig.teams.duplicate(true),
			{"path": "res://scenes/levels/Level1.tscn", "custom_stem": ""},
			{}, {"turn_time": 33.0, "night_regime": true,
				"spawn_regime": SpawnRegime.REGIME_DESIGNER})
		await get_tree().process_frame
		if GameConfig.turn_time != 33.0:
			failures.append("client GameConfig turn time not synced: %s" % str(GameConfig.turn_time))
		if not GameConfig.night_regime:
			failures.append("client GameConfig night regime not synced")
		if GameConfig.spawn_regime != SpawnRegime.REGIME_DESIGNER:
			failures.append("client GameConfig spawn regime not synced: %s" % str(GameConfig.spawn_regime))
		if menu._turn_time.value != 33.0:
			failures.append("client turn time field not mirrored: %s" % str(menu._turn_time.value))
		if not menu._night_regime.button_pressed:
			failures.append("client night regime field not mirrored")
		if menu._spawn_regime.selected != SpawnRegime.REGIME_DESIGNER:
			failures.append("client spawn regime field not mirrored: %s" % str(menu._spawn_regime.selected))
		if menu._turn_time.editable:
			failures.append("client turn time field editable")
		if not menu._night_regime.disabled or not menu._spawn_regime.disabled:
			failures.append("client parameter fields not disabled")
		if menu._status_label.visible:
			failures.append("match-start notice visible before any start")
		menu.queue_free()
		LanSession.shutdown()
		return _verdict("client-mirror", failures)


	## The host's START hands the match over (issue #761 replaced the
	## interim #760 notice): the client-side apply marks the session
	## in-match with match_started fired (the lobby menu changes the
	## scene on it), and a later disconnect says the host LEFT the
	## match — never a silent dump.
	func _phase_match_start_notice() -> bool:
		var failures: Array[String] = []
		LanSession.active = true
		LanSession.is_host = false
		LanSession.team_peers = {0: LanSession.my_peer_id()}
		var got_started: Array[bool] = []
		LanSession.match_started.connect(
			func() -> void: got_started.append(true))
		# The host's hand-off (delivered straight to the client-side
		# handler, as the wire would).
		LanSession._sync_match_start(GameConfig.teams.duplicate(true),
			{0: 1}, {"turn_time": 33.0, "night_regime": true,
				"spawn_regime": SpawnRegime.REGIME_DESIGNER},
			"res://scenes/levels/Level1.tscn", "")
		await get_tree().process_frame
		if got_started.is_empty():
			failures.append("match hand-off not registered by the client")
		if not LanSession.in_match:
			failures.append("client not in the match after the hand-off")
		if not LanSession.host_started:
			failures.append("hand-off flag not set")
		# The connection then drops because the host left mid-match.
		# (GDScript lambdas capture by value — the reason lands in an
		# array so the test can read it back.)
		var reasons: Array[String] = []
		LanSession.connection_lost.connect(func(r: String) -> void: reasons.append(r))
		LanSession._on_server_disconnected()
		await get_tree().process_frame
		await get_tree().process_frame
		var reason := reasons[0] if reasons.size() > 0 else ""
		if not reason.contains("left the match"):
			failures.append("disconnect reason does not say the host left the match: %s" % reason)
		if LanSession.active:
			failures.append("session still alive after the host left")
		return _verdict("match-start-notice", failures)


	## Without a start notice the disconnect reason stays the old
	## honest "the host closed the game".
	func _phase_disconnect_reasons() -> bool:
		var failures: Array[String] = []
		LanSession.active = true
		LanSession.is_host = false
		var reasons: Array[String] = []
		LanSession.connection_lost.connect(func(r: String) -> void: reasons.append(r))
		LanSession._on_server_disconnected()
		var reason := reasons[0] if reasons.size() > 0 else ""
		if not reason.contains("closed"):
			failures.append("plain disconnect reason wrong: %s" % reason)
		return _verdict("disconnect-reasons", failures)


	func _verdict(phase: String, failures: Array[String]) -> bool:
		if failures.is_empty():
			print("756 %s ok" % phase)
			return true
		for failure in failures:
			push_error("756 %s FAIL: %s" % [phase, failure])
		return false


	func _backup() -> void:
		var file := FileAccess.open(LanSession.SETTINGS_PATH, FileAccess.READ)
		if file != null:
			_settings_backup = file.get_buffer(file.get_length())
			_had_settings = true


	func _restore() -> void:
		if _had_settings:
			var file := FileAccess.open(LanSession.SETTINGS_PATH, FileAccess.WRITE)
			file.store_buffer(_settings_backup)
		else:
			DirAccess.remove_absolute(LanSession.SETTINGS_PATH)


	func _backup_config() -> void:
		_turn_time = GameConfig.turn_time
		_night = GameConfig.night_regime
		_spawn = GameConfig.spawn_regime


	func _restore_config() -> void:
		GameConfig.turn_time = _turn_time
		GameConfig.night_regime = _night
		GameConfig.spawn_regime = _spawn
