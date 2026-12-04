extends Node
## Issue #170: TOOLS — inventory items that are not weapons: they do not
## deal damage but perform other tasks. Three tools exist, each usable
## ONCE PER TURN (per character):
##  1 Switch   — hand control to another team member. Issue #306
##     rework: the tool must be CHOSEN first (slot/key 5 ARMS it) —
##     only then do the N/P keys change the character, and the use is
##     spent when the change is COMMITTED by an action: another switch,
##     a move, an aim or a shot (the free #215 N/P shortcut is gone).
##  2 Teleport — the next left click in the level moves the member there
##  3 Shield   — the member blocks ONE attack (the block consumes the
##     shield, issue #255) until its next turn begins
##  4 Rock     — issue #227: lob a rock like a grenade; instead of
##     exploding it crumbles into destructible ground around where it
##     rests, clearing every figure and never covering indestructible
##     ground. Issue #234 rework: activating the tool no longer throws
##     instantly — the character TAKES THE ROCK IN HAND (held visual,
##     Weapon.gd) and throws it with the grenade's full aiming mechanics
##     (view aiming + hold-F charge); the quota is spent only when the
##     rock actually leaves the hand (rock_thrown).
##  5 Talk     — issue #690: choosing mechanics, first action — an
##     ENDLESS tool: no per-turn quota, no team budget, never locks the
##     weapons. Arming it (slot/key) makes the next left click (or tap)
##     on another figure start a two-line dialogue with it
##     (CharacterLines.exchange): the active figure tells a random
##     phrase, the chosen one (teammate OR enemy) responds.
##
## Issue #179: tools and weapons share ONE HUD panel — the slots are
## rendered by the WeaponInventory autoload (weapons in keys 1-4, tools
## in keys 5-8). This autoload keeps only the tool LOGIC and STATE:
## once-per-turn quota, teleport arming, shield application. Reset once
## per player turn by TurnController.

const TOOL_SWITCH := 0
const TOOL_TELEPORT := 1
const TOOL_SHIELD := 2
const TOOL_ROCK := 3
const TOOL_TALK := 4
const TOOLS := ["Switch", "Teleport", "Shield", "Rock", "Talk"]

## Issue #690: true for the tools whose uses are ENDLESS — the Talk
## tool has no quota and no team budget (free banter).
func tool_is_endless(tool: int) -> bool:
	return tool == TOOL_TALK

## Issue #690: reach of the Talk tool's figure pick — the click (or
## tap) may miss a figure's origin by up to one character width and
## still pick it (mirrors _character_width's 48 px figure default).
const TALK_PICK_RADIUS := 48.0
## Issue #690: the figure layers the Talk pick queries — Player figures
## sit on layer value 8, Npc figures on 2 (mask 2|8 = 10).
const TALK_FIGURE_MASK := 10
## Issue #690 rework 4 (owner 2026-11-27): the Talk pick's hover rule
## is the figure's own COLLISION SHAPE — a physics POINT query, not a
## drawn-rectangle guess. The query hits whatever the game's capsule
## really occupies (rotated with the gravity frame by FigurePose), so
## the hand lights up exactly where a shape is, never near it.

## Issue #475 (godot-sound-work skill): the teleport hop sound —
## preloaded once, never loaded per teleport at runtime.
const TELEPORT_SOUND := preload("res://assets/audio/tools/teleport.wav")

## Tool armed for the next click (teleport) or for the N/P character
## change (switch, issue #306); the rock waits for the charged throw.
var armed_tool := -1

## Issue #475: teleport SFX player on the SFX bus. This autoload owns
## it — one player per sound category; teleports are sparse, so a
## single global player never overlaps itself.
var _teleport_player: AudioStreamPlayer

var _used: Dictionary = {}

## Issue #690 rework (owner 2026-11-24): the Talk pick's VISUAL HINT —
## while the Talk tool is armed, a cursor on a figure's collision
## shape (rework 4, owner 2026-11-27: a physics point query against the
## game's own body capsule) shows a POINTING HAND and outlines that
## figure's body in YELLOW (ModularCharacterVisual's talk_hover ring —
## "if there is a yellow outline the click will select the
## character"). Set only by mouse motion below and dropped by
## _process the moment the tool disarms on ANY path (toggle, click,
## turn reset, weapon fire).
var _talk_cursor_hint := false

## Issue #690 rework 4: the figure currently wearing the yellow hover
## outline — the flag and the ring move together, so the ring is
## cleared from the figure that lost the hover before the next one
## gets it.
var _talk_hint_figure: Node = null

func _ready() -> void:
	# Issue #475: build the teleport player once — the autoload persists
	# for the whole session, so the player does too.
	_teleport_player = AudioStreamPlayer.new()
	_teleport_player.stream = TELEPORT_SOUND
	_teleport_player.bus = "SFX"
	add_child(_teleport_player)


## Issue #475 (godot-sound-work skill): play the teleport hop. Public —
## Npc's teleport-away shortcut (issue #221) calls the same sound so
## every teleport in the game is audible. Random pitch 0.95–1.05:
## repeated hops in a row must not sound like a metronome.
func play_teleport_sound() -> void:
	if _teleport_player == null:
		return
	_teleport_player.pitch_scale = randf_range(0.95, 1.05)
	_teleport_player.play()

## Issue #306: one character change made with the armed Switch tool that
## has not been PAID yet — the use is spent by the first subsequent
## action (another switch, a move, an aim or a shot). _pending_from is
## the member that handed control away: IT spent its turn-action on the
## switch, so it pays the use and loses its own weapon right (#207) —
## the newly controlled member may still act.
var _pending_switch := false
var _pending_from: Node = null


## TurnController, start of a fresh player turn: full tool quota back.
func reset_turn() -> void:
	_used.clear()
	armed_tool = -1
	_pending_switch = false
	_pending_from = null
	refresh_slots()


func _can_use(character: Node, tool: int) -> bool:
	if character == null or _used.get(character, []).has(tool):
		return false
	# Issue #690: the Talk tool is ENDLESS — no team budget to spend.
	if tool_is_endless(tool):
		return true
	# Issue #305: the TEAM's budget for this tool must have a use left.
	return WeaponInventory.can_spend_tool(TurnController.team_id_of(character), tool)


func _mark_used(character: Node, tool: int) -> void:
	if not _used.has(character):
		_used[character] = []
	_used[character].append(tool)
	# Issue #305: every successful tool use (switch, teleport, shield,
	# thrown rock) also spends one use of the TEAM's tool budget.
	WeaponInventory.spend_tool(TurnController.team_id_of(character), tool)


func is_switch_locked_by_move() -> bool:
	return TurnController.is_switch_locked()


## Issue #207: true when this character already spent a tool this turn —
## it may not fire a weapon either (tool OR weapon per character per
## turn, never both).
func has_used_tool(character: Node) -> bool:
	return character != null and not _used.get(character, []).is_empty()


## Use a tool with the currently controlled member. Returns true on success.
## Issue #306: TOOL_SWITCH no longer switches at once — it ARMS the
## tool (toggle); the character change happens with the N/P keys while
## armed and is paid when the change is committed (see _switch_member).
func use_tool(tool: int, direction := 1) -> bool:
	if not _is_in_level():
		return false
	if not TurnController.is_player_team(TurnController.active_team) or _switching_or_over():
		refresh_slots()
		return false
	var member: Node = TurnController.active_member
	if member == null or not is_instance_valid(member):
		return false
	# Issue #207: this character already FIRED this turn — its tools are
	# locked for the rest of the turn (tool or weapon, never both). The
	# Talk tool is ENDLESS banter (issue #690) — never locked.
	if tool != TOOL_TALK and WeaponInventory.is_locked_for(member):
		refresh_slots()
		return false
	if not _can_use(member, tool):
		refresh_slots()
		return false
	var done := false
	match tool:
		TOOL_SWITCH:
			# Issue #306: choosing the Switch tool ARMS it, like the teleport
			# or the rock — the change itself happens with the N/P keys while
			# armed, and the use is spent only when the change is committed
			# (another switch, a move, an aim or a shot).
			armed_tool = TOOL_SWITCH if armed_tool != TOOL_SWITCH else -1
			done = true
		TOOL_TELEPORT:
			# Arm the teleport: the next left click picks the destination.
			armed_tool = TOOL_TELEPORT if armed_tool != TOOL_TELEPORT else -1
			done = true
		TOOL_SHIELD:
			if member.has_method("set_shielded"):
				member.set_shielded(true)
				done = true
		TOOL_ROCK:
			# Issue #234: the rock is TAKEN IN HAND, not thrown instantly —
			# arm it like the teleport; the member aims (view keys) and
			# throws with the grenade's charged F mechanic (Weapon.gd).
			# The quota is spent in rock_thrown, when the rock leaves the
			# hand. Pressing the slot/key again puts the rock back.
			armed_tool = TOOL_ROCK if armed_tool != TOOL_ROCK else -1
			done = true
		TOOL_TALK:
			# Issue #690: arm the Talk tool like the teleport — the next
			# left click (or tap) on another figure starts the two-line
			# dialogue. Endless: nothing is ever spent (see _can_use and
			# the use branch below).
			armed_tool = TOOL_TALK if armed_tool != TOOL_TALK else -1
			done = true
	if done and tool != TOOL_TELEPORT and tool != TOOL_ROCK \
			and tool != TOOL_SWITCH and tool != TOOL_TALK:
		_mark_used(member, tool)
		armed_tool = -1
	refresh_slots()
	return done


## Issue #234: called by Weapon once an armed rock was actually thrown —
## spends the thrower's rock quota and clears the armed state.
func rock_thrown(character: Node) -> void:
	if character != null:
		_mark_used(character, TOOL_ROCK)
	if armed_tool == TOOL_ROCK:
		armed_tool = -1
	refresh_slots()


## Issue #306: change the character with the armed Switch tool — the
## N/P handler below routes here. The guards mirror the old instant
## switch (#170/#215): only on the player turn, never after a move/aim
## action (#104), never after this member fired (#207), once per
## character per turn, within the team budget (#305).
func _switch_member(direction: int) -> void:
	if not _is_in_level():
		return
	if not TurnController.is_player_team(TurnController.active_team) \
			or _switching_or_over():
		refresh_slots()
		return
	if TurnController.is_switch_locked():
		refresh_slots()
		return
	var member: Node = TurnController.active_member
	if member == null or not is_instance_valid(member):
		return
	if WeaponInventory.is_locked_for(member) \
			or not _can_use(member, TOOL_SWITCH):
		refresh_slots()
		return
	# Issue #306: a previous character change is committed by THIS
	# switch — its use is paid before the new change becomes pending
	# (the armed tool stays on for the change that follows).
	if _pending_switch:
		_commit_pending(true)
	# Issue #234: control moves to another member — an armed rock goes
	# back (quota unspent, nobody holds it anymore).
	if armed_tool == TOOL_ROCK:
		armed_tool = -1
	if direction < 0:
		TeamController.switch_prev()
	else:
		TeamController.switch_next()
	_pending_switch = true
	_pending_from = member
	refresh_slots()


## Issue #306: pay for one committed character change. keep_armed is
## true only inside the switch chain, where the next change follows at
## once and the tool must stay armed.
func _commit_pending(keep_armed := false) -> void:
	if not _pending_switch:
		return
	_pending_switch = false
	var from: Node = _pending_from
	_pending_from = null
	if not keep_armed and armed_tool == TOOL_SWITCH:
		armed_tool = -1
	if from != null and is_instance_valid(from):
		_mark_used(from, TOOL_SWITCH)


## Issue #306: the player acted — moved, aimed or shot — so a pending
## character change from the armed Switch tool is committed now and its
## use is spent ("if the player has changed the character then switch
## tool is decreased by one"). Called by TurnController.
func commit_switch() -> void:
	_commit_pending()
	refresh_slots()


func _switching_or_over() -> bool:
	return TurnController.game_over or TurnController.get("_switching") == true


func _is_in_level() -> bool:
	return get_tree().get_first_node_in_group("level") != null


## Issue #179: let the WeaponInventory panel ask whether tool use is
## currently possible (used to gray out the shared tool slots).
func can_use_now(tool: int) -> bool:
	if not _is_in_level():
		return false
	if not TurnController.is_player_team(TurnController.active_team) or _switching_or_over():
		return false
	var member: Node = TurnController.active_member
	if member == null or not is_instance_valid(member):
		return false
	# Issue #207: a character that fired this turn cannot use tools.
	# The Talk tool is ENDLESS banter (issue #690) — never locked.
	if tool != TOOL_TALK and WeaponInventory.is_locked_for(member):
		return false
	return _can_use(member, tool)


func _process(_delta: float) -> void:
	# Issue #690 rework: the pointing hand and the yellow outline exist
	# only while the Talk pick is armed. Every disarm path clears
	# armed_tool, so a single guard here restores the plain arrow and
	# drops the outline without touching any of them — and it is a
	# no-op (one comparison) whenever the hint is not showing.
	# Rework 4: a hovered figure DYING mid-hover frees its visual — drop
	# the stale reference and the hand with it (the next motion re-picks).
	if _talk_hint_figure != null and not is_instance_valid(_talk_hint_figure):
		_talk_hint_figure = null
		_talk_cursor_hint = false
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	if (_talk_cursor_hint or _talk_hint_figure != null) \
				and armed_tool != TOOL_TALK:
		_talk_cursor_hint = false
		_set_talk_hint_figure(null)
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)


## Issue #690 rework 4 (owner 2026-11-27): set the Talk hover hint from
## a MOUSE position in the world — the owner's prescribed test: the
## figure whose COLLISION SHAPE contains the cursor (a physics POINT
## query, so gravity-rotated and scaled figures follow their real
## occupied space) gets BOTH the pointing hand and the yellow outline
## ring on its body. Over everything else: the plain arrow, no ring.
## The CLICK keeps its friendly TALK_PICK_RADIUS tolerance for taps,
## but tries this same shape pick first — an outline that is showing
## always selects its figure.
func _update_talk_cursor_hint(world: Vector2) -> void:
	var talker: Node = TurnController.active_member
	var hovered: Node = null
	if talker != null and is_instance_valid(talker) and talker is Node2D:
		hovered = _figure_at_point(world, talker as Node2D)
	_set_talk_hint_figure(hovered)
	_talk_cursor_hint = hovered != null
	Input.set_default_cursor_shape(
			Input.CURSOR_POINTING_HAND if _talk_cursor_hint
			else Input.CURSOR_ARROW)


## Issue #690 rework 4: move the yellow hover ring between figures —
## the ring is cleared from the figure that lost the hover (cursor
## moved to another figure, to empty ground, or the pick disarmed)
## before the new pick gets it; the same figure keeps its ring.
func _set_talk_hint_figure(figure: Node) -> void:
	if _talk_hint_figure == figure:
		return
	if _talk_hint_figure != null and is_instance_valid(_talk_hint_figure):
		_set_figure_hover_outline(_talk_hint_figure, false)
	_talk_hint_figure = figure
	if _talk_hint_figure != null:
		_set_figure_hover_outline(_talk_hint_figure, true)


## Issue #690 rework 4: flip the talk_hover flag on a figure's body
## visual (ModularCharacterVisual draws the yellow ring). Duck-typed:
## only the modular body visual carries the property, so figures
## without it simply skip the ring — the cursor hint still works.
func _set_figure_hover_outline(figure: Node, on: bool) -> void:
	for child in figure.get_children():
		if child is Control and "talk_hover" in child:
			child.set("talk_hover", on)


func _unhandled_input(event: InputEvent) -> void:
	# Issue #306 rework: the N/P keys change the character only while the
	# Switch tool is CHOSEN (armed via slot/key 5) — without the tool
	# the keys do nothing; with it, the guards and economy of
	# _switch_member apply.
	if event.is_action_pressed("switch_next") \
			or event.is_action_pressed("switch_prev"):
		get_viewport().set_input_as_handled()
		if armed_tool == TOOL_SWITCH:
			_switch_member(-1 if event.is_action_pressed("switch_prev") else 1)
		return
	for i in TOOLS.size():
		if event.is_action_pressed("tool_%d" % (i + 1)):
			get_viewport().set_input_as_handled()
			use_tool(i)
			return
	# Issue #690 rework (owner 2026-11-24): the hover hint — while the
	# Talk pick is armed, moving the cursor onto a figure's collision
	# shape turns the cursor into a POINTING HAND and outlines the body
	# in yellow (over anything else, the plain arrow, no ring).
	# Motion is NEVER consumed here: the camera pan drag, zoom and every
	# other motion consumer keep working while the pick is armed.
	if armed_tool == TOOL_TALK and event is InputEventMouseMotion:
		_update_talk_cursor_hint(
				get_viewport().get_canvas_transform().affine_inverse()
				* event.position)
	# Armed teleport: the next left click inside a level is the destination.
	if armed_tool == TOOL_TELEPORT and event is InputEventMouseButton \
			and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var member: Node = TurnController.active_member
		if member != null and is_instance_valid(member) and member is Node2D:
			# Issue #207: no teleporting away after firing — a character that
			# used its weapon this turn can't use a tool too. Disarm instead.
			if WeaponInventory.is_locked_for(member):
				armed_tool = -1
				refresh_slots()
				get_viewport().set_input_as_handled()
				return
			# Issue #305: the click re-checks the team's teleport budget.
			if not WeaponInventory.can_spend_tool(
					TurnController.team_id_of(member), TOOL_TELEPORT):
				armed_tool = -1
				refresh_slots()
				get_viewport().set_input_as_handled()
				return
			var world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * event.position
			# Issue #328: a destination buried in the ground never happens
			# blindly — the click is resolved against the solid terrain: a
			# point in the open is used as-is, a point NEAR open space (less
			# than two character widths) snaps there, anything deeper is
			# IGNORED (no move, no spent use; the tool stays armed so the
			# player can simply click somewhere else).
			var teleporter := member as Node2D
			var destination: Variant = _resolve_teleport_destination(teleporter, world)
			if destination == null:
				refresh_slots()
				get_viewport().set_input_as_handled()
				return
			# Issue #768: the hop's ORIGIN — the team's teleport FX (the
			# style picked per team in the team customization menu) plays
			# at BOTH ends of the jump.
			var departure := teleporter.global_position
			teleporter.global_position = destination
			member.velocity = Vector2.ZERO
			# Issue #518: a teleport is a DISCRETE jump, not a walk — the
			# destination must not inherit the old position's walking/aiming
			# frame (a figure leaving the bottom-right corner arc of Level4
			# kept a 180°-mirrored tangent under the floor: D walked LEFT).
			# Re-anchor the frame to the destination's gravity, screen-right.
			if member.has_method("reanchor_gravity_frame"):
				member.reanchor_gravity_frame()
			# Issue #768: the effect: a collapse into the spot the figure
			# leaves, a bloom open where it appears — TeleportFx resolves
			# the team's style and tint from the figure's team color.
			var fx_root: Node = teleporter.get_parent()
			if fx_root != null:
				TeleportFx.pop_for(fx_root, member, departure, false)
				TeleportFx.pop_for(fx_root, member,
						teleporter.global_position, true)
			play_teleport_sound()
			_mark_used(member, TOOL_TELEPORT)
			armed_tool = -1
			refresh_slots()
			get_viewport().set_input_as_handled()

	# Armed Talk tool: the next left click (or tap — the emulated mouse
	# press from a touch) on another FIGURE starts the two-line dialogue.
	# A click that hits no figure keeps the tool armed (try again), the
	# same tolerance as a buried teleport click (issue #328).
	if armed_tool == TOOL_TALK and event is InputEventMouseButton \
			and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var talker: Node = TurnController.active_member
		if talker != null and is_instance_valid(talker) and talker is Node2D:
			var talk_world: Vector2 = get_viewport().get_canvas_transform().affine_inverse() * event.position
			# Issue #690 rework 4 (owner 2026-11-27): the yellow outline is
			# a PROMISE — a click while the ring is showing selects that
			# figure. Try the exact collision-shape pick FIRST; only a
			# click that hits no shape at all falls back to the friendly
			# TALK_PICK_RADIUS tolerance (near-missed taps).
			var listener := _figure_at_point(talk_world, talker as Node2D)
			if listener == null:
				listener = _figure_at(talk_world, talker as Node2D)
			if listener != null:
				CharacterLines.exchange(talker, listener)
				armed_tool = -1
			refresh_slots()
			get_viewport().set_input_as_handled()
			return
		refresh_slots()
		get_viewport().set_input_as_handled()
		return


## Issue #179: ask the unified panel to redraw tool slot states.
func refresh_slots() -> void:
	if WeaponInventory != null and WeaponInventory.has_method("refresh_tools"):
		WeaponInventory.refresh_tools()


## Issue #328: resolve a clicked teleport destination against the solid
## terrain: the point itself when it is in the open, otherwise the NEAREST
## open spot within two character widths of the click ("near the open
## space then target should move there"), otherwise null — the click is
## buried too deep and the teleport is ignored.
func _resolve_teleport_destination(member: Node2D, target: Vector2) -> Variant:
	var space := member.get_world_2d().direct_space_state
	if _teleport_spot_free(space, target):
		return target
	# Ring search around the buried click: rings of 12 px out to two
	# character widths, samples spaced ~12 px apart on each ring — the
	# first free sample is the nearest open space to the clicked point.
	var max_snap := _character_width(member) * 2.0
	const RING_STEP := 12.0
	var ring := RING_STEP
	while ring <= max_snap:
		var samples := int(maxf(8.0, ceil(TAU * ring / RING_STEP)))
		for i in samples:
			var candidate := target \
					+ Vector2.from_angle(TAU * i / samples) * ring
			if _teleport_spot_free(space, candidate):
				return candidate
		ring += RING_STEP
	return null


## Issue #328: true when the point is clear of solid terrain (layer 1 =
## indestructible + destructible ground, IndestructibleGround.gd /
## DestructibleGround.gd). Characters are NOT probed — a teleport onto
## a figure is legal, the physics body slides out of the overlap (the
## same tolerance the NPC teleport uses, Npc.gd #221).
func _teleport_spot_free(space: PhysicsDirectSpaceState2D, point: Vector2) -> bool:
	var query := PhysicsPointQueryParameters2D.new()
	query.position = point
	query.collision_mask = 1
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return space.intersect_point(query, 1).is_empty()


## Issue #328: the character's body width — how far a click buried in
## the ground may slide to reach open space ("less than two character's
## widths"). Read from the body's own collision shape when it has one,
## else the standard figure capsule (radius 24, Level*.tscn) → 48 px.
func _character_width(member: Node2D) -> float:
	for child in member.get_children():
		var shape_node := child as CollisionShape2D
		if shape_node == null or shape_node.shape == null:
			continue
		var shape: Shape2D = shape_node.shape
		if shape is CapsuleShape2D:
			return (shape as CapsuleShape2D).radius * 2.0
		if shape is CircleShape2D:
			return (shape as CircleShape2D).radius * 2.0
		if shape is RectangleShape2D:
			return (shape as RectangleShape2D).size.x
	return 48.0


## Issue #690: the alive FIGURE nearest to the clicked point within
## TALK_PICK_RADIUS — the Talk tool's tolerant pick (a teammate OR an
## enemy, never the active member itself). A physics shape query over
## the figure layers finds the body under the cursor however tall the
## figure is; the hits are then filtered down to real, living figures
## of either team and the closest one to the click wins. Rework 4
## (owner 2026-11-27): this is now the CLICK's fallback for near-
## missed taps — the hover hint and the click's first try use the
## exact _figure_at_point collision-shape pick.
func _figure_at(world: Vector2, self_figure: Node2D) -> Node:
	return _nearest_figure(world, self_figure)


## Issue #690 rework 4 (owner 2026-11-27): the figure whose COLLISION
## SHAPE contains the point — the hover hint's pick and the click's
## first try. The owner's prescribed rule: "use a collision shape as a
## space where cursor should change" — a physics POINT query against
## the game's own body capsule, so the hit area is exactly what the
## figure physically occupies (a capsule rotated with the gravity
## frame by FigurePose rotates the hit area with it). Where this
## returns a figure, the yellow ring is showing and the click
## selects it.
func _figure_at_point(world: Vector2, self_figure: Node2D) -> Node:
	var space := self_figure.get_world_2d().direct_space_state
	var query := PhysicsPointQueryParameters2D.new()
	query.position = world
	query.collision_mask = TALK_FIGURE_MASK
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var best: Node = null
	var best_distance := INF
	for hit in space.intersect_point(query, 16):
		var figure: Node = hit.get("collider")
		if not _is_talk_pickable(figure, self_figure):
			continue
		var distance: float = world.distance_to(
				(figure as Node2D).global_position)
		if distance < best_distance:
			best_distance = distance
			best = figure
	return best


## Issue #690 rework 4: shared pick filter — a real, living figure of
## either team that is not the talker itself. The tolerant scan and
## the exact point pick accept exactly the same figures.
func _is_talk_pickable(figure: Node, self_figure: Node2D) -> bool:
	if figure == null or not is_instance_valid(figure) \
				or figure == self_figure or not figure is Node2D:
		return false
	if not (figure.is_in_group("player_team") \
				or figure.is_in_group("enemy_team")):
		return false
	var hp = figure.get("health")
	return hp is int and hp > 0


## Issue #690 rework 4: tolerant pick scan — any living figure the
## TALK_PICK_RADIUS circle touches; the closest one to the point wins.
func _nearest_figure(world: Vector2, self_figure: Node2D) -> Node:
	var space := self_figure.get_world_2d().direct_space_state
	var query := PhysicsShapeQueryParameters2D.new()
	var shape := CircleShape2D.new()
	shape.radius = TALK_PICK_RADIUS
	query.shape = shape
	query.transform = Transform2D(0.0, world)
	query.collision_mask = TALK_FIGURE_MASK
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var best: Node = null
	var best_distance := INF
	for hit in space.intersect_shape(query, 16):
		var figure: Node = hit.get("collider")
		if not _is_talk_pickable(figure, self_figure):
			continue
		var distance: float = world.distance_to(
				(figure as Node2D).global_position)
		if distance < best_distance:
			best_distance = distance
			best = figure
	return best
