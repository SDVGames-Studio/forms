class_name TeleportFx
extends Node2D
## Issue #768: TELEPORT appearance effects — the visual half of the
## teleport tool's redesign. A few styles the player picks PER TEAM in
## the team customization menu (GameConfig.TELEPORT_STYLES, one of
## them the default); every teleport hop in the game — the player tool
## (ToolInventory) and the NPC shortcut (Npc, issue #221) — pops the
## chosen effect at BOTH ends of the jump:
##
##   DEPART  — the effect collapses into the spot the figure leaves;
##   ARRIVE  — the effect blooms open where the figure appears.
##
## Drawn entirely in code — no assets — in the same flat-fill cartoon
## language as CartoonBlast (#718): bold dark outline rings, flat
## tints, a white-hot core, and the whole effect tinted with the TEAM
## COLOR so a hop reads as that team's signature the same moment the
## sound plays. Purely visual: nothing in the game reads this node,
## and it frees itself when the animation ends.

enum Mode { DEPART, ARRIVE }

## How long one teleport effect stays on screen (seconds) — one beat,
## the hop sound's twin.
const TIME := 0.5

## The shared dark cartoon outline of the weapon/character art (the
## same value as CartoonBlast, so every effect rims identically).
const OUTLINE := Color(0.13, 0.10, 0.08, 1.0)
## Tint for a figure that carries no team color (should not happen in
## play — every Player/Npc owns one): the classic teleport cyan, the
## color the tool's inventory icon has always worn.
const FALLBACK_COLOR := Color(0.2, 0.7, 0.95, 1.0)
## The white-hot core shared by every style.
const CORE := Color(1.0, 0.97, 0.86, 1.0)

## Peak effect radius in px — sized from the figure body
## (CharacterStats.BODY_SIZE's 64 px; a hair smaller so the bloom does
## not swallow a neighbour).
var size := 56.0

## Which of GameConfig.TELEPORT_STYLES this node draws.
var style := "ring"

## The team color the effect is tinted with.
var tint := FALLBACK_COLOR

## Whether the effect BLOOMS open at the hop's destination (ARRIVE)
## or COLLAPSES into the hop's origin (DEPART).
var mode: int = Mode.ARRIVE

## Animation progress 0→1, tweened linearly; every visual curve (the
## eased expansion, the spin, the fade) is derived from it inside
## _draw so each part can ease independently. The setter repaints on
## every step — one tween drives the whole effect.
var progress := 0.0:
	set(v):
		progress = v
		queue_redraw()

## Sparkle flight angles — random per instance so two hops in a row
## never look photocopied (mirrors CartoonBlast's fleck angles).
var _sparkle_angles: PackedFloat32Array = []


func _init() -> void:
	for i in 8:
		_sparkle_angles.append(randf() * TAU)


## Pop the teleport effect under `parent` at world position `at`,
## drawn in `style` (any GameConfig.TELEPORT_STYLES entry; an unknown
## name falls back to the ring) tinted with `team_color`, blooming
## open (ARRIVE) or collapsing (DEPART). The node animates and frees
## itself; nothing else needs to track it.
static func pop(parent: Node, at: Vector2, style: String, team_color: Color,
		arriving := true) -> TeleportFx:
	var fx := TeleportFx.new()
	fx.style = GameConfig._valid_teleport_style(style)
	fx.tint = team_color
	fx.mode = Mode.ARRIVE if arriving else Mode.DEPART
	parent.add_child(fx)
	fx.global_position = at
	fx.z_index = 60
	fx._animate(TIME)
	return fx


## Pop the effect for a FIGURE: the style and tint come from the
## figure's team — its `team_color` maps to the configured team and
## that team's chosen teleport style (the same color→team lookup the
## spoken-language system uses, issue #524). Figures without a team
## color teleport in the default style, classic cyan.
static func pop_for(parent: Node, figure: Node, at: Vector2,
		arriving := true) -> TeleportFx:
	var color = figure.get("team_color")
	var tint := FALLBACK_COLOR
	if color is Color:
		tint = color
	return pop(parent, at, GameConfig.team_teleport_style_for_color(tint),
			tint, arriving)


## Tween the progress to 1, then free. One linear tween — the easing
## of every drawn part happens inside _draw (CartoonBlast pattern).
func _animate(duration: float) -> void:
	var tween := create_tween()
	tween.tween_property(self, "progress", 1.0, duration)
	tween.tween_callback(queue_free)


func _draw() -> void:
	match style:
		"beam":
			_draw_beam()
		"vortex":
			_draw_vortex()
		"burst":
			_draw_burst()
		_:
			_draw_ring()


## How "open" the effect is at this moment: ARRIVE blooms out
## (eased 0→1), DEPART swallows in (eased 1→0) — the same drawing
## code plays both directions through this one value.
func _open() -> float:
	var eased := 1.0 - pow(1.0 - progress, 3.0)
	return eased if mode == Mode.ARRIVE else 1.0 - eased


func _alpha() -> float:
	return pow(1.0 - progress, 1.2)


## RING (the default): two concentric rings expanding from (or
## collapsing into) the spot — bold dark rim, team-color body, white
## core — with a spark center and sparkle dots flying with the rings.
func _draw_ring() -> void:
	var open := _open()
	var alpha := _alpha()
	var r := size * (0.16 + 0.68 * open)
	# The rings: a fat outlined ring reads even over busy terrain.
	draw_circle(Vector2.ZERO, r, Color(OUTLINE, alpha))
	draw_circle(Vector2.ZERO, maxf(r - 4.0, 1.0), Color(tint, alpha))
	var core := maxf(r - 10.0, 0.0)
	if core > 0.5:
		draw_circle(Vector2.ZERO, core, Color(CORE, 0.55 * alpha))
	# A bright spark stays in the middle for the whole beat.
	draw_circle(Vector2.ZERO, size * 0.06, Color(CORE, alpha))
	# Sparkles ride the ring's edge, fading with it.
	for ang in _sparkle_angles:
		var dir := Vector2(cos(ang), sin(ang))
		var dist := r + size * 0.16
		var c := dir * dist
		draw_circle(c, size * 0.05, Color(OUTLINE, alpha))
		draw_circle(c, size * 0.028, Color(CORE, alpha))


## BEAM: a vertical column of light the figure rides — team-color
## shaft with a white-hot core, thinning as it burns out, with glint
## ticks beside it. ARRIVE stands the beam up where the figure lands;
## DEPART sucks it thin where the figure left.
func _draw_beam() -> void:
	var open := _open()
	var alpha := _alpha()
	var half_h := size * (0.75 + 0.45 * open)
	var w := size * (0.34 + 0.14 * open) * (1.0 - 0.7 * progress)
	w = maxf(w, 2.0)
	# The shaft: outline behind, tint body, white core — capped with
	# circles so the column reads as a rounded beam, not a bar.
	draw_rect(Rect2(-w * 0.5 - 3.0, -half_h, w + 6.0, half_h * 2.0),
			Color(OUTLINE, alpha))
	draw_circle(Vector2(0, -half_h), w * 0.5 + 3.0, Color(OUTLINE, alpha))
	draw_circle(Vector2(0, half_h), w * 0.5 + 3.0, Color(OUTLINE, alpha))
	draw_rect(Rect2(-w * 0.5, -half_h, w, half_h * 2.0), Color(tint, alpha))
	draw_circle(Vector2(0, -half_h), w * 0.5, Color(tint, alpha))
	draw_circle(Vector2(0, half_h), w * 0.5, Color(tint, alpha))
	draw_rect(Rect2(-w * 0.16, -half_h * 0.92, w * 0.32, half_h * 1.84),
			Color(CORE, alpha))
	draw_circle(Vector2(0, -half_h * 0.92), w * 0.16, Color(CORE, alpha))
	draw_circle(Vector2(0, half_h * 0.92), w * 0.16, Color(CORE, alpha))
	# Glint ticks beside the beam, sliding outward as it burns.
	var spread := size * (0.45 + 0.35 * open)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var tick_x := side * (w * 0.5 + 4.0 + size * 0.10)
		var tick_y := (spread - size * 0.4) * (1.0 - 2.0 * i)
		draw_line(Vector2(tick_x, tick_y - size * 0.10),
				Vector2(tick_x + side * size * 0.08, tick_y),
				Color(CORE, alpha), 3.0)
		draw_line(Vector2(tick_x, tick_y + size * 0.10),
				Vector2(tick_x - side * size * 0.08, tick_y),
				Color(CORE, alpha), 3.0)


## VORTEX: three spiral arms sweeping around the spot — one spin
## direction on arrival, the reverse on departure — around a
## team-color eye with a white pupil.
func _draw_vortex() -> void:
	var open := _open()
	var alpha := _alpha()
	var reach := size * (0.22 + 0.72 * open)
	# The spin: the arms wind forward as the effect blooms open and
	# unwind as it swallows in.
	var spin := progress * (5.0 if mode == Mode.ARRIVE else -5.0)
	# The eye: dark rim, team-color iris, white pupil.
	draw_circle(Vector2.ZERO, size * 0.16, Color(OUTLINE, alpha))
	draw_circle(Vector2.ZERO, size * 0.12, Color(tint, alpha))
	draw_circle(Vector2.ZERO, size * 0.05, Color(CORE, alpha))
	# Three arms: arcs at three radii, each offset by a third of a
	# turn, thick enough to read as a single swirl at a glance.
	for arm in 3:
		var arm_offset := TAU * arm / 3.0
		for ring_i in 3:
			var frac := (ring_i + 1) / 3.0
			var r := reach * frac
			var start := arm_offset + spin * frac
			draw_arc(Vector2.ZERO, r, start, start + 2.1, 24,
					Color(OUTLINE, alpha), 7.0, true)
			draw_arc(Vector2.ZERO, maxf(r - 2.5, 0.5), start,
					start + 2.1, 24, Color(tint, alpha), 4.0, true)


## BURST: a sharp comic "poof" star — bold dark outline, team-color
## body, white inner star — with sparkle dots at the spike tips. The
## hit star's big cousin (CartoonBlast, #718), for teams that teleport
## with a bang.
func _draw_burst() -> void:
	var open := _open()
	var alpha := _alpha()
	var reach := size * (0.2 + 0.75 * open)
	_draw_starburst(reach, Color(OUTLINE, alpha))
	_draw_starburst(reach * 0.80, Color(tint, alpha))
	_draw_starburst(reach * 0.52, Color(CORE, 0.85 * alpha))
	# Sparkles at the tip radius, riding the star as it blooms or
	# collapses.
	for ang in _sparkle_angles:
		var c := Vector2(cos(ang), sin(ang)) * reach
		draw_circle(c, size * 0.045, Color(OUTLINE, alpha))
		draw_circle(c, size * 0.025, Color(CORE, alpha))


## One jagged 8-spike starburst (long spike, deep notch, repeated) —
## the sharp comic silhouette, rotated by the node's own rotation so
## two bursts never stamp identically.
func _draw_starburst(reach: float, color: Color) -> void:
	var points := PackedVector2Array()
	var spikes := 8
	for i in spikes:
		var a := TAU * i / spikes + rotation
		points.append(Vector2(cos(a), sin(a)) * reach)
		var b := TAU * (i + 0.5) / spikes + rotation
		points.append(Vector2(cos(b), sin(b)) * reach * 0.36)
	draw_colored_polygon(points, color)
