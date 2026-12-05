extends Node
## Regression check for issue #769: the Shield tool gets its
## VISUALIZATION on every side it appears —
##   1. IN-GAME (ShieldBubble): set_shielded(true) wraps the figure in
##      a LIVE team-tinted energy shield (a ShieldBubble child that is
##      not a Control, so it can never eat a click);
##   1b. THE REWORK (owner 2026-12-04: "shield should be the same
##      shape as the character"): the shield copies the figure's
##      team_shape silhouette — a triangle figure wears a triangular
##      shield; an unknown shape falls back to the circle dome;
##   1c. THE REWORK 2 (owner 2026-12-05: "the shield should fit the
##      character's shape and have the same orientation — connected
##      to the character's orientation"): the shield MIRRORS the body
##      visual's rotation every frame (the gravity-aligned base plus
##      the walk tilt — the exact orientation the rendered body has),
##      re-resolving the visual when it hides (a team-shape swap);
##   2. THE BLOCK: a blocked attack still lands no damage (#255 rule)
##      and POPS the shield's break animation, which frees itself;
##   3. THE QUIET CLEAR: the end-of-turn clear sinks the shield away
##      with the fade animation, which frees itself too;
##   4. IN THE INVENTORY: WeaponInventory.shield_icon maps the acting
##      team's tint AND silhouette (one of the five figure shapes),
##      the Shield slot's fallback glyph is the heater shield, and the
##      ShapeIcon draws every figure glyph without errors.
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

	# --- 1) The shield wraps a shielded figure ------------------------
	var hero: CharacterBody2D = PlayerScript.new()
	hero.add_to_group("player_team")
	add_child(hero)
	await get_tree().process_frame
	hero.set_shielded(true)
	var dome: Node = hero.get_node_or_null("Shield")
	_check(dome is ShieldBubble,
		"set_shielded(true) must wrap the figure in a ShieldBubble shield")
	_check(bool(hero.get("shielded")),
		"raising the shield must keep the shielded flag set")
	if dome is ShieldBubble:
		_check(dome.tint == hero.get("team_color"),
			"the shield must be tinted with the figure's team color")
		_check(dome.shape == str(hero.get("team_shape")),
			"the shield must copy the figure's team_shape silhouette")
		_check(dome.state == ShieldBubble.State.HOLD,
			"a fresh shield must be in the breathing HOLD state")
		_check(not (dome is Control),
			"the shield must not be a Control — it can never eat a click")
		# The shield must survive and keep breathing through frames.
		await get_tree().create_timer(0.25).timeout
		_check(is_instance_valid(dome),
			"the standing shield must keep breathing, not free itself")

	# --- 2) A blocked attack pops the break animation -----------------
	hero.set("health", 60)
	hero.take_damage(30)
	_check(int(hero.get("health")) == 60,
		"the shielded figure must take no damage from the blocked attack")
	_check(not bool(hero.get("shielded")),
		"blocking ONE attack must consume (remove) the shield")
	_check(is_instance_valid(dome)
			and dome.state == ShieldBubble.State.BREAK,
		"the blocked hit must pop the shield's break animation")
	await get_tree().create_timer(
			ShieldBubble.BREAK_TIME + 0.35).timeout
	_check(not is_instance_valid(dome),
		"the break animation must free the shield when it ends")
	hero.take_damage(10)
	_check(int(hero.get("health")) == 50,
		"after the block the shield is gone — the next attack must land")

	# --- 3) The quiet clear sinks the shield away ---------------------
	hero.set_shielded(true)
	var dome2: Node = hero.get_node_or_null("Shield")
	_check(dome2 is ShieldBubble,
		"the shield must be raisable again after a pop")
	hero.set_shielded(false)
	_check(not bool(hero.get("shielded")),
		"the quiet clear must clear the shielded flag")
	_check(is_instance_valid(dome2)
			and dome2.state == ShieldBubble.State.FADE,
		"the quiet clear must sink the shield with the fade animation")
	await get_tree().create_timer(
			ShieldBubble.FADE_TIME + 0.2).timeout
	_check(not is_instance_valid(dome2),
		"the fade animation must free the shield when it ends")
	hero.queue_free()

	# --- 1b) The rework: the shield copies the figure's shape ---------
	var buddy: CharacterBody2D = PlayerScript.new()
	buddy.add_to_group("player_team")
	add_child(buddy)
	await get_tree().process_frame
	# A triangle figure wears a TRIANGULAR shield.
	buddy.set("team_shape", "triangle")
	buddy.set_shielded(true)
	var twin: Node = buddy.get_node_or_null("Shield")
	_check(twin is ShieldBubble,
		"a triangle figure must get its ShieldBubble shield")
	if twin is ShieldBubble:
		_check(twin.shape == "triangle",
			"a triangle figure's shield must be the triangle silhouette")
		_check(ShieldBubble.SHAPES.has(str(buddy.get("team_shape"))),
			"the figure's team_shape must be a copyable silhouette")
	buddy.set_shielded(false)
	# Let the fading twin free itself first — two live shields on one
	# figure would collide on the "Shield" child name.
	await get_tree().create_timer(
			ShieldBubble.FADE_TIME + 0.15).timeout
	# An unknown shape falls back to the circle dome (never crashes).
	buddy.set("team_shape", "hexagon")
	buddy.set_shielded(true)
	var odd: Node = buddy.get_node_or_null("Shield")
	_check(odd is ShieldBubble,
		"an unknown team_shape must still raise a shield")
	if odd is ShieldBubble:
		_check(odd.shape == "circle",
			"an unknown team_shape must fall back to the circle dome")
	buddy.set_shielded(false)
	buddy.queue_free()

	# --- 1c) The rework 2: the shield follows the figure's orientation
	# A bare Node2D figure with a plain body visual (the same body-child
	# rule Player._attach_animator uses) — no physics fight over the
	# rotation, so the mirroring itself is what is under test.
	var figure := Node2D.new()
	add_child(figure)
	var body := ColorRect.new()
	body.name = "Body"
	body.size = Vector2(48, 48)
	body.position = Vector2(-24, -24)
	figure.add_child(body)
	var orb: ShieldBubble = ShieldBubble.raise(figure)
	_check(orb.get_parent() == figure,
		"raise() must parent the shield to the figure")
	# The shield leans WITH the body: mirror its rotation every frame.
	# (process_frame fires BEFORE the node's _process, so two frames
	# guarantee the mirror has actually run.)
	body.rotation = 0.7
	await get_tree().process_frame
	await get_tree().process_frame
	_check(is_equal_approx(orb.rotation, 0.7),
		"the shield must mirror the body visual's rotation")
	body.rotation = -1.2
	await get_tree().process_frame
	await get_tree().process_frame
	_check(is_equal_approx(orb.rotation, -1.2),
		"the shield must keep tracking the body visual's rotation")
	# A hidden body visual (a team-shape swap mid-shield) must not steer
	# the shield — it re-resolves its visual instead of tracking a node
	# that is no longer rendered.
	body.visible = false
	body.rotation = 2.5
	await get_tree().process_frame
	await get_tree().process_frame
	_check(is_instance_valid(orb)
			and not is_equal_approx(orb.rotation, 2.5),
		"a hidden body visual must not steer the shield's rotation")
	figure.queue_free()

	# --- 4) The inventory glyph ---------------------------------------
	var blue := Color(0.25, 0.4, 0.95, 1)
	var team_tint := Color(0.75, 0.2, 0.45, 1)
	var fallback: Dictionary = \
			InvScript.TOOL_ICONS[ToolState.TOOL_SHIELD]
	_check(str(fallback.get("shape")) == "shield",
		"the Shield slot's fallback glyph must be the shield silhouette")
	_check(fallback.get("color") == blue,
		"the fallback glyph must keep the classic shield blue")
	var glyph := InvScript.shield_icon(team_tint, "triangle")
	_check(glyph["shape"] == "triangle" and glyph["color"] == team_tint,
		"shield_icon must copy the acting team's silhouette and tint")
	var unknown: Dictionary = InvScript.shield_icon(team_tint, "hexagon")
	_check(str(unknown.get("shape")) == "shield"
			and unknown.get("color") == team_tint,
		"an unknown shape must keep the heater-shield fallback glyph")
	# Every figure glyph must draw: ShapeIcon is the inventory's icon
	# canvas — exercise all five silhouettes the shield can copy.
	var figs: Array = []
	for shape_name in ShieldBubble.SHAPES:
		var fig: Control = InvScript.ShapeIcon.new()
		fig.icon = InvScript.shield_icon(team_tint, shape_name)
		fig.icon_scale = 2.0
		fig.size = Vector2(60, 44)
		add_child(fig)
		fig.queue_redraw()
		figs.append(fig)
	await get_tree().process_frame
	for fig in figs:
		_check(is_instance_valid(fig),
			"every figure-shape glyph must survive being drawn")
		fig.queue_free()

	var ok := failures == 0
	print("ok=%s" % str(ok).to_lower())
	await get_tree().process_frame
	get_tree().quit(0 if ok else 1)
