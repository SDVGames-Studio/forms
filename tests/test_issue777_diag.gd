extends Node
## Issue #777 rework regression — the stuck-start diagnostic and the
## one-team hardening.
##
## Section 1: a start that can never complete (a level staged with NO
## enemy side — the first-team roll retries forever, exactly the
## "Rolling for the first team..." wedge) must trip StartDiag's dump:
## environment + match state, on screen and in last_dump.
## Section 2: a HEALTHY start never trips it.
## Section 3: GameConfig._sanitize_teams pads a one-team set back to
## two, and _apply_extra_team is bounds-safe for an out-of-range deal.

func _ready() -> void:
	var driver := Driver.new()
	get_tree().root.add_child.call_deferred(driver)

class Driver extends Node:
	var failures := 0

	func _ready() -> void:
		run()

	func run() -> void:
		await section_stuck_level()
		await section_healthy_level()
		section_harden()
		if failures == 0:
			print("777 DIAG TEST: ALL OK")
			get_tree().quit(0)
		else:
			print("777 DIAG TEST: ", failures, " FAILURE(S)")
			get_tree().quit(3)

	func section_stuck_level() -> void:
		print("=== 777 DIAG 1: level with no enemy side ===")
		GameConfig.teams = GameConfig.default_teams()
		GameConfig._sync_from_teams()
		GameConfig.spawn_regime = 2
		StartDiag.last_dump = []
		var level = load("res://scenes/levels/Level1.tscn").instantiate()
		get_tree().root.add_child(level)
		# Strip the enemy side in the SAME frame the level enters — before
		# TurnController's first scan ever sees it: the roll then retries
		# forever (it never SAW an enemy, so the wipe-end path does not
		# fire either) — the wedged "Rolling..." state.
		for fig in get_tree().get_nodes_in_group("enemy_team"):
			fig.queue_free()
		await get_tree().create_timer(StartDiag.STUCK_START_DIAG + 2.5).timeout
		var dump: Array[String] = StartDiag.last_dump
		for line in dump:
			print("  ", line)
		var joined := "\n".join(dump)
		var ok := dump.size() > 3 and joined.contains("enemy_figures=0") \
				and joined.contains("engine=") and joined.contains("paused=")
		print("  RESULT stuck-level: dump_fired=", dump.size() > 0, " ok=", ok)
		if not ok:
			failures += 1
		# cleanup
		TurnController.active_team = ""
		TurnController.game_over = false
		TurnController._stall_wait = 0.0
		TurnController._roll_wait = 0.0
		StartDiag.last_dump = []
		for n in get_tree().get_nodes_in_group("level"):
			n.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame

	func section_healthy_level() -> void:
		print("=== 777 DIAG 2: healthy start ===")
		GameConfig.teams = GameConfig.default_teams()
		GameConfig._sync_from_teams()
		StartDiag.last_dump = []
		var level = load("res://scenes/levels/Level1.tscn").instantiate()
		get_tree().root.add_child.call_deferred(level)
		await get_tree().create_timer(StartDiag.STUCK_START_DIAG + 2.0).timeout
		var began := TurnController.active_team != "" or TurnController.game_over
		var clean := StartDiag.last_dump.is_empty()
		print("  RESULT healthy: began=", began, " no_dump=", clean)
		if not (began and clean):
			failures += 1
		TurnController.active_team = ""
		TurnController.game_over = false
		TurnController._stall_wait = 0.0
		TurnController._roll_wait = 0.0
		StartDiag.last_dump = []
		for n in get_tree().get_nodes_in_group("level"):
			n.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame

	func section_harden() -> void:
		print("=== 777 DIAG 3: one-team hardening ===")
		var one: Array = [GameConfig.default_teams()[0]]
		var padded: Array = GameConfig._sanitize_teams(one)
		var pad_ok := padded.size() >= 2
		print("  RESULT sanitize pad: size=", padded.size(), " ok=", pad_ok)
		if not pad_ok:
			failures += 1
		GameConfig.teams = one
		GameConfig._sync_from_teams()
		var npc := Node2D.new()
		var ret: Node = GameConfig._apply_extra_team(null, npc, 5)
		var guard_ok := ret == npc
		print("  RESULT deal guard: returned_npc=", guard_ok)
		if not guard_ok:
			failures += 1
		npc.free()
