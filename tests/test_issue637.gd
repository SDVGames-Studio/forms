extends Node
## Issue #637 checks: the Settings screen shows the LANGUAGE category and
## opens the language screen; the language screen offers English / Русский
## with the active one pressed; switching applies the locale (translation
## server), persists it (user://settings.cfg, `language` key) and
## re-translates already-built Controls (a live label re-shapes); tr()
## round-trips for both locales.
##
## Run headless: godot --headless res://tests/test_issue637.tscn
## Exit code 0 = pass; the printed L10N ok= verdict is authoritative.

func _ready() -> void:
	# The driver must survive the scene changes it provokes, so it lives
	# directly under /root — change_scene_to_file only frees current_scene.
	var driver := Issue637Driver.new()
	driver.done.connect(func(ok: bool) -> void:
		get_tree().quit(0 if ok else 1))
	get_tree().root.add_child.call_deferred(driver)
	await get_tree().process_frame
	await get_tree().process_frame
	driver.run()


class Issue637Driver extends Node:
	signal done(ok: bool)

	func run() -> void:
		var ok := true
		# Start from the shipped default (also resets any locale left
		# behind by an earlier run).
		GameConfig.ui_locale = "en"
		GameConfig.apply_ui_locale()

		# --- Settings root shows the LANGUAGE category button. ---
		var settings: Node = load(
			"res://scenes/menus/SettingsMenu.tscn").instantiate()
		add_child(settings)
		await get_tree().process_frame
		var language: Button = settings.get_node_or_null("%LanguageButton")
		var category_ok: bool = language != null \
			and language.text == "LANGUAGE" \
			and language.visible
		print("L10N category=", category_ok)
		ok = ok and category_ok

		# --- The category opens the language screen (scene change). ---
		language.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
		await get_tree().process_frame
		var menu := get_tree().current_scene
		var screen_ok: bool = menu != null \
			and menu.scene_file_path == "res://scenes/menus/LanguageMenu.tscn"
		print("L10N screen=", screen_ok)
		ok = ok and screen_ok
		if not screen_ok:
			_finish(ok)
			return

		# --- Both languages offered; English (default) is pressed. ---
		var english: Button = menu.get_node_or_null("%EnglishButton")
		var russian: Button = menu.get_node_or_null("%RussianButton")
		var offers_ok: bool = english != null and russian != null \
			and english.text == "English" and russian.text == "Русский" \
			and english.button_pressed and not russian.button_pressed
		print("L10N offers=", offers_ok)
		ok = ok and offers_ok

		# --- Switching to Russian applies, persists, re-shapes live text. ---
		var probe := Label.new()
		probe.text = "BACK"
		get_tree().root.add_child(probe)
		var width_before := probe.get_minimum_size().x
		russian.pressed.emit()
		var applied_ok: bool = GameConfig.ui_locale == "ru" \
			and TranslationServer.get_locale().begins_with("ru")
		var cfg := ConfigFile.new()
		cfg.load(GameConfig.SETTINGS_PATH)
		var persisted_ok: bool = \
			str(cfg.get_value("settings", "language", "")) == "ru"
		var reference := Label.new()
		reference.text = "BACK"
		get_tree().root.add_child(reference)
		# The probe (re-shaped by the switch) must now match a label built
		# under ru, and differ from its own pre-switch width.
		var reshaped_ok: bool = \
			not is_equal_approx(width_before, probe.get_minimum_size().x) \
			and is_equal_approx(probe.get_minimum_size().x,
				reference.get_minimum_size().x)
		var russian_pressed: bool = russian.button_pressed \
			and not english.button_pressed
		print("L10N applied=", applied_ok, " persisted=", persisted_ok,
			" reshaped=", reshaped_ok, " toggle=", russian_pressed)
		ok = ok and applied_ok and persisted_ok and reshaped_ok \
			and russian_pressed

		# --- tr() round-trips both locales. ---
		var tr_ru_ok: bool = tr("SETTINGS") == "НАСТРОЙКИ"
		english.pressed.emit()
		var tr_en_ok: bool = GameConfig.ui_locale == "en" \
			and tr("SETTINGS") == "SETTINGS"
		print("L10N tr_ru=", tr_ru_ok, " tr_en=", tr_en_ok)
		ok = ok and tr_ru_ok and tr_en_ok

		probe.queue_free()
		reference.queue_free()
		_finish(ok)


	func _finish(ok: bool) -> void:
		# Leave the shipped default behind for the next test run.
		GameConfig.ui_locale = "en"
		GameConfig.apply_ui_locale()
		GameConfig.save_settings()
		print("L10N ok=", ok)
		done.emit(ok)
