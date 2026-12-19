@tool
extends Node2D

const ProceduralArt = preload("res://scripts/procedural_art.gd")
## The giant alien at the top. Built from replaceable sprite parts
## (boss_body, boss_tentacle, boss_arm, boss_claw, boss_mouth, boss_eye, boss_pupil)
## and animated by the song's beat position, so every motion is locked to the BPM:
##   body pulses on each beat, arms sway over 4 beats, tentacles wave over 2,
##   pupil squashes on the beat, mouth opens on drum shots.

const EMITTERS := {
	"eye": Vector2(0, 8),
	"mouth": Vector2(0, 70),
	"claw_l": Vector2(-238, 78),
	"claw_r": Vector2(238, 78),
}

var beat := 0.0             # song position in beats (set by the game)
var mouth_open := 0.0
var eye_charge := 0.0
var look_at_pos := Vector2(430, 600)
var flashes := {"eye": 0.0, "mouth": 0.0, "claw_l": 0.0, "claw_r": 0.0}
var hurt_flash := 0.0
var stagger := 0.0          # >0 while staggered (seconds left)
var special_glow := 0.0     # >0 while a special attack is announced/running


func hittable() -> bool:
	return true


## 0 = miss, 1 = body, 2 = eye (weak point)
func hit_zone(p: Vector2) -> int:
	var s := _scale()
	var local := (p - global_position - _bob()) / s
	if local.distance_to(EMITTERS.eye) < 34.0:
		return 2
	var e := (local - Vector2(0, -10)) / Vector2(175, 100)
	if e.length() < 1.0:
		return 1
	if local.distance_to(Vector2(0, 66)) < 60.0:
		return 1
	return 0


func _scale() -> float:
	return Assets.size("boss_scale") * (1.0 + pulse() * 0.035)


func pulse() -> float:
	if beat < 0.0:
		return 0.0
	var f := beat - floorf(beat)
	return pow(1.0 - f, 3.0)


func _bob() -> Vector2:
	return Vector2(0, sin(beat * PI * 0.5) * 4.0)


func _sway(name: String) -> Vector2:
	match name:
		"claw_l":
			return Vector2(sin(beat * PI * 0.5) * 12.0, cos(beat * PI) * 7.0)
		"claw_r":
			return Vector2(-sin(beat * PI * 0.5) * 12.0, cos(beat * PI + PI) * 7.0)
	return Vector2.ZERO


func emitter(name: String) -> Vector2:
	var s := _scale()
	return global_position + _bob() + (EMITTERS[name] + _sway(name)) * s


func flash(name: String, amount := 1.0) -> void:
	flashes[name] = maxf(flashes[name], amount)
	if name == "mouth":
		mouth_open = maxf(mouth_open, amount)


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		beat = Time.get_ticks_msec() / 1000.0 * 2.2   # animate the preview in the editor
	mouth_open = maxf(0.0, mouth_open - delta * 5.0)
	hurt_flash = maxf(0.0, hurt_flash - delta * 6.0)
	stagger = maxf(0.0, stagger - delta)
	for k in flashes:
		flashes[k] = maxf(0.0, flashes[k] - delta * 6.0)
	queue_redraw()


func _xf(pos: Vector2, rot := 0.0, sc := Vector2.ONE) -> void:
	draw_set_transform(pos, rot, sc)


func _draw() -> void:
	var s := _scale()
	var bob := _bob()
	if stagger > 0.0:
		bob += Vector2(randf_range(-4, 4), randf_range(-3, 3))
	var S := Vector2(s, s)
	if special_glow > 0.0:
		draw_circle(bob + Vector2(0, -10) * s, 230.0 * s, Color(Assets.color("warning"), 0.06 * special_glow))
		draw_circle(bob + Vector2(0, -10) * s, 190.0 * s, Color(Assets.color("warning"), 0.08 * special_glow))

	# tentacles (wave over 2 beats, staggered)
	for i in 7:
		var x := -150.0 + i * 50.0
		var rot := sin(beat * PI + i * 0.9) * 0.16
		_xf(bob + Vector2(x, 66) * s, rot, S)
		Assets.draw_slot(self, "boss_tentacle")

	# arms + claws
	for side in [-1.0, 1.0]:
		var name := "claw_l" if side < 0 else "claw_r"
		var claw: Vector2 = EMITTERS[name] + _sway(name)
		var shoulder := Vector2(side * 120.0, 20.0)
		var elbow := Vector2(side * 200.0, -10.0 + sin(beat * PI) * 6.0)
		_segment(bob, s, shoulder, elbow, 26.0)
		_segment(bob, s, elbow, claw, 20.0)
		var f: float = flashes[name]
		_xf(bob + claw * s, 0.0, Vector2(-side * s, s) * (1.0 + f * 0.15))
		Assets.draw_slot(self, "boss_claw")
		if f > 0.0:
			draw_circle(Vector2.ZERO, 18.0, Color(0.6, 1.0, 1.0, f * 0.5))

	# body
	_xf(bob, 0.0, S)
	Assets.draw_slot(self, "boss_body")

	# mouth
	_xf(bob + Vector2(0, 70) * s, 0.0, Vector2(s, s * (0.16 + 0.84 * mouth_open)))
	Assets.draw_slot(self, "boss_mouth")

	# eye + pupil
	var eye_pos := bob + EMITTERS.eye * s
	var charge := clampf(eye_charge, 0.0, 1.0)
	_xf(eye_pos, 0.0, S)
	Assets.draw_slot(self, "boss_eye", Color.WHITE.lerp(Color(1.0, 0.35, 0.4), charge))
	if charge > 0.0:
		draw_circle(Vector2.ZERO, 36.0, Color(1.0, 0.15, 0.3, charge * 0.45))
		draw_arc(Vector2.ZERO, 46.0 + charge * 6.0, 0, TAU, 40, Color(1.0, 0.3, 0.6, charge * 0.7), 3.0)
	var to_player := (look_at_pos - (global_position + eye_pos)).normalized()
	var squash := 1.0 - pulse() * 0.35
	_xf(eye_pos + to_player * 12.0 * s, 0.0, Vector2(s * (1.0 - charge * 0.4), s * squash))
	Assets.draw_slot(self, "boss_pupil")

	if hurt_flash > 0.0 or stagger > 0.0:
		_xf(bob, 0.0, S)
		var a := maxf(hurt_flash * 0.35, 0.25 if stagger > 0.0 and int(stagger * 12.0) % 2 == 0 else 0.0)
		draw_colored_polygon(ProceduralArt.ellipse(Vector2(0, -10), 178, 103), Color(1, 1, 1, a))
	if flashes.mouth > 0.0:
		_xf(bob + Vector2(0, 70) * s, 0.0, S)
		draw_circle(Vector2.ZERO, 26.0 * flashes.mouth, Color(1.0, 0.5, 0.8, flashes.mouth * 0.5))
	draw_set_transform(Vector2.ZERO)


func _segment(bob: Vector2, s: float, a: Vector2, b: Vector2, width: float) -> void:
	var d := b - a
	var base := Transform2D(d.angle(), Vector2(s, s), 0.0, bob + a * s)
	draw_set_transform_matrix(base)
	Assets.draw_slot_rect(self, "boss_arm", Rect2(0, -width * 0.5, d.length(), width), Color.WHITE, base)
	draw_set_transform_matrix(Transform2D.IDENTITY)
