extends Node
## Regression check for issue #751: every level-item box — first aid,
## weapon bundle, tool bundle — draws its own cartoon SPRITE (the
## generated assets/items PNGs, the shared arsenal recipe) as a
## centered Sprite2D at the exact quarter draw scale, and the #364
## plain ColorRect squares are gone. The registry table, the generator
## recipe markers and the assets/items directory contents are pinned
## alongside, mirroring test_issue723's arsenal checks.
##
## Run headless: godot --headless res://tests/test_issue751.tscn
## Exit code 0 = pass.

## One [kind, texture path] row per box — the full box map.
const KIND_ROWS := [
	[LevelItem.Kind.FIRST_AID, "res://assets/items/first_aid.png"],
	[LevelItem.Kind.WEAPON_BUNDLE, "res://assets/items/weapon_bundle.png"],
	[LevelItem.Kind.TOOL_BUNDLE, "res://assets/items/tool_bundle.png"],
]

## The box generator (the art's source of truth) — must keep the shared
## arsenal recipe markers, exactly like test_issue723 pins them.
const GENERATOR := "res://scripts/gen_item_boxes.py"
const RECIPE_SCALE := "S = 16.0"
const RECIPE_OUTLINE_WIDTH := "W_OUT = int(1.8 * S)"
const RECIPE_OUTLINE_COLOR := "O = (31, 20, 41, 255)"

## The expected contents of assets/items: the three PNGs plus their
## .import sidecars, nothing else.
const BOX_TEXTURES := [
	"res://assets/items/first_aid.png",
	"res://assets/items/weapon_bundle.png",
	"res://assets/items/tool_bundle.png",
]

## The expected texture size: a 64x64 in-game box authored at the 4x
## texture scale — the arsenal-wide 4:1 source:draw ratio.
const EXPECTED_TEX_SIZE := Vector2i(256, 256)

var failures := 0


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	push_error("FAIL: %s" % message)


func _ready() -> void:
	await get_tree().physics_frame

	# --- 1) Registry: every kind maps to its texture, quarter scale --
	_check(LevelItem.BOX_SPRITES.size() == 3,
			"the box sprite table must hold exactly the three kinds")
	for row in KIND_ROWS:
		var kind: int = row[0]
		var path: String = row[1]
		var tex: Texture2D = LevelItem.BOX_SPRITES[kind]
		_check(tex != null, "the kind %d must resolve a sprite" % kind)
		if tex == null:
			continue
		_check(tex.resource_path == path,
				("the kind %d sprite must be %s (got %s)")
				% [kind, path, tex.resource_path])
		_check(Vector2i(tex.get_width(), tex.get_height())
					== EXPECTED_TEX_SIZE,
				("the %s texture must stay 256x256 (got %dx%d)")
				% [path.get_file(), tex.get_width(), tex.get_height()])
	_check(LevelItem.BOX_SPRITE_SIZE
				== Vector2(LevelItem.SIZE, LevelItem.SIZE),
			"the box draw size must stay the item SIZE (got %s)"
			% LevelItem.BOX_SPRITE_SIZE)
	for row in KIND_ROWS:
		var tex: Texture2D = LevelItem.BOX_SPRITES[row[0]]
		_check(LevelItem.BOX_SPRITE_SIZE
					== Vector2(tex.get_width(), tex.get_height()) * 0.25,
				("the %s draw size must stay the exact 4:1 quarter of its "
				+ "texture (got %s for %dx%d)")
				% [tex.resource_path.get_file(), LevelItem.BOX_SPRITE_SIZE,
					tex.get_width(), tex.get_height()])

	# --- 2) Live build: one Sprite2D per item, no ColorRect left -----
	for row in KIND_ROWS:
		var kind: int = row[0]
		var item := LevelItem.new()
		item.kind = kind
		add_child(item)
		await get_tree().physics_frame
		var sprites: Array = []
		var rects: Array = []
		for child in item.get_children():
			if child is Sprite2D:
				sprites.append(child)
			elif child is ColorRect:
				rects.append(child)
		var label: String = LevelItem.kind_name(kind)
		_check(sprites.size() == 1 and rects.is_empty(),
				("the %s must draw exactly one Sprite2D and no ColorRect "
				+ "(got %d sprites, %d rects)")
				% [label, sprites.size(), rects.size()])
		if sprites.size() == 1:
			var spr: Sprite2D = sprites[0]
			_check(spr.texture == LevelItem.BOX_SPRITES[kind],
					"the %s sprite must draw its registry texture" % label)
			_check(spr.scale.distance_to(Vector2(0.25, 0.25)) < 0.01,
					("the %s sprite must draw at the quarter scale (got %s)")
					% [label, spr.scale])
		item.queue_free()
		await get_tree().physics_frame

	# --- 3) Generator: the shared arsenal recipe markers -------------
	var src := FileAccess.get_file_as_string(GENERATOR)
	_check(src.length() > 0, "the generator must exist and read (%s)"
			% GENERATOR)
	if src.length() > 0:
		_check(src.contains(RECIPE_SCALE),
				"the generator must keep the 16x work scale (%s)" % GENERATOR)
		_check(src.contains(RECIPE_OUTLINE_WIDTH),
				("the generator must keep the 1.8 in-game-px bold outline "
				+ "(%s)") % GENERATOR)
		_check(src.contains(RECIPE_OUTLINE_COLOR),
				("the generator must keep the character outline color (%s)")
				% GENERATOR)

	# --- 4) Cleanup: exactly the three box PNGs in assets/items ------
	var dir := DirAccess.open("res://assets/items")
	_check(dir != null, "assets/items must open")
	if dir != null:
		var names := {}
		dir.list_dir_begin()
		var fname := dir.get_next()
		while fname != "":
			if fname != "." and fname != "..":
				names[fname] = true
			fname = dir.get_next()
		dir.list_dir_end()
		_check(names.size() == BOX_TEXTURES.size() * 2,
				("assets/items must hold exactly the 3 PNGs and their "
				+ ".import sidecars (got %s entries)") % names.size())
		for tex_path: String in BOX_TEXTURES:
			var base: String = tex_path.get_file()
			_check(names.has(base),
					"the referenced box PNG must exist (%s)" % base)
			_check(names.has(base + ".import"),
					"the box PNG import sidecar must exist (%s)" % base)

	_finish()


func _finish() -> void:
	if failures == 0:
		print("ISSUE751 ok=true (item box visuals: registry sprites, quarter scale, live build, recipe, assets)")
	else:
		print("ISSUE751 ok=false failures=", failures)
	get_tree().quit(1 if failures > 0 else 0)
