class_name ProjectileBody
extends RigidBody2D
## Physics-driven explosive projectile (issue #114).
##
## Rockets and grenades are now REAL physical objects — rigid bodies with
## their own mass, inertia, gravity and (for the grenade) bounciness —
## instead of kinematically moved areas. The shotgun keeps its old logic
## (Projectile.gd, issue #49): its rework comes later.
##  ROCKET  — mass 1.0, level gravity (issue #245: the rocket has
##             weight and arcs under the level's gravity, keeping the
##             launch speed the character gave it), explodes on any contact
##  GRENADE — mass 0.6, LEVEL gravity (issue #216: terrain sources or the
##             center-line rule, exactly like the figures), bounces off
##             surfaces, explodes on fuse
##  ROCK    — issue #227: the Rock TOOL. Same mechanism as the grenade
##             (lobbed arc, level gravity, bounce) but it NEVER explodes:
##             on its fuse it crumbles into destructible ground in a disk
##             slightly larger than a grenade blast, keeping clear of every
##             character and never overlapping indestructible ground.
##  MINE    — issue #246: thrown like a grenade, but has NO fuse: it lies
##             dormant (even across turns — it leaves the "projectiles"
##             group once it comes to rest, so the turn handover never
##             waits for it) until some character steps within
##             MINE_TRIGGER (1.2 of the figure width — doubled in issue
##             #262). Then it arms, beeps/blinks for MINE_FUSE seconds
##             and explodes. Issue #312: the moment it arms, the mine is a
##             live turn effect again — it re-joins the "projectiles"
##             group, so the turn handover waits until it has exploded
##             before the next turn begins.
##  SAW     — issue #570: the circular saw. Thrown like a mine, but on
##             coming to rest it does not go dormant — the blade SPINS
##             in place for SAW_SPIN_TIME seconds, SUCKING IN every
##             figure within SAW_SUCK_RADIUS (a steady pull toward the
##             blade, either team, thrower included) and grinding the
##             ones it touches for SAW_CUT_DPS per second. Then it stops
##             and disappears. A settling watchdog forces the spin even
##             if the saw never rests (endless slide), so a turn can
##             never hang waiting for it.
## Visuals are plain rectangles built in code — no assets, EXCEPT the
## grenade and the mine since issue #719 (roadmap part 4a): both draw
## their cartoon sprite from the WeaponVisuals registry (in flight and
## at rest), a Sprite2D child of the visual rect that inherits the
## #717 launch stretch and tumble; everything else stays code-drawn.

enum Kind { ROCKET, GRENADE, ROCK, MINE, SAW }

const BOUNCE := {Kind.ROCKET: 0.0, Kind.GRENADE: 0.45, Kind.ROCK: 0.45,
	Kind.MINE: 0.2, Kind.SAW: 0.2}

## Issue #246: mine parameters. The proximity trigger is 1.2 of a
## character's width (the figure visual is 64 px, like the character
## bodies and ROCK_CHAR_CLEAR above) — doubled from the original 0.6 in issue #262;
## once triggered the mine counts MINE_FUSE
## seconds before it explodes. A mine is only "a projectile" while it
## flies: once it slows below MINE_REST_SPEED it is settled — a dormant
## hazard that stays until it explodes, across any number of turns.
const MINE_TRIGGER := 1.2 * 64.0  # issue #262: doubled from 0.6 * 64.0
const MINE_FUSE := 2.0
const MINE_REST_SPEED := 30.0
## Safety net: if a thrown mine never comes to rest (endless slide), it
## still leaves the "projectiles" group after this many seconds so the
## post-shot turn handover can never get stuck waiting for it.
const MINE_SETTLE_WATCHDOG := 4.0
## Issue #281: the mine is destructible — it has exactly ONE hit point,
## so any weapon that damages it destroys it. A damaged mine skips its
## fuse entirely and detonates the instant it is hit.
const MINE_HP := 1

## Issue #570: circular saw parameters. The suction reach is 2.5 figure
## widths (the 64 px figure visual); the pull is a steady velocity write
## toward the blade (the bat push recipe of issue #527 — an idle
## figure's physics clamp eats a one-shot tangential write, so the pull
## ticks every physics frame). Contact grinding sits at double the
## jackhammer's PUSH_DPS (#363): a full 3 s spin on the blade costs 60
## health, but the suction itself is the point — it drags nearby
## figures INTO the blade, so the danger zone is the whole suction
## radius, not just the touch. Figures are cut only while the blade
## spins, and accrued fractional damage is applied whole (the drill's
## streamed-tick pattern).
const SAW_SPIN_TIME := 3.0
const SAW_SUCK_RADIUS := 160.0
const SAW_SUCK_SPEED := 120.0
const SAW_CUT_RADIUS := 40.0
const SAW_CUT_DPS := 20.0
## The blade's visual spin rate (rad/s) — cosmetic only.
const SAW_SPIN_VISUAL := 14.0
## Issue #722 (part 4d): the grind feedback palette — steel sparks in
## the saw's own family (the same colors as the WeaponVisuals "flash"
## entry of the held style), fed to CartoonBlast.pop_hit.
const SAW_SPARK := {
	"inner": Color(0.72, 0.78, 0.90, 1),
	"core": Color(0.97, 0.98, 1.0, 1),
}
## Issue #722 (part 4d): minimum seconds between grind hit stars — the
## 20 DPS streams whole-number chunks every ~0.05 s, a star each would
## strobe.
const SAW_STAR_INTERVAL := 0.3
## Safety net: a saw that never comes to rest still starts spinning
## after this many seconds (and the spin itself always ends after
## SAW_SPIN_TIME), so the turn handover can never get stuck on it.
const SAW_SETTLE_WATCHDOG := 4.0

## Issue #475 (godot-sound-work skill): the spinning blade's loop —
## preloaded once, never loaded per throw at runtime. The stream is a
## per-instance DUPLICATE with the loop set in code (the #495 recipe —
## headless wav import does not honor edit/loop_mode pins).
const SAW_SPIN_SOUND := preload("res://assets/audio/weapons/saw_spin.wav")

## Issue #227: rock crumble parameters. The created soil disk is a little
## larger than a grenade blast (GRENADE_BLAST = 100 in Weapon.gd); it
## clears every character by 1.3 x the figure shape size (the 64 px
## figure visual) and never overlaps solid terrain — the fill hugs indestructible
## ground with a common border instead of covering it.
const ROCK_GROUND_RADIUS := 110.0
## Issue #324: precision of the crumble disk. The disk is filled with
## horizontal CHORD strips — each row spans the circle's exact half-width
## at the row's centre — so the outline follows the arc. The old 25 px
## cell grid kept whole cells by their centre and left a chunky staircase
## that erred by up to ~18 px per axis; rows of 10 px keep every strip
## corner within ~5 px of the true circle.
## Issue #480: rows halved to 4 px — the 10 px staircase read as a rough
## outline at play zoom; 4 px keeps corners within ~2 px, matching the
## 2 px crispness standard the craters set in issue #299.
const ROCK_ROW := 4.0
const ROCK_CHAR_CLEAR := 1.3 * 64.0
## Issue #216: grenade acceleration matches the figures (Stats.GRAVITY).
const Stats := preload("res://scripts/CharacterStats.gd")
const GRAVITY := Stats.GRAVITY
## Issue #719 (roadmap part 4a): the cartoon sprites of the grenade and
## the mine — held, thrown and placed — come from the WeaponVisuals
## registry (one table for the whole arsenal).
const WeaponVisuals := preload("res://scripts/WeaponVisuals.gd")

## Issue #475 (godot-sound-work skill): the blast/crumble sounds —
## preloaded once, never loaded per blast at runtime. Issue #495 adds
## the rocket's warhead blast (silent until now) and the mine TIMER
## beep that runs while the armed fuse counts down to that blast.
const GRENADE_SOUND := preload("res://assets/audio/explosions/grenade.wav")
const MINE_SOUND := preload("res://assets/audio/explosions/mine.wav")
const ROCK_SOUND := preload("res://assets/audio/tools/rock_crumble.wav")
const ROCKET_SOUND := preload("res://assets/audio/explosions/rocket.wav")
## Issue #495: the armed mine's fuse — an accelerating beep train sized
## to exactly MINE_FUSE (2.0 s) that falls silent for the detonation
## (MINE_SOUND) — Worms-style: the blink now has a voice.
const MINE_TIMER_SOUND := preload("res://assets/audio/explosions/mine_timer.wav")
## One AudioStreamPlayer per projectile, on the SFX bus (the kind is
## known at _ready, so the stream is picked once there) — each blast
## owns its player so simultaneous explosions never cut each other short.
var _blast_player: AudioStreamPlayer
## Issue #495: the mine's timer beep — its own player (created for mines
## in _ready), started when the fuse arms, stopped by the detonation.
var _timer_player: AudioStreamPlayer
## Issue #293: no gravity context is captured from the wielder anymore —
## gravity is sampled every step from the level's indestructible grounds
## (the same terrain rule the figures follow).

var kind: int = Kind.ROCKET
## Launch velocity applied once the body enters the tree.
var launch_velocity := Vector2.ZERO
var damage := 30
var blast_radius := 0.0
var lifetime := 3.0
## Issue #57: the character that fired us — we pass through it.
var shooter: Node2D = null
var _size := Vector2(16, 8)
var _color := Color.WHITE
var _mass := 1.0
var _exploded := false
## Issue #246: mine state — flying → settled (dormant) → armed (fuse) →
## boom. _visual is kept so the armed fuse can blink the body red.
var _settled := false
var _armed := false
var _fuse_left := 0.0
## Issue #281: current mine health (MINE_HP while intact).
var _hp := 0
var _visual: ColorRect = null
## Issue #719 (part 4a): the cartoon Sprite2D riding the visual rect of
## the grenade/mine (null for every other kind). A CHILD of the rect at
## its pivot/centre, so it inherits the rect's launch-stretch scale,
## tumble rotation and every transform the #717 code animates — no
## second animation path. The rect's fill turns transparent for these
## kinds: the sprite IS the visible body (the physics rect stays
## untouched).
var _visual_sprite: Sprite2D = null
## Issue #368: the armed mine's red warning light (null while dormant).
var _mine_light: ShotLight = null
## Issue #570: saw state — spinning flag, seconds left, the per-figure
## accrued grind damage of THIS spin, the rotating blade visual and its
## sound player.
var _saw_spinning := false
var _saw_spin_left := 0.0
var _saw_cut_acc: Dictionary = {}
var _saw_blade: Polygon2D = null
var _saw_player: AudioStreamPlayer = null
## Issue #722 (part 4d): grind hit-star cooldown (see SAW_SPARK).
var _saw_star_cd := 0.0
## Issue #680 part 3b (#717): the grenade's tumble direction — set from
## the launch velocity at spawn (+1 rolls forward when flying right,
## -1 when flying left); the rate itself scales with live speed in
## _physics_process.
var _tumble_dir := 1.0


func setup(p_kind: int, p_velocity: Vector2, p_damage: int, p_lifetime: float,
		p_size: Vector2, p_color: Color, p_blast_radius: float = 0.0,
		p_mass: float = 1.0) -> void:
	kind = p_kind
	launch_velocity = p_velocity
	damage = p_damage
	lifetime = p_lifetime
	_size = p_size
	_color = p_color
	blast_radius = p_blast_radius
	_mass = p_mass


func _ready() -> void:
	# Issue #119: register with TurnController so the turn handover waits
	# until every projectile has exploded/been freed.
	add_to_group("projectiles")
	# Layer 4 = projectiles; hit the world, both teams, and walls. Issue
	# #281: the ROCKET also sees layer-4 mines so a direct hit detonates
	# on contact instead of flying through them.
	collision_layer = 4
	collision_mask = 1 | 2 | 8
	if kind == Kind.ROCKET:
		collision_mask |= 4
	mass = _mass
	# Issue #216: engine gravity is always OFF for projectiles — every
	# kind gets the LEVEL's gravity in _integrate_forces instead
	# (issue #245: the rocket too — it has weight now).
	gravity_scale = 0.0
	var mat := PhysicsMaterial.new()
	mat.bounce = BOUNCE[kind]
	physics_material_override = mat
	linear_velocity = launch_velocity
	contact_monitor = true
	max_contacts_reported = 4
	# Issue #727: continuous collision detection. A lobbed grenade/mine
	# clears 20+ px per physics step (550 px/s launch speed, 1200 gravity
	# after a long fall), while carved destructible ground splits into
	# pieces as thin as 2 px (DestructibleGround.MIN_PIECE) — a discrete
	# step can jump clean across such a strip and leave the projectile
	# INSIDE or BELOW the ground. Godot 4.7's speculative contacts catch
	# much of that already; CCD (shape casting) makes it a guarantee for
	# the whole flight, rotation included. The ROCKET stays discrete: it
	# detonates on any reported contact (body_entered), and CCD's
	# speculative contacts could fire that mid-air while the rocket
	# merely skims a surface.
	continuous_cd = RigidBody2D.CCDMode.CCD_MODE_CAST_SHAPE \
			if kind != Kind.ROCKET else RigidBody2D.CCDMode.CCD_MODE_DISABLED
	body_entered.connect(_on_body_entered)

	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = _size
	shape.shape = rect
	add_child(shape)

	var visual := ColorRect.new()
	visual.offset_left = -_size.x / 2.0
	visual.offset_top = -_size.y / 2.0
	visual.offset_right = _size.x / 2.0
	visual.offset_bottom = _size.y / 2.0
	visual.color = _color
	add_child(visual)
	_visual = visual
	# Issue #719 (roadmap part 4a): the grenade and the mine draw their
	# cartoon SPRITE (registry data: WeaponVisuals.PROJECTILE_SPRITES)
	# through a Sprite2D child of the rect, placed at the rect's pivot
	# (its centre) so it inherits the launch stretch and tumble below.
	# The rect's fill goes transparent: the sprite is the visible body.
	# Physics shape, spawn, velocities, bounces — frozen (#680).
	var sprite_style := WeaponVisuals.projectile_sprite(_sprite_key())
	if not sprite_style.is_empty():
		_visual.color = Color(1.0, 1.0, 1.0, 0.0)
		var spr := Sprite2D.new()
		var tex: Texture2D = sprite_style["texture"]
		spr.texture = tex
		var draw_size: Vector2 = sprite_style["size"]
		spr.scale = draw_size / Vector2(
				tex.get_width(), tex.get_height())
		spr.position = _size / 2.0
		_visual.add_child(spr)
		_visual_sprite = spr

	# Issue #680 part 3b (#717): LAUNCH character on the VISUAL only —
	# the rocket stretches along its launch velocity leaving the tube,
	# the grenade pops out of the hand small and eases to full size
	# (data: ProjectileTrail.STYLES). The physics shape below this
	# rect is exactly what it always was — spawn, velocity and bounces
	# untouched. The scale is set DIRECTLY at spawn so the very first
	# rendered frame is the stretch peak (a .from() tween can step past
	# it on a slow frame).
	_visual.pivot_offset = _size / 2.0
	if kind == Kind.ROCKET or kind == Kind.GRENADE:
		# The rocket is born already pointing along its launch vector;
		# the round grenade keeps its upright start and tumbles instead.
		if kind == Kind.ROCKET:
			_visual.rotation = launch_velocity.angle()
		_visual.scale = ProjectileTrail.launch_stretch(_trail_key())
		var tween := _visual.create_tween()
		tween.tween_property(_visual, "scale", Vector2.ONE,
				ProjectileTrail.launch_stretch_time(_trail_key()))
		_tumble_dir = 1.0 if launch_velocity.x >= 0.0 else -1.0

	# Issue #368: lighting effect — the rocket's exhaust flickers bright
	# orange, the grenade glows green; the thrown mine stays dark until
	# its fuse arms (see _physics_process), the rock is a plain clod.
	match kind:
		Kind.ROCKET:
			add_child(ShotLight.create(
				Color(1.0, 0.55, 0.2), 150.0, 2.4, true, 0.3))
		Kind.GRENADE:
			add_child(ShotLight.create(
				Color(0.4, 0.9, 0.4), 90.0, 1.6))

	# Issue #680 part 3b (#717): the rocket drags a cartoon SMOKE TRAIL
	# (data: ProjectileTrail.STYLES). Puffs are world-space children of
	# the level, stamped behind the gameplay layer, so the stream stays
	# where the flight was even after the blast and fades out on its
	# own — the follower frees itself together with this body.
	if kind == Kind.ROCKET:
		ProjectileTrail.follow(get_parent(), self, _trail_key())

	# Issue #246: the mine has NO fuse timer — it only explodes after a
	# character stepped near it. While it flies it counts as a live
	# projectile (turn handover waits, issue #119); the watchdog makes sure
	# it leaves that group even if it never comes to rest.
	if kind == Kind.MINE:
		# Issue #281: mines are damageable targets — explosions and pellets
		# find them through the "mines" group.
		_hp = MINE_HP
		add_to_group("mines")
		get_tree().create_timer(MINE_SETTLE_WATCHDOG).timeout.connect(_on_mine_watchdog)
	# Issue #570: the saw has no fuse either — it waits to come to rest,
	# then spins. The watchdog guarantees the spin starts even on an
	# endless slide, so the turn never waits on a saw forever.
	if kind == Kind.SAW:
		get_tree().create_timer(SAW_SETTLE_WATCHDOG).timeout.connect(_on_saw_watchdog)
		_build_saw_blade()
		var saw_stream: AudioStreamWAV = SAW_SPIN_SOUND.duplicate()
		saw_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		saw_stream.loop_begin = 0
		saw_stream.loop_end = saw_stream.data.size() / 2  # 16-bit mono
		_saw_player = AudioStreamPlayer.new()
		_saw_player.stream = saw_stream
		_saw_player.bus = "SFX"
		add_child(_saw_player)
	elif kind != Kind.MINE:
		get_tree().create_timer(lifetime).timeout.connect(_on_fuse)

	# Issue #475: blast SFX player on the SFX bus (default 0 dB; fixed
	# 1.0 pitch — blasts are one-per-projectile, so the rapid-fire pitch
	# variation the sound skill allows does not apply).
	_blast_player = AudioStreamPlayer.new()
	match kind:
		Kind.GRENADE:
			_blast_player.stream = GRENADE_SOUND
		Kind.MINE:
			_blast_player.stream = MINE_SOUND
		Kind.ROCK:
			_blast_player.stream = ROCK_SOUND
		Kind.ROCKET:
			_blast_player.stream = ROCKET_SOUND
	_blast_player.bus = "SFX"
	add_child(_blast_player)

	# Issue #495: the mine's TIMER beep — its own SFX-bus player, played
	# when the fuse arms (see _physics_process) and stopped by _explode.
	if kind == Kind.MINE:
		_timer_player = AudioStreamPlayer.new()
		_timer_player.stream = MINE_TIMER_SOUND
		_timer_player.bus = "SFX"
		add_child(_timer_player)


func _physics_process(delta: float) -> void:
	# Issue #680 part 3b (#717): in-flight VISUAL character, applied to
	# the ColorRect child ONLY — the rigid body's own rotation, angular
	# velocity and bounces are exactly what the engine says they are.
	# The rocket's drawn body tracks its flight direction (it arcs under
	# level gravity, issue #245); the grenade tumbles while it moves, the
	# rate scaling with live speed so a resting grenade stops rolling.
	if _visual != null and kind == Kind.ROCKET \
				and linear_velocity.length() > 20.0:
		_visual.rotation = linear_velocity.angle()
	elif _visual != null and kind == Kind.GRENADE:
		var rate := ProjectileTrail.tumble_rate(_trail_key())
		if rate > 0.0:
			_visual.rotation += rate * delta \
					* clampf(linear_velocity.length() / 400.0, 0.0, 1.0) \
					* _tumble_dir
	# Issue #246: the mine's state machine. Everything else is physics
	# handled by the engine plus the level gravity in _integrate_forces.
	if kind == Kind.SAW:
		_tick_saw(delta)
		return
	if kind != Kind.MINE:
		return
	if not _settled:
		if linear_velocity.length() < MINE_REST_SPEED:
			_settle()
		return
	if not _armed:
		# Dormant: arm the fuse the moment ANY character (either team,
		# including the thrower) steps into the trigger radius.
		for group in ["player_team", "enemy_team"]:
			for node in get_tree().get_nodes_in_group(group):
				var body := node as Node2D
				if body != null and is_instance_valid(body) \
						and body.global_position.distance_to(global_position) \
						<= MINE_TRIGGER:
					_armed = true
					_fuse_left = MINE_FUSE
					# Issue #312: an armed mine is a pending turn effect — re-join
					# the "projectiles" group so the turn handover waits for the
					# explosion before the next turn begins (it left the group
					# when it settled, issue #246).
					add_to_group("projectiles")
					# Issue #368: the armed fuse emits a red warning light.
					_mine_light = ShotLight.create(
						Color(1.0, 0.2, 0.1), 80.0, 1.2)
					add_child(_mine_light)
					# Issue #495: the fuse is audible — the accelerating timer
					# beep runs the full MINE_FUSE countdown.
					if _timer_player != null:
						_timer_player.play()
					return
	else:
		# Armed: blink red while the fuse counts down, then explode.
		_fuse_left -= delta
		# Issue #719 (part 4a): the blink paints the SPRITE modulate for
		# the textured kinds (their rect fill is transparent) and the
		# rect fill for the plain ones — same red, same cadence.
		var blink_on: bool = fmod(_fuse_left, 0.25) < 0.125
		if _visual_sprite != null:
			_visual_sprite.modulate = Color(1.0, 0.15, 0.1, 1) \
					if blink_on else Color.WHITE
		elif _visual != null:
			_visual.color = Color(1.0, 0.15, 0.1, 1) \
					if blink_on else _color
		if _mine_light != null and is_instance_valid(_mine_light):
				_mine_light.energy = 2.2 \
					if fmod(_fuse_left, 0.25) < 0.125 else 0.5
		if _fuse_left <= 0.0:
				_explode()


## Issue #570: build the saw's rotating blade — a steel 8-tooth star
## polygon around the body square. Plain code geometry, no assets; it
## rotates while the saw spins so the spin reads at a glance.
func _build_saw_blade() -> void:
	var blade := Polygon2D.new()
	var points := PackedVector2Array()
	var teeth := 8
	for i in teeth * 2:
		var angle := TAU * float(i) / float(teeth * 2)
		var radius := 22.0 if i % 2 == 0 else 14.0
		points.append(Vector2(cos(angle), sin(angle)) * radius)
	blade.polygon = points
	blade.color = Color(0.75, 0.78, 0.85, 1)
	add_child(blade)
	_saw_blade = blade


## Issue #570: one physics tick of the circular saw. Flying → wait to
## rest (the watchdog forces the spin eventually). Spinning → anchor the
## body, rotate the blade, SUCK IN every figure within SAW_SUCK_RADIUS
## (velocity write + body shove, the #527/#363 push recipe) and grind
## the contact ones for SAW_CUT_DPS per second. Then the spin ends and
## the saw disappears.
func _tick_saw(delta: float) -> void:
	if not _saw_spinning:
		if linear_velocity.length() < MINE_REST_SPEED:
			_start_saw_spin()
		return
	_saw_spin_left -= delta
	_saw_star_cd = maxf(0.0, _saw_star_cd - delta)
	if _saw_blade != null:
		_saw_blade.rotation += SAW_SPIN_VISUAL * delta
	for group in ["player_team", "enemy_team"]:
		for node in get_tree().get_nodes_in_group(group):
			var body := node as Node2D
			if body == null or not is_instance_valid(body) \
					or not body.has_method("take_damage"):
				continue
			var hp = body.get("health")
			if hp is int and hp <= 0:
				continue
			var to_blade := global_position - body.global_position
			var dist := to_blade.length()
			if dist > SAW_SUCK_RADIUS:
				continue
			# Suction: a steady pull toward the blade while the saw spins.
			var pull := to_blade / maxf(dist, 1.0) * SAW_SUCK_SPEED
			if "velocity" in body:
				body.velocity = pull
			var physics := body as PhysicsBody2D
			if physics != null:
				physics.move_and_collide(pull * delta)
			else:
				body.global_position += pull * delta
			# Contact grind: streamed DPS inside the blade radius.
			if dist <= SAW_CUT_RADIUS:
				var acc: float = _saw_cut_acc.get(body, 0.0) \
						+ SAW_CUT_DPS * delta
				if acc >= 1.0:
					body.take_damage(int(acc))
					acc -= floorf(acc)
					# Issue #722 (part 4d): grind feedback — a throttled 3c
					# hit star where the blade meets the ground figure, in
					# the saw's steel-spark family. Purely visual — no
					# gameplay calculation reads it.
					if _saw_star_cd <= 0.0 and get_parent() != null:
						CartoonBlast.pop_hit(get_parent(),
								body.global_position \
								+ to_blade.normalized() * 8.0, 0.8, SAW_SPARK)
						_saw_star_cd = SAW_STAR_INTERVAL
				_saw_cut_acc[body] = acc
	if _saw_spin_left <= 0.0:
		_end_saw_spin()


## Issue #570: the saw came to rest — anchor it and start the spin (the
## sound too). Freezing the rigid body pins the spinning hazard in place
## so dragged figures cannot shove it around.
func _start_saw_spin() -> void:
	_saw_spinning = true
	_saw_spin_left = SAW_SPIN_TIME
	freeze = true
	if _saw_player != null:
		_saw_player.play()


## Issue #570: the spin is over — the saw stops and disappears, leaving
## the "projectiles" group (turn handover) and the tree.
func _end_saw_spin() -> void:
	if _saw_player != null:
		_saw_player.stop()
	queue_free()


## Issue #570: settle watchdog — a saw that never slows down still
## spins (and then still ends after SAW_SPIN_TIME), so a turn never
## waits on it forever.
func _on_saw_watchdog() -> void:
	if kind == Kind.SAW and not _saw_spinning and not _exploded:
		_start_saw_spin()


## Issue #570: test/headless accessor — is the blade spinning now?
func is_saw_spinning() -> bool:
	return _saw_spinning


## Issue #246: the mine came to rest — it stops being a live projectile
## the turn handover waits for (issue #119) and lies dormant until someone
## steps on it, however many turns that takes. Arming reverses this:
## the triggered mine re-joins "projectiles" (issue #312) until it
## explodes.
func _settle() -> void:
	_settled = true
	remove_from_group("projectiles")


## Issue #246: settle watchdog — a mine that never slows down (endless
## slide) still leaves the "projectiles" group so a turn never waits on it.
func _on_mine_watchdog() -> void:
	if kind == Kind.MINE and not _settled and not _exploded:
		_settle()


## Issue #680 part 3b (#717): the ProjectileTrail STYLES key for this
## kind (kinds without a launch/trail entry answer "" — no effect).
func _trail_key() -> String:
	match kind:
		Kind.ROCKET:
			return "rocket"
		Kind.GRENADE:
			return "grenade"
	return ""


## Issue #719 (roadmap part 4a): the WeaponVisuals projectile-sprite key
## for this kind ("" for the kinds that keep their code-drawn visual).
## Issue #762: the rock's thrown body draws the boulder sprite too.
func _sprite_key() -> String:
	match kind:
		Kind.GRENADE:
			return "grenade"
		Kind.MINE:
			return "mine"
		Kind.ROCK:
			return "rock"
	return ""


## Issue #719 (roadmap part 4a): one soft dust puff where the grenade or
## the mine touches down — the 3b trail's Puff component (world-space,
## self-animating, drawn behind the gameplay layer by its own z_index)
## with an earthy tint. Purely visual.
func _pop_dust() -> void:
	var parent := get_parent()
	if parent == null:
		return
	var puff := ProjectileTrail.Puff.new()
	puff.radius = 5.0
	puff.life = 0.4
	puff.grow = 1.7
	puff.alpha = 0.5
	puff.fill = Color(0.76, 0.68, 0.55, 0.5)
	puff.highlight = Color(0.93, 0.89, 0.80, 0.42)
	parent.add_child(puff)
	puff.global_position = global_position
	puff._animate()


func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	# Issue #216: the grenade (and the rock, issue #227) obeys the level's
	# gravity — terrain sources first, then the center-line rule, then the
	# static direction — the same ladder the figures use (Player.gd / Npc.gd).
	# Issue #245: the rocket has weight too — it keeps the launch speed the
	# character gave it (set in _ready) while this gravity bends its path.
	state.linear_velocity += _level_gravity() * GRAVITY * state.step


## Unit gravity direction at the grenade's position (issue #216).
## Issue #293: the level's indestructible grounds are the ONLY gravity
## source — the same terrain rule the figures follow; the wielder's old
## central-line/gravity_dir context is gone. Straight down without any
## gravity source.
func _level_gravity() -> Vector2:
	if LevelTerrain.has_sources(self):
		return LevelTerrain.gravity_vector(self)
	return Vector2.DOWN


func _on_body_entered(body: Node2D) -> void:
	# Issue #57: never interact with the character that fired us.
	if body == shooter:
		return
	# Issue #719 (roadmap part 4a): the grenade's landing bounce and the
	# mine's placement pop a small soft DUST puff — the 3b smoke
	# component (ProjectileTrail.Puff) tinted earthy, one per touch while
	# the body still flies fast enough to read as a landing. Visual only;
	# the physics bounce itself is untouched.
	if (kind == Kind.GRENADE or kind == Kind.MINE) and not _settled \
			and linear_velocity.length() > 60.0:
		_pop_dust()
	# Issue #246: the mine ignores contact — it only wakes through its
	# proximity trigger in _physics_process.
	if kind == Kind.ROCKET:
		_explode()


func _on_fuse() -> void:
	_explode()


## Issue #281: the mine is destructible — MINE_HP (1) means a single hit
## from ANY weapon destroys it, and a damaged mine explodes IMMEDIATELY:
## no fuse, no arming delay.
func take_damage(amount: int) -> void:
	if kind != Kind.MINE or _exploded or amount <= 0:
		return
	_hp -= amount
	if _hp <= 0:
		_explode()


func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	# Issue #686: contact detonation fires inside the physics callback
	# (body_entered, while the space is still flushing queries). Carving
	# ground there adds collision shapes to physics bodies mid-flush,
	# which Godot rejects with "Can't change this state while flushing
	# queries" (body_set_shape_as_one_way_collision). The actual
	# detonation runs one deferred step later, outside the flush — fuse
	# timers and chain reactions ride the same safety. `_exploded` is
	# set SYNCHRONOUSLY so re-entry within the same physics step is
	# ignored exactly as before.
	_explode_now.call_deferred()


func _explode_now() -> void:
	# Issue #495: a mine detonated mid-fuse (damaged by another blast)
	# must not stack its timer beep on the detonation — stop it first.
	if _timer_player != null and _timer_player.playing:
		_timer_player.stop()
	# Issue #475: every detonation/crumble is audible from here — the
	# sound starts before the ground carving, damage and chain reactions
	# below run while it plays.
	_play_blast_sound()
	# Issue #227: the rock never explodes — its "fuse moment" crumbles it
	# into destructible ground instead (no damage, no blast).
	if kind == Kind.ROCK:
		_create_ground()
		_spawn_blast_visual(Color(0.45, 0.32, 0.2), Color(0.55, 0.42, 0.28))
		queue_free()
		return
	# Issue #190 (rework #225): rockets and grenades carve destructible
	# terrain in the blast radius. The carve used to live only in the legacy
	# Projectile, so physics projectiles detonated on soil without
	# destroying any ground.
	for ground in get_tree().get_nodes_in_group("destructible_ground"):
		ground.apply_blast(global_position, blast_radius)
	# Area damage to everything with health inside the blast radius.
	var targets: Array = []
	targets.append_array(get_tree().get_nodes_in_group("player_team"))
	targets.append_array(get_tree().get_nodes_in_group("enemy_team"))
	for node in targets:
		var body := node as Node2D
		if body and body.has_method("take_damage") \
				and body.global_position.distance_to(global_position) <= blast_radius:
			# Issue #335: pass the shooter so the victim can tell friend
			# from foe when it reacts with a comics line.
			body.take_damage(damage, shooter)
	# Issue #281: the blast also hits other mines — each has 1 HP, so any
	# damage inside the radius detonates it instantly (chain reactions
	# included). Self is guarded by take_damage's _exploded check.
	for node in get_tree().get_nodes_in_group("mines"):
		var mine := node as ProjectileBody
		if mine == null or mine == self or not is_instance_valid(mine):
			continue
		if mine.global_position.distance_to(global_position) <= blast_radius:
			mine.take_damage(damage)
	# Issue #364: level items share the 1-HP destructible rule — the
	# blast detonates them too (chain reactions included).
	for node in get_tree().get_nodes_in_group("level_items"):
		var item := node as LevelItem
		if item == null or not is_instance_valid(item):
			continue
		if item.global_position.distance_to(global_position) <= blast_radius:
			item.take_damage(damage)
	# Issue #368: the explosion flashes a big fading light.
	if get_parent() != null:
		ShotLight.flash(get_parent(), global_position,
			Color(1.0, 0.8, 0.4), maxf(blast_radius, 60.0) * 1.6, 3.0, 0.4)
	# Issue #718 (roadmap part 3c): the cartoon fireball on top of the
	# glow and the radius ring below — same shared component the legacy
	# Projectile uses, so every explosion in the game pops the same
	# blast (the rock crumble above keeps its own brown ring: no fire).
	if blast_radius > 0.0 and get_parent() != null:
		CartoonBlast.pop(get_parent(), global_position, blast_radius)
	_spawn_blast_visual()
	queue_free()


## Issue #475 (godot-sound-work skill): play this projectile's blast
## sound. The body itself is queue_free()d at the end of _explode(), so
## the player is re-homed to the level FIRST — otherwise it would be
## freed with the body and the sound would be cut to a single frame.
## Afterwards the player frees itself when the stream finishes.
func _play_blast_sound() -> void:
	if _blast_player == null or _blast_player.stream == null:
		return
	if get_parent() != null:
		_blast_player.reparent(get_parent())
		_blast_player.finished.connect(_blast_player.queue_free)
	_blast_player.play()

## Issue #227: the rock's "explosion" — a disk of destructible ground
## around the resting point. Issue #324 rework: the disk is filled row by
## row with CHORD strips — each row spans the circle's true half-width at
## the row's centre, minus the x-ranges the exclusions bite out of that
## row. A strip therefore always
##  - lies inside ROCK_GROUND_RADIUS of the impact point (at the row's
##    centre a strip ends exactly ON the circle),
##  - clears every character by ROCK_CHAR_CLEAR (1.3 x the figure's shape
##    size) — ground is created AROUND a figure, never on it, and
##  - never overlaps indestructible ground (slab or disc) — it borders
##    that instead of covering it.
## Issue #480: polygon and ring-sector soil was first banned by its
## ACTUAL outline, clipped per row — the AABB ban (which covered empty
## air beside the dome/trapezoid hills) punched rectangular holes into
## the disk wherever it touched a hill's bounding box.
## Issue #480 rework: existing destructible soil is not banned AT ALL
## anymore — the disk fills right over it (same material, so the
## overlap is invisible) and the two read as ONE body of ground.
## Banning by the outline's per-row slice left a wedge gap wherever a
## hill's edge ran slanted through a row band: the strip stopped at
## the slice's outermost point while the hill itself only reached part
## of the band, so a visible BORDER stayed between the initial ground
## and the crumble.
## Issue #480 rework 2: the indestructible-slab ban follows the slab's
## EFFECTIVE rounded rectangle (issue #270 corner arcs), not the
## authored AABB — the raw-rect ban cut the crumble on a straight
## line and left an air wedge at every rounded corner (level 3).
func _create_ground() -> void:
	var parent := get_parent()
	if parent == null:
		return
	# All exclusions are collected in the IMPACT POINT's local space
	# (row bands and chords below are relative to global_position).
	var origin := global_position
	# Characters (both teams): a clearance circle to keep out of.
	var circles: Array[Vector3] = []
	for group in ["player_team", "enemy_team"]:
		for node in get_tree().get_nodes_in_group(group):
			var body := node as Node2D
			if body != null and is_instance_valid(body):
				circles.append(Vector3(body.global_position.x - origin.x,
						body.global_position.y - origin.y, ROCK_CHAR_CLEAR))
	# Solid terrain the new soil must never overlap: indestructible
	# ground stays axis-exact. Existing destructible soil is deliberately
	# NOT banned (issue #480 rework): the crumble covers it — same
	# material, invisible overlap — so no seam can open between the
	# initial ground and the crumble disk.
	# Issue #480 rework 2: slabs ban by their EFFECTIVE rounded rectangle
	# (the issue #270 geometry — thickness guard + corner arcs), not the
	# authored AABB. Banning the raw rect cut the crumble on a straight
	# line while the slab's rounded corner receded, leaving an air WEDGE
	# between the crumble and the corner (level 3's slab walls).
	var slabs: Array = []
	var discs: Array[Vector3] = []
	for node in get_tree().get_nodes_in_group("indestructible_ground"):
		var ground := node as IndestructibleGround
		if ground == null or not is_instance_valid(ground):
			continue
		if ground.radius > 0.0:
			discs.append(Vector3(ground.position.x - origin.x,
						ground.position.y - origin.y, ground.radius))
		else:
			# Slab centre (the #270 thickness guard shifts the body DOWN by
			# `effective_offset`) and its half-size, in impact space.
			var size := ground.effective_size()
			if size == Vector2.ZERO:
				size = ground.rect_size
			slabs.append([Vector2(
						ground.position.x - origin.x,
						ground.position.y + ground.effective_offset() - origin.y),
					size / 2.0, ground.corner_radius()])
	# Row by row: the true chord of the disk minus the x-intervals the
	# exclusions ban from that row — one exact strip per remaining span.
	var rows := int(ceilf(ROCK_GROUND_RADIUS / ROCK_ROW))
	for iy in range(-rows, rows):
		var y0 := iy * ROCK_ROW
		var y1 := y0 + ROCK_ROW
		var cy := y0 + ROCK_ROW / 2.0
		var half := sqrt(maxf(0.0,
				ROCK_GROUND_RADIUS * ROCK_GROUND_RADIUS - cy * cy))
		if half <= 0.0:
			continue
		# X-intervals this row must not touch. Bordering is fine (strict
		# tests, like Rect2.intersects): a slab or disc sharing only the
		# row's edge bans nothing.
		var bans: Array = []
		for slab in slabs:
			_ban_from_slab(slab, y0, y1, bans)
		for circle in circles:
			_ban_from_circle(circle, y0, y1, bans)
		for disc in discs:
			_ban_from_circle(disc, y0, y1, bans)
		# Sweep the bans left to right and spawn the gaps that remain.
		bans.sort_custom(func(a, b): return a[0] < b[0])
		var cursor := -half
		for ban in bans:
			if ban[0] > cursor:
				_spawn_soil_strip(parent, cursor, minf(ban[0], half), y0)
			cursor = maxf(cursor, ban[1])
			if cursor >= half:
				break
		if cursor < half:
			_spawn_soil_strip(parent, cursor, half, y0)


## Add to `bans` the x-interval a slab bites out of the row band
## [y0, y1] — the slab's EFFECTIVE rounded rectangle (issue #270);
## nothing when the band lies outside the slab entirely. `slab` is
## [centre, half_size, corner]: a band crossing the straight midline
## bans the full width; a band up in a corner arc bans only the arc's
## chord at the band's INNERMOST row (its widest cross-section, so a
## strip never overlaps even where the band's farther rows recede) —
## the fill hugs the rounded corner exactly like `_ban_from_circle`
## hugs a disc (issue #480: the raw-rect ban left an air wedge at
## every rounded corner, reading as a border on level 3).
func _ban_from_slab(slab: Array, y0: float, y1: float,
		bans: Array) -> void:
	var centre: Vector2 = slab[0]
	var half: Vector2 = slab[1]
	var corner: float = slab[2]
	if y1 <= centre.y - half.y or y0 >= centre.y + half.y:
		return
	var d := 0.0
	if centre.y < y0:
		d = y0 - centre.y
	elif centre.y > y1:
		d = centre.y - y1
	var reach := half.x
	if corner > 0.0 and d > half.y - corner:
		var e := d - (half.y - corner)
		reach = half.x - corner + sqrt(maxf(0.0, corner * corner - e * e))
	bans.append([centre.x - reach, centre.x + reach])


## Add to `bans` the x-interval a keep-out circle bites out of the row band
## [y0, y1] (nothing when the circle never crosses the band). A strip
## outside the interval keeps at least the circle's radius of distance to
## its centre, so bordering the interval is safe.
func _ban_from_circle(circle: Vector3, y0: float, y1: float,
			bans: Array) -> void:
	var dy := clampf(circle.y, y0, y1) - circle.y
	var under := circle.z * circle.z - dy * dy
	if under <= 0.0:
		return
	var half := sqrt(under)
	bans.append([circle.x - half, circle.x + half])


## One exact soil strip on the row starting at `y0`: x from `x0` to `x1`,
## spawned as a single DestructibleGround chunk (issue #324: strips span
## the true chord instead of merged 25 px cells).
func _spawn_soil_strip(parent: Node, x0: float, x1: float, y0: float) -> void:
	var size := Vector2(x1 - x0, ROCK_ROW)
	if size.x < DestructibleGround.MIN_PIECE or size.y < DestructibleGround.MIN_PIECE:
		return
	var piece := DestructibleGround.new()
	piece.rect_size = size
	piece.position = global_position + Vector2(
			(x0 + x1) / 2.0, y0 + ROCK_ROW / 2.0)
	parent.add_child(piece)


## Issue #150: brief expanding ring showing the blast radius at the
## moment of explosion. Drawn in code — no assets. Issue #227: the ring
## colors are parametric so the rock crumble can flash brown.
func _spawn_blast_visual(ring_color := Color(1.0, 0.8, 0.3),
		fill_color := Color(1.0, 0.6, 0.2)) -> void:
	if blast_radius <= 0.0:
		return
	var ring := BlastRing.new()
	ring.radius = blast_radius
	ring.ring_color = ring_color
	ring.fill_color = fill_color
	ring.position = global_position
	ring.z_index = 50
	# Issue #244: the fading ring is a live explosion EFFECT — the turn
	# handover waits until it is done before the next turn begins.
	ring.add_to_group("turn_effects")
	get_parent().add_child(ring)


class BlastRing:
	extends Node2D

	const LIFETIME := 0.4

	var radius := 100.0
	var ring_color := Color(1.0, 0.8, 0.3)
	var fill_color := Color(1.0, 0.6, 0.2)
	var _age := 0.0

	func _process(delta: float) -> void:
		_age += delta
		if _age >= LIFETIME:
			queue_free()
			return
		queue_redraw()

	func _draw() -> void:
		var t := _age / LIFETIME
		var alpha := 1.0 - t
		var r := radius * (0.6 + 0.4 * t)
		# Filled flash fading out fast.
		draw_circle(Vector2.ZERO, r, Color(fill_color, 0.35 * alpha))
		# Bright expanding outline.
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 48,
				Color(ring_color, alpha), 3.0, true)
