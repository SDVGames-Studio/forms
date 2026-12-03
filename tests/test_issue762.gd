extends Node
## Regression check for issue #762: the Rock tool gets its VISUALIZATION
## on every side it appears —
##   1. HELD in hands (WeaponVisuals.STYLES[4]): the cartoon boulder
##      sprite at the shared 4:1 quarter draw size, the identity color
##      kept, the lobbed-tool hold tuning present;
##   2. IN FLIGHT / AT REST (WeaponVisuals.PROJECTILE_SPRITES +
##      ProjectileBody._sprite_key): the ROCK rigid body renders the
##      boulder Sprite2D with a transparent rect fill;
##   3. IN THE INVENTORY (WeaponInventory's rock tool slot): the slot's
##      picture is the same boulder texture, the other four tools keep
##      their geometric icons, and the mobile picture self-fit works;
##   4. THE GENERATOR follows the shared arsenal recipe and the texture
##      file exists.
##
## Run headless: godot --headless res://tests/test_issue762.tscn
## Exit code 0 = pass.

const WeaponVisualsScript := preload("res://scripts/WeaponVisuals.gd")
const BodyScript := preload("res://scripts/ProjectileBody.gd")
const ToolState := preload("res://scripts/ToolInventory.gd")


func _check(ok: bool, message: String) -> bool:
	if not ok:
		push_error("FAIL: %s" % message)
	return ok


func _ready() -> void:
	var ok := true
	await get_tree().process_frame

	var styles: Array = WeaponVisualsScript.STYLES
	var rock: Dictionary = styles[4]

	# --- 1) Held: the boulder sprite in the registry style -----------
	ok = _check(rock.has("texture")
				and rock["texture"] == WeaponVisualsScript.ROCK_TEX,
			"the rock style must carry the boulder sprite") and ok
	var tex: Texture2D = WeaponVisualsScript.ROCK_TEX
	ok = _check((rock["size"] as Vector2) == Vector2(
				tex.get_width(), tex.get_height()) * 0.25,
			"the rock draw size must be the exact 4:1 quarter (got %s)"
			% rock["size"]) and ok
	ok = _check(rock["color"] == Color(0.55, 0.5, 0.45, 1),
			"the rock identity color must stay (got %s)" % rock["color"]) and ok
	var hold_anchor: float = WeaponVisualsScript.anchor(4)
	ok = _check(hold_anchor >= 26.0 and hold_anchor <= 34.0,
			"the rock anchor must sit in the #559 band (got %s)"
			% hold_anchor) and ok
	ok = _check(rock.has("lift_keep") and rock.has("drop"),
			"the rock must carry the waist-hold tuning") and ok
	var kick: float = WeaponVisualsScript.recoil(4)
	ok = _check(kick >= 3.0 and kick <= 8.0,
			"the rock throw kick must stay small (got %s)" % kick) and ok

	# --- 2) In flight / at rest: the thrown body draws the sprite ----
	var proj: Dictionary = WeaponVisualsScript.projectile_sprite("rock")
	ok = _check(not proj.is_empty()
				and proj["texture"] == WeaponVisualsScript.ROCK_TEX
				and (proj["size"] as Vector2) == Vector2(16, 16),
			"the thrown rock must have a registry projectile sprite") and ok
	var level := Node2D.new()
	add_child(level)
	var body := RigidBody2D.new()
	body.set_script(BodyScript)
	body.setup(BodyScript.Kind.ROCK, Vector2.ZERO, 0, 3.0,
			Vector2(16, 16), Color(0.55, 0.5, 0.45, 1),
			BodyScript.ROCK_GROUND_RADIUS, 0.8)
	level.add_child(body)
	var sprite: Sprite2D = null
	var rect_fill := Color.WHITE
	for child in body.get_children():
		if child is ColorRect:
			rect_fill = (child as ColorRect).color
			for sub in (child as ColorRect).get_children():
				if sub is Sprite2D:
					sprite = sub
	ok = _check(sprite != null
				and sprite.texture == WeaponVisualsScript.ROCK_TEX,
			"the rock rigid body must render the boulder Sprite2D") and ok
	ok = _check(rect_fill.a == 0.0,
			"the rock visual rect fill must be transparent (sprite is the body)") and ok

	# --- 3) In the inventory: the rock tool slot picture --------------
	var hud = WeaponInventory
	ok = _check(hud != null, "the WeaponInventory autoload must exist") and ok
	if hud != null:
		var tool_slots: Array = hud._tool_slots
		var rock_idx := ToolState.TOOLS.find("Rock")
		ok = _check(tool_slots.size() == ToolState.TOOLS.size(),
				"the tool slots must all exist") and ok
		if rock_idx >= 0 and rock_idx < tool_slots.size():
			var def: Dictionary = tool_slots[rock_idx].get_child(0).get("icon")
			ok = _check(def.has("texture")
					and def["texture"] == WeaponVisualsScript.ROCK_TEX,
					"the rock tool slot must show the boulder picture") and ok
		# The other tools keep their geometric icons.
		for i in mini(tool_slots.size(), ToolState.TOOLS.size()):
			if ToolState.TOOLS[i] == "Rock":
				continue
			var tdef: Dictionary = tool_slots[i].get_child(0).get("icon")
			ok = _check(not tdef.has("texture"),
					"the %s tool must keep its geometric icon"
					% ToolState.TOOLS[i]) and ok
		# Mobile: the rock picture self-fits the doubled slot (scale 1).
		hud._apply_mobile_layout()
		if rock_idx >= 0 and rock_idx < tool_slots.size():
			var pic_scale: Variant = tool_slots[rock_idx].get_child(0).get("icon_scale")
			ok = _check(pic_scale == 1.0,
					"the rock picture must self-fit the mobile slot (icon_scale 1)") and ok

	# --- 4) The generator follows the shared arsenal recipe ----------
	var src := FileAccess.get_file_as_string("res://scripts/gen_rock.py")
	ok = _check(src.length() > 0, "gen_rock.py must exist and read") and ok
	if src.length() > 0:
		ok = _check(src.contains("S = 16.0"),
				"gen_rock.py must keep the 16x work scale") and ok
		ok = _check(src.contains("W_OUT = int(1.8 * S)"),
				"gen_rock.py must keep the 1.8 in-game-px bold outline") and ok
		ok = _check(src.contains("O = (31, 20, 41, 255)"),
				"gen_rock.py must keep the character outline color") and ok
	ok = _check(FileAccess.file_exists("res://assets/weapons/rock.png"),
			"the rock texture must exist") and ok

	print("ISSUE762 ok=", ok)
	get_tree().quit(0 if ok else 1)
