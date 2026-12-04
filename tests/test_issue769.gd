extends Node
## Regression check for issue #769: the Shield tool gets its
## VISUALIZATION on every side it appears —
##   1. IN-GAME (ShieldBubble): set_shielded(true) wraps the figure in
##      a LIVE team-tinted energy dome (a ShieldBubble child that is
##      not a Control, so it can never eat a click);
##   2. THE BLOCK: a blocked attack still lands no damage (#255 rule)
##      and POPS the dome's break animation, which frees itself;
##   3. THE QUIET CLEAR: the end-of-turn clear sinks the dome away
##      with the fade animation, which frees itself too;
##   4. IN THE INVENTORY: WeaponInventory.shield_icon maps the team
##      tint, the Shield slot's fallback glyph is the new silhouette,
##      and the ShapeIcon draws it without errors.
##
## Run headless: godot --headless res://tests/test_issue769.tscn
## The printed ok=true/false verdict is authoritative.

const PlayerScript := preload("res://scripts/Player.gd")
const InvScript := preload("res://scripts/WeaponInventory.gd")
const ToolState := preload("res://scripts/ToolInventory.gd")

var failures := 0


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	push_error("FAIL: %s" % message)


func _ready() -> void:
	await get_tree().process_frame

	# --- 1) The dome wraps a shielded figure -------------------------
	var hero: CharacterBody2D = PlayerScript.new()
	hero.add_to_group("player_team")
	add_child(hero)
	await get_tree().process_frame
	hero.set_shielded(true)
	var dome: Node = hero.get_node_or_null("Shield")
	_check(dome is ShieldBubble,
		"set_shielded(true) must wrap the figure in a ShieldBubble dome")
	_check(bool(hero.get("shielded")),
		"raising the dome must keep the shielded flag set")
	if dome is ShieldBubble:
		_check(dome.tint == hero.get("team_color"),
			"the dome must be tinted with the figure's team color")
		_check(dome.state == ShieldBubble.State.HOLD,
			"a fresh dome must be in the breathing HOLD state")
		_check(not (dome is Control),
			"the dome must not be a Control — it can never eat a click")
		# The dome must survive and keep breathing through frames.
		await get_tree().create_timer(0.25).timeout
		_check(is_instance_valid(dome),
			"the standing dome must keep breathing, not free itself")

	# --- 2) A blocked attack pops the break animation -----------------
	hero.set("health", 60)
	hero.take_damage(30)
	_check(int(hero.get("health")) == 60,
		"the shielded figure must take no damage from the blocked attack")
	_check(not bool(hero.get("shielded")),
		"blocking ONE attack must consume (remove) the shield")
	_check(is_instance_valid(dome)
			and dome.state == ShieldBubble.State.BREAK,
		"the blocked hit must pop the dome's break animation")
	await get_tree().create_timer(
			ShieldBubble.BREAK_TIME + 0.35).timeout
	_check(not is_instance_valid(dome),
		"the break animation must free the dome when it ends")
	hero.take_damage(10)
	_check(int(hero.get("health")) == 50,
		"after the block the shield is gone — the next attack must land")

	# --- 3) The quiet clear sinks the dome away -----------------------
	hero.set_shielded(true)
	var dome2: Node = hero.get_node_or_null("Shield")
	_check(dome2 is ShieldBubble,
		"the dome must be raisable again after a pop")
	hero.set_shielded(false)
	_check(not bool(hero.get("shielded")),
		"the quiet clear must clear the shielded flag")
	_check(is_instance_valid(dome2)
			and dome2.state == ShieldBubble.State.FADE,
		"the quiet clear must sink the dome with the fade animation")
	await get_tree().create_timer(
			ShieldBubble.FADE_TIME + 0.2).timeout
	_check(not is_instance_valid(dome2),
		"the fade animation must free the dome when it ends")
	hero.queue_free()

	# --- 4) The inventory glyph ---------------------------------------
	var blue := Color(0.25, 0.4, 0.95, 1)
	var team_tint := Color(0.75, 0.2, 0.45, 1)
	var fallback: Dictionary = \
			InvScript.TOOL_ICONS[ToolState.TOOL_SHIELD]
	_check(str(fallback.get("shape")) == "shield",
		"the Shield slot's fallback glyph must be the shield silhouette")
	_check(fallback.get("color") == blue,
		"the fallback glyph must keep the classic shield blue")
	var glyph := InvScript.shield_icon(team_tint)
	_check(glyph["shape"] == "shield" and glyph["color"] == team_tint,
		"shield_icon must map the acting team's tint to the silhouette")
	# The glyph must draw: ShapeIcon is the inventory's icon canvas.
	var shown: Control = InvScript.ShapeIcon.new()
	shown.icon = glyph
	shown.icon_scale = 2.0
	shown.size = Vector2(60, 44)
	add_child(shown)
	shown.queue_redraw()
	await get_tree().process_frame
	_check(is_instance_valid(shown),
		"the shield glyph must survive being drawn")
	shown.queue_free()

	var ok := failures == 0
	print("ok=%s" % str(ok).to_lower())
	await get_tree().process_frame
	get_tree().quit(0 if ok else 1)
