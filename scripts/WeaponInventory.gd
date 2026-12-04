extends CanvasLayer
## Weapon inventory HUD (issue #49).
##
## Visible only inside level scenes (issue #78: gated by the "level"
## group, never on the main/levels menu screens). On touchscreen devices
## the panel starts hidden and is toggled with an inventory button in the
## top-right corner (issue #78).
##
## Issue #64 refactor: the panel sits in the BOTTOM-RIGHT corner, the
## weapons are laid out as a 2-column TABLE of icon slots (no title, no
## text names), and weapons are chosen
## with digit keys or a left mouse click on a slot. Slots ignore
## keyboard focus so arrow keys never touch the inventory.

## Issue #750: every WEAPON slot draws the weapon's real PICTURE —
## the cartoon sprite from the WeaponVisuals registry, the same art
## the character holds in hands — aspect-fitted into the slot (the
## old placeholder shapes stay only as a fallback). The TOOL slots
## keep their geometrical icons.

## Issue #129: on touchscreen devices the inventory becomes the CENTERED
## version: the panel is anchored to the center of the screen and the
## slots/icons grow (~2x), so the grid is comfortably finger-sized.

## Issue #179: tools joined the weapons in THIS panel — one unified
## inventory grid: weapons on keys 1-4 plus the mine on key 9 (issue
## #246), the jackhammer on key 0 (issue #307), the railgun on key R
## (issue #359), the pistol on key P (issue #526) and the baseball bat
## on key B (issue #527), the circular saw on key C (issue #570), the
## entrenching shovel on key E (issue #656), tools on keys 5-8 (issue
## #227 added the fourth tool, Rock), the Talk tool on key T
## (issue #690 added the fifth tool — endless, like the spear).
## The tool LOGIC stays in the ToolInventory autoload; this script only
## renders the shared slots.

var selected_weapon := 0

## Issue #131 (reworked in #143): after the first shot of a turn the
## weapon selection is frozen — but the one-weapon-per-turn constraint is
## a CHARACTER's constraint, not the player's. The lock is tracked per
## character node: a member that already fired keeps its weapon locked
## until the next player turn, while another controlled member may pick
## any weapon freely. TurnController unlocks everyone at the start of a
## fresh player turn.
var _locked_characters: Dictionary = {}


## Issue #143: mark a character as locked to its weapon for the turn.
func lock_for(character: Node) -> void:
	if character != null:
		_locked_characters[character] = true
		# Issue #207: the tool slots must gray out right after the first
		# shot of this character (its tools are locked for the turn).
		refresh_tools()


## Issue #143: true while this character's weapon choice is frozen.
func is_locked_for(character: Node) -> bool:
	return character != null and _locked_characters.has(character)


## Issue #143: start of a fresh player turn — every character unlocked.
## Issue #316 rework: this is also the moment a spent weapon releases the
## panel selection — the turn is over, so the character now changes to
## the NEXT weapon the team can still pay for (the owner's algorithm:
## use the weapon, the budget drops (to zero on the last use), the turn
## ends, THEN the character switches — never mid-attack).
func unlock_all() -> void:
	_locked_characters.clear()
	_advance_off_spent_weapon()


## Issue #316 rework: while the panel points at a weapon whose team
## budget is gone (e.g. the last jackhammer was just drilled), advance
## the selection FORWARD through the list (wrapping) to the next weapon
## with uses left — the spear always qualifies (infinite uses), so the
## scan always terminates. Called only from unlock_all, i.e. at the
## start of a fresh PLAYER turn; during the spent weapon's own turn the
## selection keeps highlighting it (grayed out, unselectable) so the
## wielding character never sees its active weapon morph mid-run.
func _advance_off_spent_weapon() -> void:
	if uses_are_infinite(selected_weapon) \
			or can_spend_weapon(TurnController.TEAM_PLAYER, selected_weapon):
		return
	for i in range(1, WEAPONS.size() + 1):
		var idx := (selected_weapon + i) % WEAPONS.size()
		if can_spend_weapon(TurnController.TEAM_PLAYER, idx):
			selected_weapon = idx
			break
	_update_highlight()
	refresh_tools()

var _slots: Array = []
var _tool_slots: Array = []
## Issue #305: the use-count Label of each slot (weapons + tools),
## kept in the same index order as the slot arrays above.
var _slot_counts: Array = []
var _tool_slot_counts: Array = []
## Issue #305: per-team use budgets — team id -> {"weapons": Array,
## "tools": Array} of remaining uses (created lazily by _budget).
var _team_uses: Dictionary = {}

var _panel: PanelContainer
var _toggle_button: Button
var _mobile_open := false
var _mobile_layout_applied := false

const WEAPONS := ["Shotgun", "Rocket", "Grenade", "Spear", "Mine", "Jackhammer", "Railgun", "Pistol", "Baseball Bat", "Circular Saw", "Entrenching Shovel"]

## Issue #305: per-team use budgets. Every team starts a round with 5
## uses of each weapon and 5 uses of each tool; the SPEAR is the first
## exception — its uses are infinite (shown as ∞, never spent).
## Issue #359: the RAILGUN is the second exception — each team starts a
## round with exactly ONE railgun shot. Issue #656: the entrenching
## SHOVEL is endless like the spear (see uses_are_infinite).
const USES_PER_ITEM := 5
const WEAPON_SPEAR := 3
const WEAPON_RAILGUN := 6
const RAILGUN_USES := 1
## Issue #656: the eleventh weapon — endless uses, never budgeted.
const WEAPON_SHOVEL := 10
## ∞ fallback when the default font has no U+221E glyph.
var _infinity_text := "∞"

## Issue #179: per-tool icon shapes (mirrors the old ToolInventory
## panel): teleport = cyan ring, shield = blue silhouette. The switch
## began as a flat yellow bar pair and the talk balloon as a warm
## filled circle (issue #690).
## Issue #762: rock = its cartoon BOULDER sprite (the same picture the
## character holds in hands and the thrown body flies — the #750
## weapon-picture pattern, extended to the tool).
## Issue #768: the teleport entry is only the FALLBACK — once a level
## runs, refresh_tools swaps it for the ACTING team's chosen teleport
## style glyph in the team's color (teleport_icon below).
## Issue #769: the shield entry is the FALLBACK too — refresh_tools
## swaps it for the ACTING team's body silhouette in the team's
## tint (shield_icon below), the inventory twin of the in-game
## character-shaped shield. Issue #769 rework (owner 2026-12-04):
## "shield should be the same shape as the character".
## Issue #770: switch and talk get their glyphs — switch = two arrows
## chasing each other around a ring (hand control to the next team
## member), talk = the comic balloon twin of the in-game SPEECH
## balloon (SpeechBubble's white fill + dark outline, a tail at the
## speaker, three text dots — switch_icon/dialogue_icon below). Both
## stay STATIC: neither tool plays a team-colored effect in-game, so
## there is no tint to preview (the #768/#769 reason does not apply).
const TOOL_ICONS: Array = [
	{"shape": "swap", "color": Color(0.9, 0.9, 0.4, 1)},
	{"shape": "ring", "radius": 9.0, "color": Color(0.2, 0.7, 0.95, 1)},
	{"shape": "shield", "color": Color(0.25, 0.4, 0.95, 1)},
	{"texture": preload("res://assets/weapons/rock.png")},
	{"shape": "balloon"},
]

## Issue #64: FALLBACK icon shapes per weapon, mirroring the held-weapon
## visuals in Weapon.gd (shotgun: wide yellow bar, rocket: orange bar,
## grenade: green circle, spear: long thin bar; issue #246: mine = dark
## circle; issue #307: jackhammer = steel drill bar). Issue #750: used
## only while a WeaponVisuals style has no texture yet — every current
## weapon has one, so the slots show the real pictures.
const ICONS: Array = [
	{"shape": "rect", "size": Vector2(26, 6), "color": Color(0.95, 0.85, 0.3, 1)},
	{"shape": "rect", "size": Vector2(30, 8), "color": Color(0.9, 0.35, 0.15, 1)},
	{"shape": "circle", "radius": 8.0, "color": Color(0.3, 0.7, 0.3, 1)},
	{"shape": "rect", "size": Vector2(40, 4), "color": Color(0.8, 0.8, 0.9, 1)},
	{"shape": "circle", "radius": 8.0, "color": Color(0.22, 0.24, 0.3, 1)},
	{"shape": "rect", "size": Vector2(10, 18), "color": Color(0.85, 0.85, 0.95, 1)},
	{"shape": "rect", "size": Vector2(44, 5), "color": Color(0.55, 0.85, 1.0, 1)},
	{"shape": "rect", "size": Vector2(18, 6), "color": Color(0.5, 0.55, 0.6, 1)},
	{"shape": "rect", "size": Vector2(30, 8), "color": Color(0.85, 0.6, 0.3, 1)},
	{"shape": "circle", "radius": 9.0, "color": Color(0.75, 0.78, 0.85, 1)},
	{"shape": "rect", "size": Vector2(12, 22), "color": Color(0.55, 0.42, 0.28, 1)},
]

## Issue #271: hover hints. The scripts are preloaded (not the autoload
## singletons — ToolInventory may not exist yet while THIS autoload
## builds its slots) so the damage numbers and tool names are read from
## the live constants and can never drift stale after a balance tweak.
const WeaponFire := preload("res://scripts/Weapon.gd")
const ToolState := preload("res://scripts/ToolInventory.gd")
## Issue #750: the weapon PICTURES come from the visual registry — the
## sprites the characters hold in hands (see Weapon.gd's alias).
const Visuals := preload("res://scripts/WeaponVisuals.gd")
## Issue #570: the saw's grind rate lives with the saw's spin behaviour
## in ProjectileBody (next to the mine's constants), so the hint reads
## it straight from there.
const SawBody := preload("res://scripts/ProjectileBody.gd")


func _ready() -> void:
	layer = 10
	# Issue #353: this autoload is added AFTER InGameMenu, so inside layer
	# 10 it draws ABOVE the pause dim — its toggle button and weapon slots
	# stayed clickable while the game was paused (GUI input is not blocked
	# by SceneTree pause). The layer keeps processing during the pause so
	# it can hide itself (see _process).
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_panel = PanelContainer.new()
	# Issue #64: bottom-right corner instead of center-right.
	_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.offset_left = -150.0
	_panel.offset_right = -12.0
	_panel.offset_bottom = -12.0
	add_child(_panel)

	_toggle_button = Button.new()
	_toggle_button.text = "🎒"
	_toggle_button.custom_minimum_size = Vector2(140, 64)
	_toggle_button.add_theme_font_size_override("font_size", 34)
	_toggle_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toggle_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_toggle_button.offset_left = -200.0
	_toggle_button.offset_right = -20.0
	_toggle_button.offset_top = 20.0
	_toggle_button.offset_bottom = 84.0
	_toggle_button.pressed.connect(_on_toggle_pressed)
	_toggle_button.visible = false
	add_child(_toggle_button)

	if DisplayServer.is_touchscreen_available():
		_apply_mobile_layout()

	# Issue #64: table (grid) instead of a vertical list, no title.
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_panel.add_child(grid)

	for i in WEAPONS.size():
		var slot := Button.new()
		slot.toggle_mode = true
		slot.custom_minimum_size = Vector2(60, 44)
		# Issue #64: arrow keys must never reach the inventory.
		slot.focus_mode = Control.FOCUS_NONE
		slot.pressed.connect(set_selected.bind(i))
		# Issue #750: the weapon's real PICTURE (the held sprite from the
		# WeaponVisuals registry) instead of the placeholder shape.
		slot.add_child(_make_icon(_weapon_icon(i)))
		slot.add_child(_make_count_label())
		# Issue #271: hover hint — name + damage (engine tooltip).
		slot.tooltip_text = _weapon_hint(i)
		_slots.append(slot)
		_slot_counts.append(slot.get_child(1))
		grid.add_child(slot)

## Issue #179: tool slots in the SAME grid, right after the weapons.
	for i in TOOL_ICONS.size():
		var slot := Button.new()
		slot.toggle_mode = true
		slot.custom_minimum_size = Vector2(60, 44)
		slot.focus_mode = Control.FOCUS_NONE
		slot.pressed.connect(_on_tool_slot_pressed.bind(i))
		slot.add_child(_make_icon(TOOL_ICONS[i]))
		slot.add_child(_make_count_label())
		# Issue #271: tools deal no damage — the hint is the name only.
		slot.tooltip_text = ToolState.TOOLS[i]
		_tool_slots.append(slot)
		_tool_slot_counts.append(slot.get_child(1))
		grid.add_child(slot)

	_update_highlight()
	# Issue #305: ∞ needs the U+221E glyph — fall back when the default
	# font cannot draw it (checked against the supported char map).
	var supported: String = ThemeDB.fallback_font.get_supported_chars()
	if supported.find("∞") < 0:
		_infinity_text = "oo"
	refresh_tools()
	refresh_counts()


## Issue #64: a simple geometrical shape drawn instead of a text name.
## Issue #129: bigger, centered layout for the mobile version.
## Issue #750: weapon PICTURE icons fit the bigger slot by themselves
## (the fit is relative to the slot size) — only the geometric shapes
## take the explicit 2x grow.
func _apply_mobile_layout() -> void:
	if _mobile_layout_applied:
		return
	_mobile_layout_applied = true
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.offset_left = 0.0
	_panel.offset_right = 0.0
	_panel.offset_top = 0.0
	_panel.offset_bottom = 0.0
	var grid: GridContainer = _panel.get_child(0)
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 20)
	for i in _slots.size():
		_slots[i].custom_minimum_size = Vector2(120, 88)
		var icon: ShapeIcon = _slots[i].get_child(0)
		# Issue #750: the picture self-fits the doubled slot.
		if not icon.icon.has("texture"):
			icon.icon_scale = 2.0
			icon.queue_redraw()
		# Issue #305: the use counters grow with the slots.
		_slot_counts[i].add_theme_font_size_override("font_size", 26)
		_slot_counts[i].offset_left = -46.0
		_slot_counts[i].offset_top = -34.0
	for i in _tool_slots.size():
		_tool_slots[i].custom_minimum_size = Vector2(120, 88)
		var ticon: ShapeIcon = _tool_slots[i].get_child(0)
		# Issue #762: the rock tool's PICTURE self-fits the doubled slot
		# like the weapon pictures — only the geometric shapes grow.
		if not ticon.icon.has("texture"):
			ticon.icon_scale = 2.0
		ticon.queue_redraw()
		# Issue #305: the use counters grow with the slots.
		_tool_slot_counts[i].add_theme_font_size_override("font_size", 26)
		_tool_slot_counts[i].offset_left = -46.0
		_tool_slot_counts[i].offset_top = -34.0


## Issue #179: tool slot click routes through the ToolInventory logic.
func _on_tool_slot_pressed(tool: int) -> void:
	var tools: Node = get_node_or_null("/root/ToolInventory")
	if tools != null:
		tools.use_tool(tool)
	refresh_tools()


## Issue #750: the icon dict of one WEAPON slot — the weapon's real
## picture from the WeaponVisuals registry (the sprite the character
## holds in hands), falling back to the old geometric shape while a
## style has no texture.
func _weapon_icon(i: int) -> Dictionary:
	var idx := _style_index(i)
	if Visuals.textured(idx):
		return {"texture": Visuals.style(idx)["texture"]}
	return ICONS[i]


## Issue #750: a WEAPONS index onto the WeaponVisuals STYLES order —
## identity for the first four slots, then +1 to skip the ROCK tool
## style (4) sitting between the spear and the mine there (the same
## map Weapon._held_style_index uses, minus its rock arm).
func _style_index(i: int) -> int:
	return i if i < 4 else i + 1


## Issue #750: the icon canvas of one slot — the weapon's PICTURE when
## the dict carries a "texture", otherwise the geometrical shape (the
## tool icons and the weapon fallback).
func _make_icon(icon_def: Dictionary) -> Control:
	var icon := ShapeIcon.new()
	icon.icon = icon_def
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	return icon


## Issue #305: the remaining-use counter of one slot — a small outlined
## label pinned to the slot's BOTTOM-RIGHT corner (spear shows ∞).
func _make_count_label() -> Label:
	var label := Label.new()
	label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	label.offset_left = -26.0
	label.offset_right = -3.0
	label.offset_top = -18.0
	label.offset_bottom = -2.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.95))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 4)
	return label


## Issue #305: the team's budget row — created lazily on first touch so
## multi-team levels (enemy:<color> ids) get their own ledger for free.
func _budget(team_id: String) -> Dictionary:
	if not _team_uses.has(team_id):
		var weapons: Array = []
		weapons.resize(WEAPONS.size())
		weapons.fill(USES_PER_ITEM)
		# Issue #359: the railgun is scarce — each team starts a round with
		# exactly ONE shot of it, not the standard five.
		weapons[WEAPON_RAILGUN] = RAILGUN_USES
		var tools: Array = []
		tools.resize(ToolState.TOOLS.size())
		tools.fill(USES_PER_ITEM)
		_team_uses[team_id] = {"weapons": weapons, "tools": tools}
	return _team_uses[team_id]


## Issue #656: true for the weapons whose uses are ENDLESS — the spear
## (always was) and the entrenching shovel. Every budget site (uses_left,
## can/spend/grant, the HUD counters and the selection gates) routes
## through this instead of naming the spear alone.
func uses_are_infinite(weapon: int) -> bool:
	return weapon == WEAPON_SPEAR or weapon == WEAPON_SHOVEL


## Issue #690: the tool twin of uses_are_infinite — the Talk tool is
## ENDLESS (no quota, no team budget, ∞ in the HUD counter).
func tools_are_endless(tool: int) -> bool:
	return tool == ToolState.TOOL_TALK


## Issue #305: uses of a weapon the team may still fire (-1 = infinite,
## the spear and the shovel).
func weapon_uses_left(team_id: String, weapon: int) -> int:
	if uses_are_infinite(weapon):
		return -1
	var w := clampi(weapon, 0, WEAPONS.size() - 1)
	return int(_budget(team_id)["weapons"][w])


## Issue #305: uses of a tool the team may still spend (-1 = infinite,
## the endless Talk tool).
func tool_uses_left(team_id: String, tool: int) -> int:
	if tools_are_endless(tool):
		return -1
	var t := clampi(tool, 0, ToolState.TOOLS.size() - 1)
	return int(_budget(team_id)["tools"][t])


## Issue #305: true while the team may still fire this weapon (always
## true for the spear and the shovel — endless uses).
func can_spend_weapon(team_id: String, weapon: int) -> bool:
	return uses_are_infinite(weapon) or weapon_uses_left(team_id, weapon) > 0


## Issue #327: the weapon a member of this team may actually TAKE
## IN-HANDS — the panel selection while the team can still pay for it,
## otherwise the infinite spear (there is always something to hold).
## The hand sync in Weapon._physics_process resolves through this.
func held_weapon_for(team_id: String) -> int:
	if not uses_are_infinite(selected_weapon) \
			and not can_spend_weapon(team_id, selected_weapon):
		return WEAPON_SPEAR
	return selected_weapon


## Issue #305: true while the team may still use this tool (always
## true for the endless Talk tool).
func can_spend_tool(team_id: String, tool: int) -> bool:
	return tools_are_endless(tool) or tool_uses_left(team_id, tool) > 0


## Issue #305: spend one weapon use; false (and no spend) when the
## budget is exhausted. The spear spends nothing and always succeeds.
func spend_weapon(team_id: String, weapon: int) -> bool:
	if not can_spend_weapon(team_id, weapon):
		return false
	if not uses_are_infinite(weapon):
		var w := clampi(weapon, 0, WEAPONS.size() - 1)
		_budget(team_id)["weapons"][w] = maxi(0, weapon_uses_left(team_id, w) - 1)
		# Issue #327 reworked for #316: the last use is gone while the
		# PANEL still points at this weapon — the selection now STAYS on
		# the spent weapon for the rest of the turn (the wielding
		# character keeps it in hands, see Weapon's lock-aware hand sync;
		# held_weapon_for still refuses it for everyone else). Only when
		# the next player turn begins does unlock_all advance the panel to
		# the next weapon with uses left — demoting to the spear here, on
		# the spend, made an activated last jackhammer instantly morph
		# into the spear mid-drill. The panel shows the PLAYER team's
		# budget, so an enemy spend never touches the player's selection.
		# The spent slot grays out via refresh_tools below.
		refresh_tools()
	refresh_counts()
	return true


## Issue #305: spend one tool use; false (and no spend) when the
## budget is exhausted. The endless Talk tool spends nothing and
## always succeeds (issue #690).
func spend_tool(team_id: String, tool: int) -> bool:
	if not can_spend_tool(team_id, tool):
		return false
	if tools_are_endless(tool):
		return true
	var t := clampi(tool, 0, ToolState.TOOLS.size() - 1)
	_budget(team_id)["tools"][t] = maxi(0, tool_uses_left(team_id, t) - 1)
	# Issue #327: an armed tool whose last use just left the team budget
	# can no longer be held in-hands — disarm it (the mirror of the
	# weapon-selection demote in spend_weapon; player side only).
	if team_id == TurnController.TEAM_PLAYER \
			and ToolInventory.armed_tool == t \
			and tool_uses_left(team_id, t) == 0:
		ToolInventory.armed_tool = -1
	refresh_counts()
	return true


## Issue #364: a picked-up weapon bundle ADDS one use of that weapon
## to the team's budget (the bundle roll never picks the spear or the
## shovel — both are endless already).
func grant_weapon(team_id: String, weapon: int) -> void:
	var w := clampi(weapon, 0, WEAPONS.size() - 1)
	if uses_are_infinite(w):
		return
	_budget(team_id)["weapons"][w] = weapon_uses_left(team_id, w) + 1
	refresh_counts()


## Issue #364: the tool twin of grant_weapon — +1 use of the rolled
## tool to the team's budget. An endless tool (the Talk tool) never
## gains anything from a bundle (issue #690).
func grant_tool(team_id: String, tool: int) -> void:
	if tools_are_endless(tool):
		return
	var t := clampi(tool, 0, ToolState.TOOLS.size() - 1)
	_budget(team_id)["tools"][t] = tool_uses_left(team_id, t) + 1
	refresh_counts()


## Issue #305: fresh round — every team's budgets back to 5/5/5/…
## Called by TurnController._start_round on every level load.
func reset_uses() -> void:
	_team_uses = {}
	refresh_counts()


## Issue #305: repaint every slot's bottom-right counter. The panel is
## the PLAYER's inventory, so it always shows the player team's budget.
func refresh_counts() -> void:
	if _panel == null or _slot_counts.is_empty() \
			or get_node_or_null("/root/TurnController") == null:
		return
	for i in _slot_counts.size():
		_slot_counts[i].text = _infinity_text if uses_are_infinite(i) \
			else str(weapon_uses_left(TurnController.TEAM_PLAYER, i))
	for i in _tool_slot_counts.size():
		_tool_slot_counts[i].text = _infinity_text \
				if tools_are_endless(i) \
				else str(tool_uses_left(TurnController.TEAM_PLAYER, i))


## Issue #271: a weapon slot's hover hint — the weapon name plus its
## damage. Numbers come straight from the Weapon.gd firing constants;
## the shotgun shows its 5-pellet spread as a volley (mirrors the spread
## loop in _fire_shotgun).
func _weapon_hint(i: int) -> String:
	var damage := ""
	match WEAPONS[i]:
		"Shotgun":
			damage = "5 × %d" % WeaponFire.PELLET_DAMAGE
		"Rocket":
			damage = str(WeaponFire.ROCKET_DAMAGE)
		"Grenade":
			damage = str(WeaponFire.GRENADE_DAMAGE)
		"Spear":
			damage = str(WeaponFire.SPEAR_DAMAGE)
		"Mine":
			damage = str(WeaponFire.MINE_DAMAGE)
		"Jackhammer":
			damage = "%d/s while pushing" % int(WeaponFire.JACKHAMMER_PUSH_DPS)
		"Railgun":
			damage = "%d-%d" % [WeaponFire.RAILGUN_MIN_DAMAGE,
				WeaponFire.RAILGUN_MAX_DAMAGE]
		"Pistol":
			damage = "%d × %d shots" % [WeaponFire.PISTOL_DAMAGE,
				int(WeaponFire.SHOTS_PER_TURN[i])]
		"Baseball Bat":
			damage = "%d + knockback" % WeaponFire.BAT_DAMAGE
		"Circular Saw":
			damage = "%d/s while sucking in" % int(SawBody.SAW_CUT_DPS)
		"Entrenching Shovel":
			damage = "%d × %d swings + digs ground" % [WeaponFire.SHOVEL_DAMAGE,
				int(WeaponFire.SHOTS_PER_TURN[i])]
	return "%s\nDamage: %s" % [WEAPONS[i], damage]


func _process(_delta: float) -> void:
	if _panel == null:
		return
	# Issue #353: while the in-game menu has the game paused, the whole
	# layer hides (inventory button + slots) so nothing of it is clickable
	# above the pause dim. The next unpaused frame restores the layout.
	if get_tree().paused:
		visible = false
		return
	var in_level := _is_in_level()
	# Issue #125: the layer must stay visible on mobile, otherwise the
	# toggle button itself disappears — only the PANEL is toggled.
	_toggle_button.visible = in_level and DisplayServer.is_touchscreen_available()
	if not in_level:
		visible = false
		_panel.visible = false
		return
	if DisplayServer.is_touchscreen_available():
		visible = true
		_panel.visible = _mobile_open
	else:
		visible = true
		_panel.visible = true


func _is_in_level() -> bool:
	return get_tree().get_first_node_in_group("level") != null


func _on_toggle_pressed() -> void:
	_mobile_open = not _mobile_open


func _unhandled_input(event: InputEvent) -> void:
	# Issue #353: no weapon reselection from behind the pause menu.
	if get_tree().paused:
		return
	for i in WEAPONS.size():
		if event.is_action_pressed("weapon_%d" % (i + 1)):
			set_selected(i)


func set_selected(index: int) -> void:
	# Issue #305: a weapon the team can no longer pay for stays
	# unselectable (its slot shows 0 and is grayed out below).
	var idx := clampi(index, 0, WEAPONS.size() - 1)
	if not uses_are_infinite(idx) \
			and not can_spend_weapon(TurnController.TEAM_PLAYER, idx):
		_update_highlight()
		return
	# Issue #234: picking a weapon puts an armed rock back in the bag —
	# the rock leaves the hand (quota unspent) instead of stacking on the
	# newly selected weapon.
	if ToolInventory.armed_tool == ToolInventory.TOOL_ROCK:
		ToolInventory.armed_tool = -1
	# Issue #131, reworked in #143 + #207: no weapon changes after the
	# first shot of the turn — nor after a tool use (tool or weapon, never
	# both) — but only for the character that actually fired / used the
	# tool. The check uses the currently controlled member, so switching
	# characters restores free selection for the member that has not.
	if is_locked_for(TurnController.active_member) \
			or ToolInventory.has_used_tool(TurnController.active_member):
		_update_highlight()
		return
	selected_weapon = clampi(index, 0, WEAPONS.size() - 1)
	_update_highlight()
	refresh_tools()


func _update_highlight() -> void:
	for i in _slots.size():
		_slots[i].button_pressed = i == selected_weapon


## Issue #179: keep the shared tool slots in sync (armed highlight and
## once-per-turn graying). Called by ToolInventory on every state change.
func refresh_tools() -> void:
	if _panel == null or _tool_slots.is_empty():
		return
	# Autoload startup order: the ToolInventory singleton may not exist
	# yet while this panel builds its slots — skip until it does.
	var tools: Node = get_node_or_null("/root/ToolInventory")
	if tools == null:
		return
	# Issue #207: the WEAPON slots gray out while the active member already
	# used a tool this turn (it can no longer fire) — the mirror of the
	# tool graying below for a character that already fired.
	# Issue #553: active_member may be a member that DIED and was freed
	# (e.g. refresh_tools runs from the next turn's reset_turn before the
	# controller picks a new member) — passing a freed object into the
	# typed has_used_tool parameter errors out, so guard it.
	var active: Node = TurnController.active_member
	var weapons_blocked: bool = is_instance_valid(active) \
			and tools.has_used_tool(active)
	# Issue #768: the TELEPORT slot's glyph follows the ACTING team's
	# chosen teleport style (the team customization menu picks it per
	# team), drawn in the team's color — the inventory previews the
	# effect the team's hops play (TeleportFx). No active figure
	# (menu boot, the turn-start handover): the classic cyan ring.
	var hop_color = active.get("team_color") if is_instance_valid(active) else null
	if hop_color is Color:
		var hop_icon := teleport_icon(
				GameConfig.team_teleport_style_for_color(hop_color), hop_color)
		var hop_glyph: ShapeIcon = _tool_slots[ToolState.TOOL_TELEPORT].get_child(0)
		if hop_glyph.icon != hop_icon:
			hop_glyph.icon = hop_icon
			hop_glyph.queue_redraw()
		# Issue #769: the SHIELD slot's glyph wears the ACTING team's color
		# AND silhouette (the #768 teleport pattern) — the inventory
		# previews the character-shaped shield that wraps the team's
		# shielded figures. Issue #769 rework (2026-12-04): the glyph
		# copies the acting team's team_shape, "same shape as the
		# character"; an unknown shape keeps the heater-shield fallback.
		var dome_icon := shield_icon(hop_color,
				str(active.get("team_shape")))
		var dome_glyph: ShapeIcon = _tool_slots[ToolState.TOOL_SHIELD].get_child(0)
		if dome_glyph.icon != dome_icon:
			dome_glyph.icon = dome_icon
			dome_glyph.queue_redraw()
	for i in _slots.size():
		# Issue #305: a spent weapon grays out too — its budget is gone.
		var spent: bool = not uses_are_infinite(i) \
				and weapon_uses_left(TurnController.TEAM_PLAYER, i) == 0
		_slots[i].modulate = Color(1, 1, 1, 0.35) \
			if weapons_blocked or spent else Color.WHITE
	for i in _tool_slots.size():
		var slot: Button = _tool_slots[i]
		slot.button_pressed = tools.armed_tool == i
		if tools.can_use_now(i):
			slot.modulate = Color.WHITE
		else:
			slot.modulate = Color(1, 1, 1, 0.35)


## Issue #768: the TELEPORT slot's glyph for one teleport style —
## the style names double as ShapeIcon shape names ("ring" is the
## classic fallback; an unknown style keeps the ring). The tint is the
## acting team's color, so the slot previews the team's hop effect.
static func teleport_icon(style: String, tint: Color) -> Dictionary:
	var shape := "ring"
	if ["beam", "vortex", "burst"].has(style):
		shape = style
	return {"shape": shape, "color": tint}


## Issue #769: the SHIELD slot's glyph — the acting team's OWN body
## silhouette in the team's tint, the inventory twin of the in-game
## character-shaped shield (ShieldBubble). Issue #769 rework (owner
## 2026-12-04): "shield should be the same shape as the character" —
## the glyph copies the team's team_shape (one of the figure
## silhouettes ShieldBubble.SHAPES knows). An unknown or missing
## shape keeps the cartoon heater-shield silhouette — the classic
## fallback glyph.
static func shield_icon(tint: Color, shape := "shield") -> Dictionary:
	if ShieldBubble.SHAPES.has(shape):
		return {"shape": shape, "radius": 11.0, "color": tint}
	return {"shape": "shield", "color": tint}


## Issue #770: the SWITCH slot's glyph — two arrows chasing each other
## around a ring (hand control to the NEXT team member). Static, in
## the slot's classic yellow: the handover plays no team-colored
## effect in-game, so there is no tint to preview.
static func switch_icon() -> Dictionary:
	return {"shape": "swap", "color": Color(0.9, 0.9, 0.4, 1)}


## Issue #770: the TALK slot's glyph — the inventory twin of the
## in-game SPEECH balloon (SpeechBubble): its white fill, its dark
## outline, a tail pointing down-left at the speaker and three text
## dots. The palette comes from SpeechBubble's own constants, so the
## twin follows the in-game original.
static func dialogue_icon() -> Dictionary:
	return {"shape": "balloon",
		"fill": SpeechBubble.FILL, "outline": SpeechBubble.OUTLINE}


## Issue #64: minimal icon canvas — draws one shape centered in the
## slot; since issue #750 it also draws a weapon's PICTURE (the dict's
## "texture") aspect-fitted and centered instead.
class ShapeIcon extends Control:
	var icon: Dictionary
	var icon_scale := 1.0

	func _draw() -> void:
		var c := size / 2.0
		# Issue #750: a picture icon — the weapon's sprite, aspect-fitted
		# into the slot and centered (the registry textures are 4x the
		# drawn size, so the fit downscales them smoothly).
		var tex: Texture2D = icon.get("texture", null) as Texture2D
		if tex != null and tex.get_width() > 0 and tex.get_height() > 0:
			var fit: float = minf(size.x / tex.get_width(),
				size.y / tex.get_height()) * icon_scale
			var s: Vector2 = Vector2(
				tex.get_width(), tex.get_height()) * fit
			draw_texture_rect(tex, Rect2(c - s / 2.0, s), false)
			return
		var col: Color = icon.get("color", Color.WHITE)
		var shape: String = icon.get("shape", "rect")
		if shape == "circle":
			draw_circle(c, icon.get("radius", 8.0) * icon_scale, col)
		elif shape == "ring":
			# Issue #179: outlined circle (teleport tool icon).
			draw_arc(c, icon.get("radius", 8.0) * icon_scale, 0.0, TAU, 32, col, 4.0, true)
		elif shape == "beam":
			# Issue #768: teleport BEAM style — a vertical light shaft
			# with rounded caps (the glyph twin of the in-game beam).
			var bw: float = 10.0 * icon_scale
			var bh: float = 26.0 * icon_scale
			draw_rect(Rect2(c.x - bw * 0.5, c.y - bh * 0.5, bw, bh), col)
			draw_circle(c + Vector2(0.0, -bh * 0.5), bw * 0.5, col)
			draw_circle(c + Vector2(0.0, bh * 0.5), bw * 0.5, col)
		elif shape == "vortex":
			# Issue #768: teleport VORTEX style — three sweeping arcs
			# around a center dot (the spiral's signature).
			var vr: float = icon.get("radius", 9.0) * icon_scale
			for arm in 3:
				var start := TAU * arm / 3.0
				draw_arc(c, vr, start, start + 2.1, 20, col, 3.0, true)
			draw_circle(c, 2.5 * icon_scale, col)
		elif shape == "burst":
			# Issue #768: teleport BURST style — the comic poof star
			# (the in-game burst's little twin).
			var reach: float = icon.get("radius", 10.0) * icon_scale
			var star := PackedVector2Array()
			var spikes := 8
			for i in spikes:
				var a := TAU * i / spikes
				star.append(c + Vector2(cos(a), sin(a)) * reach)
				var b := TAU * (i + 0.5) / spikes
				star.append(c + Vector2(cos(b), sin(b)) * reach * 0.38)
			draw_colored_polygon(star, col)
		elif shape == "swap":
			# Issue #770: the Switch tool's glyph — two arrows chasing
			# each other around a ring (the top arc runs left→right and
			# ends pointing DOWN, the bottom arc runs right→left and
			# ends pointing UP): hand control to the next team member.
			var reach: float = icon.get("radius", 11.0) * icon_scale
			draw_arc(c, reach, PI, TAU, 28, col, 3.5 * icon_scale, true)
			draw_arc(c, reach, 0.0, PI, 28, col, 3.5 * icon_scale, true)
			var head: float = 6.0 * icon_scale
			var wide: float = 4.5 * icon_scale
			# Right head: the top arc's end — travelling downward.
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(reach, head * 0.7),
				c + Vector2(reach - wide, -head * 0.5),
				c + Vector2(reach + wide, -head * 0.5)]), col)
			# Left head: the bottom arc's end — travelling upward.
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-reach, -head * 0.7),
				c + Vector2(-reach - wide, head * 0.5),
				c + Vector2(-reach + wide, head * 0.5)]), col)
		elif shape == "balloon":
			# Issue #770: the Talk tool's glyph — the inventory twin of
			# the in-game SPEECH balloon (SpeechBubble): a white rounded
			# box with a dark border, a tail pointing down-left at the
			# speaker and three little text dots. The palette defaults
			# to the balloon's own constants, so the twin follows the
			# in-game original.
			var fill: Color = icon.get("fill", SpeechBubble.FILL)
			var outline: Color = icon.get("outline", SpeechBubble.OUTLINE)
			var bw: float = 27.0 * icon_scale
			var bh: float = 16.0 * icon_scale
			var x0: float = c.x - bw * 0.5
			var yb: float = c.y + bh * 0.5 - 3.0 * icon_scale
			var box := StyleBoxFlat.new()
			box.bg_color = fill
			box.set_border_width_all(int(2.0 * icon_scale))
			box.border_color = outline
			box.set_corner_radius_all(int(5.0 * icon_scale))
			box.draw(get_canvas_item(),
				Rect2(Vector2(x0, yb - bh), Vector2(bw, bh)))
			# The tail: an outline triangle tucked under the border,
			# then the fill triangle on top (SpeechBubble's own
			# two-pass trick — the mouth opens where the tail meets
			# the body).
			draw_colored_polygon(PackedVector2Array([
				Vector2(x0 + 3.0 * icon_scale, yb - 2.0 * icon_scale),
				Vector2(x0 + 13.0 * icon_scale, yb - 2.0 * icon_scale),
				Vector2(x0 - 4.0 * icon_scale, yb + 8.0 * icon_scale)]), outline)
			draw_colored_polygon(PackedVector2Array([
				Vector2(x0 + 4.5 * icon_scale, yb - 3.0 * icon_scale),
				Vector2(x0 + 11.5 * icon_scale, yb - 3.0 * icon_scale),
				Vector2(x0 - 1.5 * icon_scale, yb + 5.0 * icon_scale)]), fill)
			# Three text dots down the balloon's middle.
			for i in 3:
				draw_circle(Vector2(
					c.x + (i - 1.0) * 6.5 * icon_scale,
					yb - bh * 0.5), 1.7 * icon_scale, outline)
		elif ShieldBubble.SHAPES.has(shape):
			# Issue #769 rework: the figure silhouettes — the Shield slot's
			# glyph copies the acting team's body shape (square, circle,
			# triangle, star, ellipse), drawn flat in the team tint, the
			# inventory twin of the in-game character-shaped shield. An
			# ellipse body renders as a circle on the square figure control
			# (ModularCharacterVisual scales by its control's aspect), so
			# the glyph mirrors that with a gentle vertical squeeze.
			var reach: float = icon.get("radius", 11.0) * icon_scale
			match shape:
				"triangle":
					draw_colored_polygon(PackedVector2Array([
						c + Vector2(0.0, -reach * 0.95),
						c + Vector2(reach * 0.85, reach * 0.78),
						c + Vector2(-reach * 0.85, reach * 0.78)]), col)
				"star":
					var star := PackedVector2Array()
					for i in 10:
						var a := -PI / 2.0 + TAU * i / 10.0
						var rad: float = reach * 0.95 \
								if i % 2 == 0 else reach * 0.43
						star.append(c + Vector2(cos(a), sin(a)) * rad)
					draw_colored_polygon(star, col)
				"ellipse":
					draw_set_transform(c, 0.0, Vector2(1.0, 0.78))
					draw_circle(Vector2.ZERO, reach * 0.85, col)
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
				"square":
					var half: float = reach * 0.8
					draw_rect(Rect2(c - Vector2(half, half),
							Vector2(half, half) * 2.0), col)
				_:
					draw_circle(c, icon.get("radius", 11.0) * icon_scale, col)
		elif shape == "shield":
			# Issue #769: the shield tool's FALLBACK glyph — the
			# heater-shield silhouette (flat top, sides tapering to a
			# point), worn when no figure is acting or its shape is
			# unknown.
			var reach: float = icon.get("radius", 11.0) * icon_scale
			var half: float = reach * 0.78
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-half, -reach * 0.9),
				c + Vector2(half, -reach * 0.9),
				c + Vector2(half, -reach * 0.05),
				c + Vector2(0.0, reach),
				c + Vector2(-half, -reach * 0.05)]), col)
		else:
			var s: Vector2 = icon.get("size", Vector2(20, 6)) * icon_scale
			draw_rect(Rect2(c - s / 2.0, s), col)
