extends Node
## Menu adaptation checks — docs/ui/main_menu.md §9, milestone M4
## hardening (2026-11-14): the MenuAdapt tables behave monotonically and
## clamp sanely; every #348 template screen adapts at small widths
## (tighter margins + column gap, smaller title, subtitle/accent rule
## yield their space, nav buttons slim) and restores the desktop look
## at the base width; no template screen pollutes the gameplay "level"
## group. Headless asserts layout STATE, not rendered pixels.
## Issue #757 adds regression asserts: the title label's minimum width
## carries its text width (clip_text alone collapsed it to ~zero and
## cropped the brand title on every canvas class with room to spare).
##
## Run headless: godot --headless res://tests/test_menu_adaptation.tscn
## Exit code 0 = pass; the printed ADAPT ok= verdict is authoritative.

func _ready() -> void:
	var driver := MenuAdaptDriver.new()
	driver.done.connect(func(ok: bool) -> void:
		get_tree().quit(0 if ok else 1))
	get_tree().root.add_child.call_deferred(driver)
	await get_tree().process_frame
	await get_tree().process_frame
	driver.run()


class MenuAdaptDriver extends Node:
	signal done(ok: bool)

	const TEMPLATE_SCENES := [
		"res://scenes/Main.tscn",
		"res://scenes/menus/SettingsMenu.tscn",
		"res://scenes/menus/TeamMenu.tscn",
		"res://scenes/menus/HotkeysMenu.tscn",
		"res://scenes/menus/DebugMenu.tscn",
		"res://scenes/menus/GraphicsMenu.tscn",
		# LevelConfigMenu left the #348 template family in the issue #647
		# rework (brand is a top header, form beside the teams panel — no
		# Columns/Nav brand+nav shape to adapt), so it is not asserted here.
		"res://scenes/menus/AudioMenu.tscn",
	]

	func run() -> void:
		var ok := true

		# --- Adaptation tables (pure logic, deterministic). ---
		var tables_ok := MenuAdapt.margins(1920.0) == 72 \
			and MenuAdapt.margins(1152.0) == 72 \
			and MenuAdapt.margins(640.0) == 40 \
			and MenuAdapt.margins(360.0) == 23 \
			and MenuAdapt.margins(120.0) == 16 \
			and MenuAdapt.title_size(1152.0) == 96 \
			and MenuAdapt.title_size(900.0) == 72 \
			and MenuAdapt.title_size(640.0) == 56 \
			and MenuAdapt.separation(1152.0) == 64 \
			and MenuAdapt.separation(900.0) == 32 \
			and MenuAdapt.separation(640.0) == 24 \
			and MenuAdapt.nav_width(1152.0) == 340 \
			and MenuAdapt.nav_width(900.0) == 300 \
			and MenuAdapt.nav_width(640.0) == 264 \
			and MenuAdapt.compact(640.0) \
			and not MenuAdapt.compact(800.0)
		print("ADAPT tables_ok=", tables_ok)
		ok = ok and tables_ok

		# --- Desktop behavior unchanged at the base width. ---
		var main: Control = load(TEMPLATE_SCENES[0]).instantiate()
		add_child(main)
		await get_tree().process_frame
		var desktop_ok: bool = _margins_of(main) == 72 \
			and _title_size_of(main) == 96 \
			and _subtitle_visible(main) \
			and main.get_node(
				"Layout/Columns/Nav").get_child(
				0).custom_minimum_size.x == 340
		print("ADAPT desktop=", desktop_ok)
		ok = ok and desktop_ok

		# --- Issue #757: the title is never cropped while the layout has
		# room — clip_text collapses a Label's minimum width, so the
		# brand column used to stay at the accent rule's 260 px and
		# "FORMS" rendered as "FORM". The title now carries its text
		# width as its minimum, capped by the layout budget. ---
		var title: Label = main.get_node("Layout/Columns/Brand/Title")
		var title_unclipped: bool = _title_fits(title)
		print("ADAPT title_unclipped=", title_unclipped)
		ok = ok and title_unclipped

		# --- Small-landscape adaptation on Main (640 px class). ---
		MenuAdapt.apply(main, 640.0)
		var small_ok: bool = _margins_of(main) == 40 \
			and _title_size_of(main) == 56 \
			and not _subtitle_visible(main) \
			and main.get_node(
				"Layout/Columns/Nav").get_child(
				0).custom_minimum_size.x == 264
		# Issue #757: the compact brand keeps REAL width (it used to
		# collapse to ~1 px and hide the title completely).
		var compact_ok: bool = title.custom_minimum_size.x > 100.0
		print("ADAPT compact_brand=", compact_ok)
		ok = ok and compact_ok
		# And it restores when the width grows again (explicit width,
		# sticky semantics).
		MenuAdapt.apply(main, 1152.0)
		var restored: bool = _margins_of(main) == 72 \
			and _title_size_of(main) == 96 \
			and _subtitle_visible(main) \
			and _title_fits(title)
		print("ADAPT small=", small_ok, " restored=", restored)
		ok = ok and small_ok and restored
		main.queue_free()
		await get_tree().process_frame

		# --- Issue #757 (LAN menu, authored 56 title): the brand column
		# grows past the accent rule's 260 px so "LAN GAME" keeps its
		# E at every landscape canvas class with room. ---
		var lan: Control = load(
			"res://scenes/menus/LanMenu.tscn").instantiate()
		add_child(lan)
		await get_tree().process_frame
		MenuAdapt.apply(lan, 896.0)
		await get_tree().process_frame
		var lan_title: Label = lan.get_node(
			"Layout/Columns/Brand/Title")
		var lan_ok: bool = _title_size_of(lan) == 56 \
			and _title_fits(lan_title)
		print("ADAPT lan_title=", lan_ok)
		ok = ok and lan_ok
		lan.queue_free()
		await get_tree().process_frame

		# --- Every template screen adapts and stays group-clean. ---
		for path in TEMPLATE_SCENES:
			var menu: Control = load(path).instantiate()
			add_child(menu)
			await get_tree().process_frame
			MenuAdapt.apply(menu, 640.0)
			# The forced width is sticky in MenuAdapt — deferred `resized`
			# signals (screens settle at different times) re-apply 640, so a
			# single settle frame before asserting is deterministic.
			await get_tree().process_frame
			var adapted: bool = _margins_of(menu) == 40 \
				and _title_size_of(menu) == 56 \
				and not _subtitle_visible(menu)
			var clean: bool = \
				get_tree().get_nodes_in_group("level").is_empty()
			print("ADAPT ", path.get_file(), " adapted=", adapted,
				" group_clean=", clean)
			ok = ok and adapted and clean
			menu.queue_free()
			await get_tree().process_frame

		print("ADAPT ok=", ok)
		done.emit(ok)

	## Issue #757: the label's own rect is at least as wide as its
	## text at the applied font size, and its minimum width carries
	## the text width (both were ~zero when clip_text alone decided
	## the minimum).
	func _title_fits(title: Label) -> bool:
		var font: Font = title.get_theme_font("font")
		if font == null:
			return false
		var need: float = font.get_string_size(title.text,
			HORIZONTAL_ALIGNMENT_LEFT, -1,
			title.get_theme_font_size("font_size")).x
		return title.custom_minimum_size.x >= need - 0.5 \
			and title.size.x >= need - 0.5


	func _margins_of(menu: Control) -> int:
		var layout := menu.get_node("Layout") as MarginContainer
		return layout.get_theme_constant("margin_left")


	func _title_size_of(menu: Control) -> int:
		return (menu.get_node(
			"Layout/Columns/Brand/Title") as Label).get_theme_font_size(
			"font_size")


	func _subtitle_visible(menu: Control) -> bool:
		var subtitle := menu.get_node_or_null(
			"Layout/Columns/Brand/Subtitle") as Control
		return subtitle != null and subtitle.visible
