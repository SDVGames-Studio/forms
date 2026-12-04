extends Node
## Regression check for issue #768: the Teleport tool gets its
## VISUALIZATION on every side it appears —
##   1. CONFIG: GameConfig carries the per-team teleport style set
##      (TELEPORT_STYLES, default "ring" = one of them), the default
##      teams wear the default, the sanitizer clamps junk values, and
##      a figure's team color maps to its team's chosen style;
##   2. IN-GAME (TeleportFx): pop_for resolves a figure's team style
##      and tint (fallback: default style, classic cyan), an unknown
##      style name falls back to the ring, and every style plays both
##      directions (DEPART/ARRIVE) then frees itself;
##   3. IN THE TEAM MENU: the Teleport FX picker exists, mirrors the
##      style list, writes the team's "teleport_style", and re-syncs
##      when the edited team changes;
##   4. IN THE INVENTORY: WeaponInventory.teleport_icon maps each
##      style to its glyph shape (unknown → ring) tinted with the
##      team color, and the ShapeIcon draws every glyph without
##      errors.
##
## Run headless: godot --headless res://tests/test_issue768.tscn
## The printed ok=true/false verdict is authoritative.

const InvScript := preload("res://scripts/WeaponInventory.gd")
const MENU_SCENE := preload("res://scenes/menus/TeamMenu.tscn")

var failures := 0


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	push_error("FAIL: %s" % message)


## A stand-in figure: the game's figures all expose `team_color`
## (Character.gd), and TeleportFx reads it with get().
class FakeFigure extends Node:
	var team_color := Color(0.75, 0.2, 0.45, 1)


func _ready() -> void:
	await get_tree().process_frame

	# --- 1) Config: styles, defaults, sanitizer, color lookup --------
	_check(GameConfig.TELEPORT_STYLES.size() >= 3,
		"there must be a few teleport styles (got %d)"
		% GameConfig.TELEPORT_STYLES.size())
	_check(GameConfig.TELEPORT_STYLES.has(GameConfig.DEFAULT_TELEPORT_STYLE),
		"the default teleport style must be one of the styles")
	var defaults: Array = GameConfig.default_teams()
	for i in defaults.size():
		_check(defaults[i].get("teleport_style", "") \
				== GameConfig.DEFAULT_TELEPORT_STYLE,
			"default team %d must wear the default teleport style" % i)
	var legacy: Array = [{
		"label": "Old", "color": Color(0.3, 0.8, 0.4), "shape": "circle",
		"names": ["A"], "skill": 5, "friendly_fire": 0,
		"language": "English", "teleport_style": "vortex",
	}, {
		"label": "Junk", "color": Color(0.9, 0.3, 0.3), "shape": "star",
		"names": ["B"], "skill": 5, "friendly_fire": 0,
		"language": "English", "teleport_style": "portalgun",
	}]
	var sanitized: Array = GameConfig._sanitize_teams(legacy)
	_check(sanitized[0]["teleport_style"] == "vortex",
		"the sanitizer must keep a supported teleport style")
	_check(sanitized[1]["teleport_style"] == GameConfig.DEFAULT_TELEPORT_STYLE,
		"the sanitizer must clamp an unsupported teleport style to the default")
	var lookup: Array = [{
		"label": "T", "color": Color(0.35, 0.6, 1), "shape": "square",
		"names": ["C"], "skill": 5, "friendly_fire": 0,
		"language": "English", "teleport_style": "burst",
	}]
	GameConfig.teams = lookup
	_check(GameConfig.team_teleport_style_for_color(Color(0.35, 0.6, 1))
			== "burst",
		"a team's color must map to its chosen teleport style")
	_check(GameConfig.team_teleport_style_for_color(Color(1, 1, 1))
			== GameConfig.DEFAULT_TELEPORT_STYLE,
		"an unknown color must map to the default teleport style")
	GameConfig.teams = GameConfig.default_teams()

	# --- 2) In-game effect: resolution, fallback, self-free ----------
	var figure := FakeFigure.new()
	add_child(figure)
	var team_tint: Color = figure.team_color
	var fx := TeleportFx.pop_for(self, figure, Vector2(10, 10), true)
	_check(fx != null and is_instance_valid(fx),
		"pop_for must return a live effect node")
	_check(fx.style == GameConfig.DEFAULT_TELEPORT_STYLE
			or GameConfig.TELEPORT_STYLES.has(fx.style),
		"the effect's style must be a supported style (got %s)" % fx.style)
	_check(fx.tint == team_tint,
		"the effect must be tinted with the figure's team color")
	_check(fx.mode == TeleportFx.Mode.ARRIVE,
		"pop_for(arriving=true) must bloom open at the destination")
	var unknown := TeleportFx.pop(self, Vector2(0, 0), "portalgun",
			Color(1, 1, 1), false)
	_check(unknown.style == GameConfig.DEFAULT_TELEPORT_STYLE,
		"an unknown style name must fall back to the ring")
	_check(unknown.mode == TeleportFx.Mode.DEPART,
		"pop_for(arriving=false) must collapse at the origin")
	# Every style, both directions: instantiate, let the tween drive
	# the drawing through several frames, then the node must free
	# itself (TIME + a grace frame).
	var played: Array = []
	for style in GameConfig.TELEPORT_STYLES:
		for arriving in [true, false]:
			played.append(TeleportFx.pop(self, Vector2(0, 0), style,
					team_tint, arriving))
	await get_tree().create_timer(TeleportFx.TIME + 0.35).timeout
	for i in played.size():
		_check(not is_instance_valid(played[i]),
			"effect %d (%s) must free itself after the animation"
			% [i, GameConfig.TELEPORT_STYLES[i % GameConfig.TELEPORT_STYLES.size()]])
	figure.queue_free()

	# --- 3) The team menu picker ------------------------------------
	var canvas := SubViewport.new()
	canvas.size = Vector2i(1152, 648)
	add_child(canvas)
	var menu: Control = MENU_SCENE.instantiate()
	canvas.add_child(menu)
	await get_tree().process_frame
	await get_tree().process_frame
	var picker: OptionButton = menu.get_node("%TeleportStyleSelect")
	_check(picker != null, "the team menu must have a %TeleportStyleSelect")
	if picker != null:
		_check(picker.item_count == GameConfig.TELEPORT_STYLES.size(),
			"the picker must list every teleport style (got %d)"
			% picker.item_count)
		var before: String = str(menu._team().get("teleport_style", ""))
		picker.select(1)
		picker.emit_signal("item_selected", 1)
		_check(str(menu._team()["teleport_style"])
				== GameConfig.TELEPORT_STYLES[1],
			"picking an item must set the team's teleport_style")
		# Re-sync must reflect the EDITED team's style.
		menu._team()["teleport_style"] = GameConfig.TELEPORT_STYLES[
				GameConfig.TELEPORT_STYLES.size() - 1]
		menu._sync_controls()
		_check(picker.selected == GameConfig.TELEPORT_STYLES.size() - 1,
			"_sync_controls must select the team's teleport_style")
		menu._team()["teleport_style"] = before
		menu._sync_controls()
	menu.queue_free()
	canvas.queue_free()
	await get_tree().process_frame

	# --- 4) The inventory glyph --------------------------------------
	var cyan := Color(0.2, 0.7, 0.95, 1)
	var glyph := InvScript.teleport_icon("ring", cyan)
	_check(glyph["shape"] == "ring" and glyph["color"] == cyan,
		"the ring glyph must keep the classic shape and tint")
	for style in ["beam", "vortex", "burst"]:
		glyph = InvScript.teleport_icon(style, team_tint)
		_check(glyph["shape"] == style,
			"style %s must map to its own glyph shape" % style)
	glyph = InvScript.teleport_icon("portalgun", cyan)
	_check(glyph["shape"] == "ring",
		"an unknown style must fall back to the ring glyph")
	# Every glyph must draw: ShapeIcon is the inventory's icon canvas.
	var shown: Array = []
	for style in ["ring", "beam", "vortex", "burst"]:
		var icon: Control = InvScript.ShapeIcon.new()
		icon.icon = InvScript.teleport_icon(style, team_tint)
		icon.icon_scale = 2.0
		icon.size = Vector2(60, 44)
		add_child(icon)
		icon.queue_redraw()
		shown.append(icon)
	await get_tree().process_frame
	for i in shown.size():
		_check(is_instance_valid(shown[i]),
			"glyph %d must survive being drawn" % i)
		shown[i].queue_free()

	var ok := failures == 0
	print("ok=%s" % str(ok).to_lower())
	await get_tree().process_frame
	get_tree().quit(0 if ok else 1)
