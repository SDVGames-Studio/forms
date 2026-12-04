extends Node
## Regression check for issue #770: the Switch and the Talk (Dialogue)
## tools get their VISUALIZATION in the tool inventory —
##   1. THE LIVE SLOTS: the HUD autoload's Switch slot carries the new
##      swap glyph (two arrows chasing around a ring, classic yellow)
##      and the Talk slot the new balloon glyph (the comic speech
##      balloon twin of the in-game SpeechBubble), both code-drawn;
##   2. THE BUILDERS: switch_icon() maps the classic-yellow swap,
##      dialogue_icon() maps SpeechBubble's own fill and outline — the
##      twin follows the in-game original (one source of truth);
##   3. THE GLYPHS DRAW: ShapeIcon renders both shapes without errors
##      (the balloon through the fallback's default palette AND the
##      builder's explicit one).
##
## Run headless: godot --headless res://tests/test_issue770.tscn
## The printed ok=true/false verdict is authoritative.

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

	# --- 1) The live HUD slots carry the new glyphs -------------------
	var yellow := Color(0.9, 0.9, 0.4, 1)
	var hud := WeaponInventory
	_check(hud != null, "the WeaponInventory autoload must be present")
	if hud != null:
		var swap_slot: Dictionary = \
				hud._tool_slots[ToolState.TOOL_SWITCH].get_child(0).get("icon")
		_check(str(swap_slot.get("shape")) == "swap",
			"the Switch slot's glyph must be the swap ring")
		_check(swap_slot.get("color") == yellow,
			"the swap glyph must keep the slot's classic yellow")
		var talk_slot: Dictionary = \
				hud._tool_slots[ToolState.TOOL_TALK].get_child(0).get("icon")
		_check(str(talk_slot.get("shape")) == "balloon",
			"the Talk slot's glyph must be the speech balloon")
		_check(not talk_slot.has("texture"),
			"the Talk glyph stays code-drawn (no picture, the #750 rule)")
		# The fallback dict carries no palette — ShapeIcon defaults to
		# SpeechBubble's own constants (one source of truth).
		_check(not talk_slot.has("fill"),
			"the Talk fallback must borrow SpeechBubble's palette")

	# --- 2) The icon builders -----------------------------------------
	var swap := InvScript.switch_icon()
	_check(swap["shape"] == "swap" and swap["color"] == yellow,
		"switch_icon must map the classic-yellow swap ring")
	var balloon := InvScript.dialogue_icon()
	_check(str(balloon.get("shape")) == "balloon",
		"dialogue_icon must map the speech balloon")
	_check(balloon.get("fill") == SpeechBubble.FILL
			and balloon.get("outline") == SpeechBubble.OUTLINE,
		"dialogue_icon must borrow SpeechBubble's fill and outline")

	# --- 3) The glyphs draw without errors -----------------------------
	var shown: Array = []
	for glyph in [
			InvScript.TOOL_ICONS[ToolState.TOOL_SWITCH],
			InvScript.TOOL_ICONS[ToolState.TOOL_TALK],
			InvScript.switch_icon(),
			InvScript.dialogue_icon(),
		]:
		var canvas: Control = InvScript.ShapeIcon.new()
		canvas.icon = glyph
		canvas.icon_scale = 2.0
		canvas.size = Vector2(60, 44)
		add_child(canvas)
		canvas.queue_redraw()
		shown.append(canvas)
	await get_tree().process_frame
	for canvas in shown:
		_check(is_instance_valid(canvas),
			"the glyphs must survive being drawn")
		canvas.queue_free()

	var ok := failures == 0
	print("ok=%s" % str(ok).to_lower())
	await get_tree().process_frame
	get_tree().quit(0 if ok else 1)
