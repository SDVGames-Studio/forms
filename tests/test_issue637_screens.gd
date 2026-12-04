extends Node
## Issue #637 rework (v2) checks: the remaining submenu screens follow
## the interface language — the level setup menu (NEW GAME), the level
## editor and the in-game pause overlay. Scene texts pick their CSV
## rows up on their own; option items, placeholders and window titles
## are set through tr() in code, so this test instantiates the screens
## under ru and checks those code-set surfaces plus tr() round-trips
## for a sample of the new rows.
##
## Run headless: godot --headless res://tests/test_issue637_screens.tscn
## Exit code 0 = pass; the printed L10N2 ok= verdict is authoritative.

func _ready() -> void:
	var ok := true
	GameConfig.ui_locale = "ru"
	GameConfig.apply_ui_locale()

	# --- tr() round-trips for a sample of the new rows. ---
	var samples := {
		"LEVEL SETUP": "ПОДГОТОВКА БОЯ",
		"CONFIGURE THE SKIRMISH": "НАСТРОЙТЕ ПАРАМЕТРЫ БОЯ",
		"START": "СТАРТ",
		"Computer": "Компьютер",
		"Player": "Игрок",
		"Level 1": "Уровень 1",
		"Duel (spectate)": "Дуэль (наблюдение)",
		"Choose after the start": "Выбор после старта",
		"PAUSED": "ПАУЗА",
		"Main Menu": "Главное меню",
		"Settings": "Настройки",
		"Cancel": "Отмена",
		"TOOLS": "ИНСТРУМЕНТЫ",
		"SNAP TO GRID": "ПРИВЯЗКА К СЕТКЕ",
		"LOAD FILE…": "ОТКРЫТЬ ФАЙЛ…",
		"canvas cleared": "холст очищен",
		"snap to grid on": "привязка к сетке включена",
		"snap to grid off": "привязка к сетке выключена",
		"loaded %s (%d pieces, %d spawns%s)":
			"загружен %s (фигур: %d, точек появления: %d%s)",
	}
	for key in samples:
		if tr(key) != str(samples[key]):
			print("L10N2 tr miss: ", key)
			ok = false
	print("L10N2 tr=", ok)

	# --- the level setup screen builds under ru with localized rows. ---
	var setup: Node = load(
		"res://scenes/menus/LevelConfigMenu.tscn").instantiate()
	add_child(setup)
	await get_tree().process_frame
	var filter_edit: LineEdit = setup.get_node("%LevelFilter") as LineEdit
	var spawn_regime: OptionButton = \
		setup.get_node("%SpawnRegimeOption") as OptionButton
	var level_option: OptionButton = \
		setup.get_node("%LevelOption") as OptionButton
	var setup_ok: bool = filter_edit != null and spawn_regime != null \
		and level_option != null
	if setup_ok:
		setup_ok = filter_edit.placeholder_text == "Фильтр" \
			and spawn_regime.item_count == 4 \
			and spawn_regime.get_item_text(0) \
				== "Случайные сгруппированные команды" \
			and level_option.item_count > 0 \
			and level_option.get_item_text(0) == "Уровень 1"
	print("L10N2 setup=", setup_ok)
	ok = ok and setup_ok
	setup.queue_free()

	# --- the level editor builds under ru with localized chrome. ---
	var editor: Node = load(
		"res://scenes/menus/LevelEditor.tscn").instantiate()
	add_child(editor)
	await get_tree().process_frame
	var name_edit: LineEdit = editor.get_node("%FileNameEdit") as LineEdit
	var open_dialog: FileDialog = editor.get_node("%OpenDialog") as FileDialog
	var save_dialog: FileDialog = editor.get_node("%SaveDialog") as FileDialog
	var picture_dialog: FileDialog = \
		editor.get_node("%PictureDialog") as FileDialog
	var editor_ok: bool = name_edit != null and open_dialog != null \
		and save_dialog != null and picture_dialog != null
	if editor_ok:
		editor_ok = name_edit.placeholder_text == "имя уровня" \
			and open_dialog.title == "Загрузить файл уровня" \
			and save_dialog.title == "Скачать файл уровня" \
			and picture_dialog.title == "Выбрать картинку рельефа"
	print("L10N2 editor=", editor_ok)
	ok = ok and editor_ok
	editor.queue_free()

	# --- the in-game pause overlay keeps its texts as translation keys
	# (the display re-translates through NOTIFICATION_TRANSLATION_CHANGED,
	# same as scene texts — wrapping them in tr() would freeze them at
	# the build-time language, so the raw keys are the contract).
	# InGameMenu is an autoload (a CanvasLayer), so its UI is already
	# built in this run.
	var title: Label = InGameMenu.get_node_or_null(
		"Panel/Layout/Columns/Brand/Title") as Label
	var subtitle: Label = InGameMenu.get_node_or_null(
		"Panel/Layout/Columns/Brand/Subtitle") as Label
	var overlay_ok: bool = title != null and subtitle != null \
		and title.text == "PAUSED" \
		and subtitle.text == "ESC RETURNS TO THE GAME"
	print("L10N2 overlay=", overlay_ok)
	ok = ok and overlay_ok

	# --- leave the shipped default behind for the next test run. ---
	GameConfig.ui_locale = "en"
	GameConfig.apply_ui_locale()
	GameConfig.save_settings()
	print("L10N2 ok=", ok)
	get_tree().quit(0 if ok else 1)
