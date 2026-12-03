extends Node
## Regression check for issue #750: every WEAPON inventory slot shows
## the weapon's real PICTURE — the cartoon sprite from the WeaponVisuals
## registry, the same one the character holds in hands — while the TOOL
## slots keep their geometric icons (the ROCK's slot shows its boulder
## picture since issue #762), and the mobile enlargement still works
## (the pictures fit the bigger slots themselves).
##
## Run headless: godot --headless res://tests/test_issue750.tscn
## Exit code 0 = pass.

const Visuals := preload("res://scripts/WeaponVisuals.gd")
const ToolState := preload("res://scripts/ToolInventory.gd")


func _ready() -> void:
	var ok := true
	var hud := WeaponInventory
	if hud == null:
		print("ISSUE750 weapon_inventory_loaded=false")
		get_tree().quit(1)
		return
	# The autoload builds its slots in _ready — wait one frame to be safe.
	await get_tree().process_frame

	var slots: Array = hud._slots
	var tool_slots: Array = hud._tool_slots
	var names: Array = hud.WEAPONS

	var counts_ok: bool = slots.size() == names.size() \
			and tool_slots.size() == ToolState.TOOLS.size()
	print("ISSUE750 slot_counts=", counts_ok,
		" weapons=", slots.size(), " tools=", tool_slots.size())
	ok = ok and counts_ok

	# --- Weapon slots: the registry picture, one per weapon. ---
	for i in mini(slots.size(), names.size()):
		var slot: Button = slots[i]
		var def: Dictionary = slot.get_child(0).get("icon")
		var has_tex: bool = def.has("texture")
		var same_tex: bool = has_tex and def["texture"] \
				== Visuals.style(hud._style_index(i))["texture"]
		print("ISSUE750 weapon ", i, " ", names[i], " picture=", same_tex)
		ok = ok and same_tex

	# --- Tool slots: still geometric (no pictures) — except the ROCK
	# (issue #762): its slot shows the cartoon boulder sprite, the same
	# texture the character holds and the thrown body flies. ---
	var rock_tex: Texture2D = Visuals.STYLES[4]["texture"]
	for i in mini(tool_slots.size(), ToolState.TOOLS.size()):
		var tslot: Button = tool_slots[i]
		var tdef: Dictionary = tslot.get_child(0).get("icon")
		var good: bool
		if ToolState.TOOLS[i] == "Rock":
			good = tdef.has("texture") and tdef["texture"] == rock_tex
		else:
			good = not tdef.has("texture")
		print("ISSUE750 tool ", i, " ", ToolState.TOOLS[i],
			" icon_ok=", good)
		ok = ok and good

	# --- Mobile layout: the slots still grow to 120x88 and the pictures
	# keep icon_scale 1 — they fit the doubled slot by themselves. ---
	hud._apply_mobile_layout()
	var mobile_ok: bool = true
	for i in mini(slots.size(), names.size()):
		var slot: Button = slots[i]
		var icon_scale: Variant = slot.get_child(0).get("icon_scale")
		if slot.custom_minimum_size != Vector2(120, 88) or icon_scale != 1.0:
			mobile_ok = false
	print("ISSUE750 mobile_layout=", mobile_ok)
	ok = ok and mobile_ok

	print("ISSUE750 ok=", ok)
	get_tree().quit(0 if ok else 1)
