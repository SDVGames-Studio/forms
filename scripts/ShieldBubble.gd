class_name ShieldBubble
extends Node2D
## Issue #769: the Shield tool's VISUALIZATION — the energy shield
## that wraps a shielded figure. The old issue-#170 bubble was a flat
## translucent ColorRect; the first #769 pass replaced it with a
## cartoon energy dome. Owner rework (2026-12-04): "shield should be
## the same shape as the character" — the shield is now the figure's
## OWN silhouette (the team_shape: square, circle, triangle, star,
## ellipse), scaled up around the body, drawn entirely in code — no
## assets — in the same flat-fill cartoon language as TeleportFx
## (#768) and CartoonBlast (#718): a bold dark rim, a team-tinted
## field, a white gloss arc and sparkles riding inside the silhouette.
## Owner rework 2 (2026-12-05): "the shield should fit the character's
## shape and have the same orientation. Shield's orientation should
## be connected to the character's orientation" — the shield now
## MIRRORS the body visual's rotation every frame (FigurePose's
## gravity-aligned base plus the animator's walk tilt — the exact
## orientation the rendered body has), so a figure leaning on a slope
## or walking the rim of a radial arena wears a shield leaning WITH
## it, never a world-aligned silhouette crossing the body.
## The shield BREATHES while it stands, so an active shield reads at
## a glance even from across the level.
##
## The shield follows the figure for free: it is parented to the
## Character (whose origin is the body center) and needs no
## positioning — and its rotation tracks the character's own body
## visual (see the 2026-12-05 rework above). When the shield ends, the
## visualization answers with the moment itself:
##
##   BLOCK — the blocked attack (#255: the shield absorbs ONE hit)
##     pops the shield: it swells, scatters team-tinted flecks and
##     fades (pop_break);
##   CLEAR — the quiet clear at the team's fresh turn just sinks the
##     shield away (dismiss).
##
## Purely visual: nothing in the game reads this node (Character keeps
## owning the `shielded` flag), it is a Node2D so it can never eat a
## click, and it frees itself when an end animation finishes.

enum State { HOLD, BREAK, FADE }

## The shared dark cartoon outline of the weapon/character art (the
## same value as TeleportFx, so every effect rims identically).
const OUTLINE := Color(0.13, 0.10, 0.08, 1.0)
## Tint for a figure that carries no team color (should not happen in
## play — every Player/Npc owns one): the classic shield blue the
## tool's inventory glyph has always worn.
const FALLBACK_COLOR := Color(0.25, 0.4, 0.95, 1.0)
## The white gloss of the shield (TeleportFx's white-hot core).
const CORE := Color(1.0, 0.97, 0.86, 1.0)

## Envelope half-size in px — the silhouette is drawn in the box the
## 64 px figure body occupies (CharacterStats.BODY_SIZE), grown by
## this margin so the rim clears the held weapon's idle pose and the
## health bar's strip exactly like the dome it replaces (the same
## value the dome's radius had).
const RADIUS := 40.0
## One breathing cycle of the standing shield (seconds).
const PULSE_TIME := 1.6
## How long the BLOCK pop plays (seconds).
const BREAK_TIME := 0.5
## How long the quiet end-of-turn fade plays (seconds).
const FADE_TIME := 0.3

## Issue #769 rework: the figure silhouettes the shield can copy —
## the team_shape names, with the same polygon proportions as
## ModularCharacterVisual's bodies. Ellipse renders as a circle on the
## square 64 px body control (ModularCharacterVisual scales an ellipse
## by its control's aspect), so the shield draws it as a circle too —
## always the character's OWN look.
const SHAPES := ["square", "circle", "triangle", "star", "ellipse"]

## How deep the decorations (gloss arc, sparkles) sit inside each
## silhouette — the largest circle that fits every shape as a
## fraction of the envelope, so the shine never spills past the rim.
const INSCRIBE := {
	"square": 0.86, "circle": 0.9, "ellipse": 0.9,
	"triangle": 0.5, "star": 0.38,
}

## The team color the shield is tinted with.
var tint := FALLBACK_COLOR

## Issue #769 rework (owner 2026-12-04): the silhouette the shield
## copies — the figure's team_shape, so a triangle figure wears a
## triangular shield, a square a square one and so on. Default circle
## (the dome the first pass drew) for figures that carry no
## team_shape; every real figure owns one.
var shape := "circle"

## Which phase the shield is in: breathing (HOLD), popping on a
## blocked hit (BREAK) or sinking away quietly (FADE).
var state: int = State.HOLD

## Seconds since the shield was raised — drives the breathing in HOLD
## and the progress of the end animations.
var _clock := 0.0

## Sparkle angles on the inner ring — evenly spread with jitter so
## two shields side by side never look photocopied.
var _sparkle_angles: PackedFloat32Array = []

## Fleck flight angles for the BREAK pop (mirrors TeleportFx's
## sparkle angles).
var _fleck_angles: PackedFloat32Array = []

## Issue #769 rework 2 (owner 2026-12-05): the figure's body visual —
## the node whose rotation IS the figure's rendered orientation
## (FigurePose writes the gravity-aligned base, CharacterAnimator adds
## the walk tilt on top). Resolved the way Player._attach_animator
## picks it (the first VISIBLE body-child Control, FigurePose's own
## body rule) and re-resolved while the shield stands: a team-shape
## change swaps the visual node. No body visual (a bare test figure)
## means no tilt — the shield keeps the world frame.
var _body_visual: Control


func _init() -> void:
	for i in 5:
		_sparkle_angles.append(TAU * i / 5.0 + randf() * 0.6)
	for i in 8:
		_fleck_angles.append(TAU * i / 8.0 + randf() * 0.4)


## Wrap `figure` in the shield: parented to it (follows every move
## and gravity-frame tumble for free), tinted with its team color and
## SHAPED like its own body silhouette (the team_shape), breathing
## until popped or dismissed. Nothing else tracks it.
static func raise(figure: Node2D) -> ShieldBubble:
	var bubble := ShieldBubble.new()
	bubble.name = "Shield"
	var color = figure.get("team_color")
	if color is Color:
		bubble.tint = color
	var figure_shape = figure.get("team_shape")
	if figure_shape is String and SHAPES.has(figure_shape):
		bubble.shape = figure_shape
	figure.add_child(bubble)
	# Issue #769 rework 2: latch the body visual whose rotation the
	# shield mirrors (re-resolved per frame while the shield stands).
	bubble._resolve_body_visual()
	return bubble


## The blocked hit: swell, scatter flecks, fade — then free.
func pop_break() -> void:
	state = State.BREAK
	_clock = 0.0


## The quiet clear (the team's fresh turn): sink the shield, free.
func dismiss() -> void:
	state = State.FADE
	_clock = 0.0


func _process(delta: float) -> void:
	_track_body_orientation()
	_clock += delta
	if state != State.HOLD:
		var duration := BREAK_TIME if state == State.BREAK else FADE_TIME
		if _clock >= duration:
			queue_free()
			return
	queue_redraw()


## Issue #769 rework 2 (owner 2026-12-05): mirror the body visual's
## rotation — the character's own orientation (the gravity-aligned
## base FigurePose writes every physics frame plus the animator's walk
## tilt), so the shield silhouette FITS the character's shape in the
## character's stance. Re-resolves the visual when it goes away or
## hides (a team-shape change swaps the node); the end animations
## track too — the burst inherits the figure's stance.
func _track_body_orientation() -> void:
	if _body_visual == null or not is_instance_valid(_body_visual) \
				or not _body_visual.visible:
		_resolve_body_visual()
	if _body_visual != null:
		rotation = _body_visual.rotation


## Find the figure's live body visual: the first VISIBLE Control child
## that FigurePose counts as a body child (the modular character, or
## the authored square ColorRect before it is swapped out) — the same
## rule the animator is pointed at, so shield and body never disagree
## about which node is "the figure".
func _resolve_body_visual() -> void:
	_body_visual = null
	var figure := get_parent()
	if figure == null:
		return
	for child in figure.get_children():
		var ctrl := child as Control
		if ctrl != null and ctrl.visible and FigurePose.is_body_child(ctrl):
			_body_visual = ctrl
			return


func _draw() -> void:
	match state:
		State.BREAK:
			_draw_break()
		State.FADE:
			_draw_fade()
		_:
			_draw_hold()


## End-animation progress 0→1 (0 while HOLD).
func _progress() -> float:
	if state == State.HOLD:
		return 0.0
	return minf(_clock / (BREAK_TIME if state == State.BREAK else FADE_TIME),
			1.0)


## The closed silhouette polygon at envelope `r`, centered on the
## figure — the same proportions as ModularCharacterVisual's bodies,
## so the shield reads as the character grown a size bigger. Circle
## (and ellipse, which renders as a circle on the square body control)
## returns an EMPTY array: those are drawn as circles, not polygons.
func _silhouette(r: float) -> PackedVector2Array:
	match shape:
		"triangle":
			return PackedVector2Array([
				Vector2(0.0, -0.88 * r), Vector2(0.92 * r, 0.88 * r),
				Vector2(-0.92 * r, 0.88 * r)])
		"star":
			var points := PackedVector2Array()
			for i in 10:
				var angle := -PI / 2.0 + TAU * i / 10.0
				var radius: float = r if i % 2 == 0 else 0.45 * r
				points.append(Vector2(cos(angle), sin(angle)) * radius)
			return points
		"square":
			return PackedVector2Array([
				Vector2(-r, -r), Vector2(r, -r),
				Vector2(r, r), Vector2(-r, r)])
		_:
			return PackedVector2Array()


## The filled team-tinted field of the shield at envelope `r`.
func _field(r: float, color: Color) -> void:
	var points := _silhouette(r)
	if points.is_empty():
		draw_circle(Vector2.ZERO, r, color)
	else:
		draw_colored_polygon(points, color)


## The stroked cartoon rim of the shield at envelope `r` — a polyline
## around the polygon silhouettes, an arc for the round ones.
func _rim(r: float, color: Color, width: float) -> void:
	var points := _silhouette(r)
	if points.is_empty():
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, color, width, true)
	else:
		points.append(points[0])
		draw_polyline(points, color, width, true)


## Where the gloss arc and the sparkles ride — inside the largest
## circle that fits the silhouette, so they never spill past the rim
## of a pointed shape (the circle keeps the dome's old r - 10 spot).
func _decor_radius(r: float) -> float:
	return maxf(float(INSCRIBE.get(shape, 0.8)) * r - 6.0, 4.0)


## HOLD: the breathing shield — a barely-there team-tinted field so
## the figure under it stays readable, a fat outlined rim, a stronger
## tinted inner line, the white gloss arc and sparkles orbiting
## inside the silhouette.
func _draw_hold() -> void:
	var pulse: float = 0.5 + 0.5 * sin(_clock * TAU / PULSE_TIME)
	var r: float = RADIUS * (1.0 + 0.035 * pulse)
	_field(r, Color(tint, 0.10 + 0.07 * pulse))
	_rim(r, Color(OUTLINE, 0.85), 4.0)
	_rim(r - 5.0, Color(tint, 0.55 + 0.25 * pulse), 3.0)
	# The gloss: a short white arc on the upper-left, like a shine.
	var inner: float = _decor_radius(r)
	draw_arc(Vector2.ZERO, inner, PI * 1.02, PI * 1.42, 12,
			Color(CORE, 0.75), 3.0, true)
	# Sparkles ride the inner ring, slowly orbiting.
	var spin: float = _clock * (TAU / 9.0)
	for ang in _sparkle_angles:
		var a: float = ang + spin
		var c := Vector2(cos(a), sin(a)) * inner
		draw_circle(c, 2.2, Color(CORE, 0.65))


## BREAK: the shield swells and bursts — the field burns off, the rim
## races outward and thins, team-tinted flecks scatter with it.
func _draw_break() -> void:
	var progress := _progress()
	var open: float = 1.0 - pow(1.0 - progress, 3.0)
	var alpha: float = pow(1.0 - progress, 1.2)
	var r: float = RADIUS * (1.0 + 0.45 * open)
	_field(r * (1.0 - 0.25 * open), Color(tint, 0.14 * alpha))
	_rim(r, Color(OUTLINE, 0.85 * alpha), maxf(4.0 - 3.0 * open, 1.0))
	_rim(r - 4.0, Color(tint, 0.6 * alpha), maxf(3.0 - 2.2 * open, 1.0))
	for ang in _fleck_angles:
		var dir := Vector2(cos(ang), sin(ang))
		var dist: float = RADIUS * (0.55 + 0.75 * open)
		var c := dir * dist
		var sz: float = maxf(5.0 * (1.0 - open), 0.5)
		draw_circle(c, sz, Color(OUTLINE, alpha))
		draw_circle(c, sz * 0.55, Color(tint, alpha))


## FADE: the quiet clear — the shield just sinks away.
func _draw_fade() -> void:
	var progress := _progress()
	var alpha: float = pow(1.0 - progress, 1.3)
	var r: float = RADIUS * (1.0 - 0.12 * progress)
	_field(r, Color(tint, 0.12 * alpha))
	_rim(r, Color(OUTLINE, 0.85 * alpha), 4.0)
	_rim(r - 5.0, Color(tint, 0.6 * alpha), 3.0)
	draw_arc(Vector2.ZERO, _decor_radius(r), PI * 1.02, PI * 1.42, 12,
			Color(CORE, 0.7 * alpha), 3.0, true)
