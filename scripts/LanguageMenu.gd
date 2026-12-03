extends Control
## Language screen (issue #637): the interface language setting.
##
## Two choices — English and Русский — in one toggle group; every
## choice applies at once and persists (user://settings.cfg via
## GameConfig, `language` key). Switching hands the locale to the
## translation server and re-translates every live Control by
## re-sending NOTIFICATION_TRANSLATION_CHANGED through the tree;
## screens opened afterwards translate themselves on instantiation
## (the scene texts ARE the translation keys — see
## assets/localization/strings.csv).
## Issue #304: the SAME screen runs inside the in-game pause overlay
## (in_game) — navigation stays in the overlay, the game stays visible
## behind the shared shadow dim. Issue #348: main-menu template
## (MenuBackground artwork + MenuTheme).

## Emitted instead of the scene change when Back/Esc is pressed while the
## screen runs inside the in-game overlay (issue #304).
signal back_requested

## True while this screen is instanced into the in-game pause overlay
## (issue #304); false when it runs as the standalone settings submenu.
var in_game := false

## The shadow the in-game overlay casts over the paused game — the
## same color/alpha the pause panel uses (InGameMenu), so the dim is
## identical on every screen of the overlay (issue #304).
const SHADOW_COLOR := Color(0.05, 0.03, 0.1, 0.75)

@onready var _english_button: Button = %EnglishButton
@onready var _russian_button: Button = %RussianButton
@onready var _back_button: Button = %BackButton
## Issue #348: the layout container is the toggleable content.
@onready var _layout: Control = %Layout
@onready var _background: Control = $Background
@onready var _shadow: ColorRect = $Shadow
@onready var _footer: Control = $Footer


func _ready() -> void:
	# Main-menu spec §9 (M4 hardening): adapt to the viewport width.
	MenuAdapt.apply(self)

	# Issue #648: footer version tracks application/config/version
	# (single source of truth with the main menu footer).
	var version_label := get_node_or_null("Footer/VersionLabel") as Label
	if version_label != null:
		version_label.text = "v%s" % ProjectSettings.get_setting(
			"application/config/version", "0.0.0")
	# Issue #304 (rework, #348 template): inside the pause overlay the game
	# stays visible behind the shared shadow dim while the template's
	# background artwork and footer are hidden.
	if in_game:
		_background.visible = false
		_shadow.color = SHADOW_COLOR
		_shadow.visible = true
		_footer.visible = false
	# The two languages share one toggle group: exactly one stays
	# pressed — the active interface language. Language names show in
	# their own language (never translated).
	var group := ButtonGroup.new()
	_english_button.button_group = group
	_russian_button.button_group = group
	_english_button.pressed.connect(_on_english_pressed)
	_russian_button.pressed.connect(_on_russian_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_update_buttons()
	_english_button.grab_focus()


## Switch the interface language: persist the choice, apply it to the
## translation server and re-translate every live Control in the tree.
func _select(locale: String) -> void:
	if GameConfig.ui_locale == locale:
		return
	GameConfig.ui_locale = locale
	GameConfig.save_settings()
	GameConfig.apply_ui_locale()
	_refresh_translations()
	_update_buttons()


## Issue #637: a locale switch re-shapes already-built Controls — the
## scene texts are translation keys, so Controls only need the
## translation-changed notification to pick the new language up.
func _refresh_translations() -> void:
	get_tree().root.propagate_call("notification",
		[Control.NOTIFICATION_TRANSLATION_CHANGED])


## The pressed toggle marks the active language.
func _update_buttons() -> void:
	_english_button.button_pressed = GameConfig.ui_locale == "en"
	_russian_button.button_pressed = GameConfig.ui_locale == "ru"


func _on_english_pressed() -> void:
	_select("en")


func _on_russian_pressed() -> void:
	_select("ru")


func _on_back_pressed() -> void:
	# Issue #304: inside the pause overlay Back returns to the settings
	# screen; the standalone screen leaves for the settings screen
	# (docs/ui/main_menu.md §6.4).
	if in_game:
		back_requested.emit()
		return
	get_tree().change_scene_to_file("res://scenes/menus/SettingsMenu.tscn")


## Issue #303: Escape is the cancel button in every menu — it acts as
## Back here, returning to the settings screen.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_on_back_pressed()
