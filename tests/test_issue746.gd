extends Node
## Regression check for issue #746: a figure pushed to the ground with
## the baseball bat or the jackhammer flew through it — shoved flat
## into a terrain face it FROZE there (or rode the face upward with
## the residual push velocity) instead of landing.
##
## Root cause: the #641 walkable rule (floor_max_angle 135°) counts
## VERTICAL WALLS and overhangs as "floor", so is_on_floor() is true
## while the figure hangs on a cliff face in mid-air — gravity stayed
## off and the bat flight ended at the first wall contact. The fix
## (Character._floor_supports + the bat landing check in
## Weapon._tick_bat_push, shared Stats.FLOOR_SUPPORT_EPS) keeps gravity
## on for wall contacts whose normal does not really point against the
## local gravity, so the shoved figure slides down the face and LANDS
## on the real ground under it.
##
## Scenarios (real Player figures, real Weapon paths, real grounds,
## fresh level each time — the bat flight needs gravity pointing DOWN
## at the wall, so the walls here are DESTRUCTIBLE soil, which is never
## a gravity source):
##  1. a flat bat swing launches a victim into the destructible soil
##     wall — the victim must end up STANDING on the base floor at the
##     wall's foot, not frozen on the face mid-air (the #746 symptom).
##  2. a running jackhammer shoves a victim flat into the same soil
##     wall — same landing contract, plus no carving into the ground.
##  3. a running jackhammer shoves a victim flat into an INDESTRUCTIBLE
##     landmass side — the victim stops at the face and stays on the
##     base floor, never through the landmass.
##  4. the support rule itself: a settled figure on the base floor
##     reports support, and the landing check's threshold rejects a
##     wall-normal contact (dot exactly 0 against gravity).
##
## Run headless: godot --headless res://tests/test_issue746.tscn
## Exit code 0 = pass.

const PlayerScript := preload("res://scripts/Player.gd")
const IndestructibleScript := preload("res://scripts/IndestructibleGround.gd")
const DestructibleScript := preload("res://scripts/DestructibleGround.gd")
const Stats := preload("res://scripts/CharacterStats.gd")

## The base slab's top surface (a 2400x448 indestructible ground under
## everything — the only gravity source in scenarios 1/2, so gravity
## points straight down at the walls).
const FLOOR_TOP := 576.0
## A capsule figure's (radius 24, height 57.6) center standing on it.
const STAND_Y := 547.2
## The destructible soil wall's left edge (rect 320x192 on the base).
const WALL_X0 := 700.0

var failures := 0


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	push_error("FAIL: %s" % message)


func _settle(physics_frames: int) -> void:
	for _i in physics_frames:
		await get_tree().physics_frame


func _ground(script: Script, pos: Vector2, size: Vector2) -> StaticBody2D:
	var ground := StaticBody2D.new()
	ground.set_script(script)
	ground.position = pos
	ground.set("rect_size", size)
	add_child(ground)
	return ground


func _figure(at: Vector2, enemy := false, figure_name := "Wielder") -> CharacterBody2D:
	var figure := CharacterBody2D.new()
	figure.set_script(PlayerScript)
	figure.position = at
	figure.set("display_name", figure_name)
	figure.set("controlled", not enemy)
	if enemy:
		figure.set("team_side", "enemy")
	GameConfig._build_figure_body(figure)
	add_child(figure)
	return figure


func _weapon(figure: CharacterBody2D) -> Node:
	return figure.get_node("Weapon")


func _clear_gates() -> void:
	for node in get_tree().get_nodes_in_group(TurnController.EFFECT_GROUP):
		node.queue_free()


func _clear_level() -> void:
	for child in get_children():
		child.queue_free()
	await _settle(6)


func _base() -> void:
	_ground(IndestructibleScript, Vector2(1000.0, 800.0),
			Vector2(2400.0, 448.0))


## The shared landing contract of every scenario: the victim stands on
## the base floor (capsule center at the standing height), is NOT
## inside any ground, has settled, and never tunneled past x_limit.
func _landed_on_base(victim: CharacterBody2D, label: String,
		x_limit: float) -> void:
	_check(not LevelTerrain.contains(get_tree(), victim.global_position),
			"%s: the victim must not end up inside the ground (pos %s)"
			% [label, str(victim.global_position)])
	_check(victim.global_position.y > FLOOR_TOP - 46.0
			and victim.global_position.y < FLOOR_TOP - 11.0,
			"%s: the victim must LAND on the base floor (y ~%.1f, got %.1f)"
			% [label, STAND_Y, victim.global_position.y])
	_check(victim.velocity.length() < 30.0,
			"%s: the victim must settle after landing (v=%s)"
			% [label, str(victim.velocity)])
	_check(victim.global_position.x < x_limit,
			"%s: the victim must not fly through the terrain (x=%.1f, limit %.1f)"
			% [label, victim.global_position.x, x_limit])

func _ready() -> void:
	TurnController.active_team = "player"
	TurnController.set_process(false)  # scratch-style: no turn machinery
	await get_tree().physics_frame
	await get_tree().physics_frame

	# ---- 1: flat bat swing into the DESTRUCTIBLE soil wall
	_base()
	_ground(DestructibleScript, Vector2(860.0, 480.0),
			Vector2(320.0, 192.0))
	var bat_wielder := _figure(Vector2(600.0, STAND_Y), false, "bat-wielder")
	var bat_victim := _figure(Vector2(660.0, STAND_Y), true, "bat-victim")
	bat_wielder.set("view_angle", 0.0)
	await _settle(45)
	# Part 4 of the support rule: a settled figure on a real floor IS
	# supported (gravity off — it stands, it does not sink or slide).
	_check(bool(bat_victim.call("_floor_supports")),
			"a figure standing on the base floor must be supported")
	_clear_gates()
	_weapon(bat_wielder).call("_swing_bat", 1.0)
	TurnController._switching = true
	await _settle(390)  # flight cap 5 s + landing margin
	TurnController._switching = false
	print("1 bat: victim at %s v=%s" % [str(bat_victim.global_position),
			str(bat_victim.velocity)])
	_landed_on_base(bat_victim, "bat", WALL_X0 + 80.0)
	await _clear_level()

	# ---- 2: running jackhammer shoves a victim into the soil wall
	_base()
	_ground(DestructibleScript, Vector2(860.0, 480.0),
			Vector2(320.0, 192.0))
	var drill_wielder := _figure(Vector2(600.0, STAND_Y), false, "drill-wielder")
	var drill_victim := _figure(Vector2(660.0, STAND_Y), true, "drill-victim")
	drill_wielder.set("view_angle", 0.0)
	await _settle(45)
	_clear_gates()
	_weapon(drill_wielder).call("_start_jackhammer", 1.0)
	TurnController._switching = true
	await _settle(390)  # drill time + stall + margin
	TurnController._switching = false
	print("2 jackhammer/soil: victim at %s v=%s"
			% [str(drill_victim.global_position), str(drill_victim.velocity)])
	_landed_on_base(drill_victim, "jackhammer/soil", WALL_X0 + 80.0)
	await _clear_level()

	# ---- 3: running jackhammer shoves a victim into the INDESTRUCTIBLE
	# landmass side (x 1176..1624, top y=128 — flat left face)
	_base()
	_ground(IndestructibleScript, Vector2(1400.0, 352.0),
			Vector2(448.0, 448.0))
	var mass_wielder := _figure(Vector2(950.0, STAND_Y), false, "mass-wielder")
	var mass_victim := _figure(Vector2(1010.0, STAND_Y), true, "mass-victim")
	mass_wielder.set("view_angle", 0.0)
	await _settle(45)
	_clear_gates()
	_weapon(mass_wielder).call("_start_jackhammer", 1.0)
	TurnController._switching = true
	await _settle(390)
	TurnController._switching = false
	print("3 jackhammer/landmass: victim at %s v=%s"
			% [str(mass_victim.global_position), str(mass_victim.velocity)])
	_landed_on_base(mass_victim, "jackhammer/landmass", 1240.0)
	await _clear_level()

	# ---- 4: the support rule's wall rejection, as a unit check — a
	# contact whose normal is exactly perpendicular to gravity (a
	# vertical wall) is NOT support, however tiny the noise in the
	# gravity vector (Stats.FLOOR_SUPPORT_EPS > 0 swallows it).
	var grav := Vector2(0.000001, 1.0)  # real LevelTerrain noise
	_check(Vector2(-1.0, 0.0).dot(-grav) <= Stats.FLOOR_SUPPORT_EPS,
			"a vertical wall contact must not count as support")

	if failures > 0:
		push_error("issue #746 test: %d check(s) failed" % failures)
		get_tree().quit(1)
		return
	print("issue #746 test: all checks passed")
	get_tree().quit(0)
