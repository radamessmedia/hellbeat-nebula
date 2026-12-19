@tool
extends RefCounted
## Built-in vector art for every sprite slot.
## Used two ways:
##   1. As the fallback when assets/sprites/<name>.png is missing.
##   2. By scripts/dev/bake_assets.gd to write the default PNGs you can then edit.
## Every part is drawn around its anchor point at (0, 0).

## name -> [canvas size, anchor inside the canvas, what it is]
const PARTS := {
	"boss_body": [Vector2(400, 250), Vector2(200, 150), "Boss dome + jaw. Anchor = boss centre (the eye sits here)."],
	"boss_tentacle": [Vector2(40, 150), Vector2(20, 4), "One tentacle, hangs down from its top-centre anchor. Drawn 7x, swaying."],
	"boss_arm": [Vector2(100, 26), Vector2(0, 13), "Arm segment, left-centre anchor, stretched shoulder->elbow and elbow->claw."],
	"boss_claw": [Vector2(90, 96), Vector2(45, 30), "Left claw (mirrored for the right). Anchor = where bullets come out."],
	"boss_mouth": [Vector2(120, 80), Vector2(60, 40), "Fully open mouth. Squashed vertically when closed."],
	"boss_eye": [Vector2(104, 104), Vector2(52, 52), "Eyeball without pupil. Turns red while a laser charges."],
	"boss_pupil": [Vector2(20, 50), Vector2(10, 25), "Pupil, follows the player."],
	"ship": [Vector2(40, 40), Vector2(20, 20), "Player ship (without flame). Hitbox is the centre."],
	"ship_flame": [Vector2(14, 28), Vector2(7, 0), "Engine flame, top-centre anchor, flickers to the beat."],
	"bullet_kick": [Vector2(64, 64), Vector2(32, 32), "Kick drum projectile (incl. glow)."],
	"bullet_snare": [Vector2(64, 64), Vector2(32, 32), "Snare projectile."],
	"bullet_tom": [Vector2(64, 64), Vector2(32, 32), "Tom projectile."],
	"bullet_crash": [Vector2(64, 64), Vector2(32, 32), "Cymbal ring projectile."],
	"bullet_lead": [Vector2(32, 32), Vector2(16, 16), "Lead melody bullet."],
	"bullet_lead2": [Vector2(32, 32), Vector2(16, 16), "Lead bullet in spiral sections."],
	"bullet_harmony": [Vector2(32, 32), Vector2(16, 16), "Bullet for other melodic parts."],
	"bullet_player": [Vector2(32, 32), Vector2(16, 16), "Your shots (sprite style only; energy style uses the shader)."],
	"bullet_power": [Vector2(32, 32), Vector2(16, 16), "Your power shots (16+ on-beat streak; sprite style only)."],
	"minion": [Vector2(64, 64), Vector2(32, 28), "Little alien minion. Anchor = its centre / hitbox."],
	"pickup_rate": [Vector2(36, 36), Vector2(18, 18), "Weapon drop: fire on finer notes (1/4 -> 1/8 -> 1/16 -> 1/32)."],
	"pickup_power": [Vector2(36, 36), Vector2(18, 18), "Weapon drop: stronger shots."],
	"pickup_split": [Vector2(36, 36), Vector2(18, 18), "Weapon drop: shot splitter (1 -> 3 -> 5)."],
	"pickup_speed": [Vector2(36, 36), Vector2(18, 18), "Weapon drop: faster shots."],
	"pickup_pierce": [Vector2(36, 36), Vector2(18, 18), "Weapon drop: shots pierce through minions."],
	"laser": [Vector2(64, 40), Vector2(0, 20), "Laser beam slice: x = along the beam (stretched), y = across."],
	"laser_warning": [Vector2(64, 8), Vector2(0, 4), "Telegraph line shown before a laser fires."],
	"spark": [Vector2(8, 8), Vector2(4, 4), "Particle (white, tinted by code)."],
	"star": [Vector2(8, 8), Vector2(4, 4), "Background star (white, tinted/scaled by depth)."],
	"power_speed": [Vector2(60, 28), Vector2(30, 14), "SPEED power-up note."],
	"power_hp": [Vector2(60, 28), Vector2(30, 14), "HP power-up note."],
	"power_shield": [Vector2(60, 28), Vector2(30, 14), "SHIELD power-up note."],
	"power_regen": [Vector2(60, 28), Vector2(30, 14), "REGEN power-up note."],
	"phrase_note": [Vector2(60, 28), Vector2(30, 14), "Gold combo-phrase note (hit the whole run for an overdrive special)."],
	"lane_pad": [Vector2(52, 52), Vector2(26, 26), "Hit-line key pad (white, tinted when pressed)."],
}

const SKIN := Color(0.20, 0.07, 0.30)
const SKIN_HI := Color(0.42, 0.14, 0.55)
const GLOW := Color(1.0, 0.25, 0.65)
const ACID := Color(0.55, 1.0, 0.35)
const BULLET_COLORS := {
	"bullet_kick": Color(1.0, 0.45, 0.1), "bullet_snare": Color(1.0, 0.2, 0.25),
	"bullet_tom": Color(1.0, 0.6, 0.15), "bullet_crash": Color(1.0, 0.85, 0.2),
	"bullet_lead": Color(0.35, 0.95, 1.0), "bullet_lead2": Color(1.0, 0.4, 0.95),
	"bullet_harmony": Color(0.75, 0.6, 1.0),
	"bullet_player": Color(0.5, 1.0, 0.85),
	"bullet_power": Color(1.0, 0.85, 0.3),
}
const PICKUP_COLORS := {
	"pickup_rate": Color(0.5, 1.0, 0.85), "pickup_power": Color(1.0, 0.45, 0.3),
	"pickup_split": Color(1.0, 0.85, 0.3), "pickup_speed": Color(0.45, 0.75, 1.0),
	"pickup_pierce": Color(0.9, 0.5, 1.0),
}
const PICKUP_LABELS := {"pickup_rate": "R", "pickup_power": "P", "pickup_split": "S", "pickup_speed": "V", "pickup_pierce": "X"}
const POWER_COLORS := {
	"power_speed": Color(1.0, 0.85, 0.2), "power_hp": Color(0.35, 1.0, 0.45),
	"power_shield": Color(0.35, 0.65, 1.0), "power_regen": Color(1.0, 0.4, 0.8),
}
const POWER_LABELS := {"power_speed": "SPD", "power_hp": "HP", "power_shield": "DEF", "power_regen": "REG"}


static func ellipse(c: Vector2, rx: float, ry: float, n := 40, a0 := 0.0, a1 := TAU) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


static func draw(ci: CanvasItem, name: String) -> void:
	if name.begins_with("bullet_"):
		_bullet(ci, name)
		return
	if name.begins_with("power_"):
		_power(ci, name)
		return
	if name.begins_with("pickup_"):
		_pickup(ci, name)
		return
	if name == "minion":
		_minion(ci)
		return
	match name:
		"boss_body":
			_boss_body(ci)
		"boss_tentacle":
			for s in 13:
				var f0 := float(s) / 13.0
				var f1 := float(s + 1) / 13.0
				var p0 := Vector2(sin(f0 * 4.0) * 6.0 * f0, f0 * 140.0)
				var p1 := Vector2(sin(f1 * 4.0) * 6.0 * f1, f1 * 140.0)
				ci.draw_line(p0, p1, SKIN.lerp(GLOW, f0 * 0.7), lerpf(13.0, 3.0, f0))
			ci.draw_circle(Vector2(sin(4.0) * 6.0, 140.0), 3.5, Color(GLOW, 0.85))
		"boss_arm":
			ci.draw_rect(Rect2(0, -9, 100, 18), SKIN)
			ci.draw_line(Vector2(0, -5), Vector2(100, -5), SKIN_HI, 3.0)
			ci.draw_circle(Vector2(4, 0), 12.0, SKIN_HI)
		"boss_claw":
			for k in [-1.0, 1.0]:
				ci.draw_colored_polygon(PackedVector2Array([Vector2(k * 4, 0), Vector2(k * 19, -6), Vector2(k * 22, 26), Vector2(k * 6, 60), Vector2(k * 9, 28)]), SKIN_HI)
			ci.draw_circle(Vector2(0, -8), 18.0, SKIN)
			ci.draw_circle(Vector2.ZERO, 16.0, Color(0.1, 0.9, 1.0, 0.35))
			ci.draw_circle(Vector2.ZERO, 8.0, Color(0.7, 1.0, 1.0))
		"boss_mouth":
			ci.draw_colored_polygon(ellipse(Vector2.ZERO, 54, 34, 28), Color(0.05, 0.0, 0.05))
			ci.draw_colored_polygon(ellipse(Vector2.ZERO, 30, 20, 16), Color(GLOW, 0.75))
			for i in 7:
				var x := -42.0 + i * 14.0
				ci.draw_colored_polygon(PackedVector2Array([Vector2(x - 5, -30), Vector2(x, -19), Vector2(x + 5, -30)]), Color(0.95, 0.92, 0.8))
				ci.draw_colored_polygon(PackedVector2Array([Vector2(x - 5, 30), Vector2(x, 20), Vector2(x + 5, 30)]), Color(0.95, 0.92, 0.8))
		"boss_eye":
			ci.draw_circle(Vector2.ZERO, 50.0, Color(GLOW, 0.18))
			ci.draw_circle(Vector2.ZERO, 40.0, Color(0.06, 0.0, 0.08))
			ci.draw_circle(Vector2.ZERO, 35.0, Color(1.0, 0.85, 0.2))
			ci.draw_circle(Vector2.ZERO, 22.0, Color(1.0, 0.65, 0.15))
			ci.draw_circle(Vector2(-13, -14), 5.0, Color(1, 1, 1, 0.8))
		"boss_pupil":
			ci.draw_colored_polygon(ellipse(Vector2.ZERO, 8.0, 23.0, 20), Color(0.05, 0.0, 0.05))
		"ship":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(0, -16), Vector2(-14, 10), Vector2(-5, 7), Vector2(0, 10), Vector2(5, 7), Vector2(14, 10)]), Color(0.55, 0.9, 1.0))
			ci.draw_colored_polygon(PackedVector2Array([Vector2(0, -16), Vector2(-4, 4), Vector2(0, 7), Vector2(4, 4)]), Color(0.2, 0.45, 0.8))
			ci.draw_colored_polygon(PackedVector2Array([Vector2(-14, 10), Vector2(-17, 2), Vector2(-11, 5)]), Color(1.0, 0.35, 0.55))
			ci.draw_colored_polygon(PackedVector2Array([Vector2(14, 10), Vector2(17, 2), Vector2(11, 5)]), Color(1.0, 0.35, 0.55))
			ci.draw_circle(Vector2(0, -3), 2.5, Color(1, 1, 1))
		"ship_flame":
			ci.draw_colored_polygon(PackedVector2Array([Vector2(-6, 0), Vector2(0, 26), Vector2(6, 0)]), Color(1.0, 0.6, 0.15, 0.9))
			ci.draw_colored_polygon(PackedVector2Array([Vector2(-3, 0), Vector2(0, 15), Vector2(3, 0)]), Color(1, 1, 0.7))
		"laser":
			ci.draw_rect(Rect2(0, -20, 64, 40), Color(1.0, 0.1, 0.45, 0.25))
			ci.draw_rect(Rect2(0, -9, 64, 18), Color(1.0, 0.3, 0.6, 0.9))
			ci.draw_rect(Rect2(0, -3, 64, 6), Color(1.0, 0.94, 0.98))
		"laser_warning":
			ci.draw_rect(Rect2(0, -4, 64, 8), Color(1.0, 0.2, 0.5, 0.35))
			ci.draw_rect(Rect2(0, -1.5, 64, 3), Color(1.0, 0.35, 0.6, 0.9))
		"spark", "star":
			ci.draw_circle(Vector2.ZERO, 4.0, Color(1, 1, 1, 0.35))
			ci.draw_circle(Vector2.ZERO, 2.4, Color(1, 1, 1))
		"phrase_note":
			var gold := Color(1.0, 0.82, 0.29)
			var r := Rect2(-29, -13, 58, 26)
			ci.draw_rect(r, gold.darkened(0.6))
			ci.draw_rect(r, gold, false, 2.5)
			ci.draw_colored_polygon(PackedVector2Array([Vector2(0, -9), Vector2(9, 0), Vector2(0, 9), Vector2(-9, 0)]), gold)
			ci.draw_colored_polygon(PackedVector2Array([Vector2(0, -4), Vector2(4, 0), Vector2(0, 4), Vector2(-4, 0)]), Color(1, 1, 0.9))
		"lane_pad":
			ci.draw_circle(Vector2.ZERO, 23.0, Color(0.1, 0.05, 0.2))
			ci.draw_arc(Vector2.ZERO, 23.0, 0, TAU, 40, Color(1, 1, 1, 0.85), 3.0)


static func _boss_body(ci: CanvasItem) -> void:
	ci.draw_colored_polygon(ellipse(Vector2(0, -10), 175, 100), SKIN)
	ci.draw_colored_polygon(ellipse(Vector2(0, -30), 150, 70), SKIN_HI.darkened(0.35))
	# ridge plates along the top of the dome
	for i in 5:
		var a := lerpf(PI + 0.35, TAU - 0.35, float(i) / 4.0)
		var p := Vector2(cos(a) * 150.0, sin(a) * 80.0 - 10.0)
		ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-16, 6), p + Vector2(0, -32), p + Vector2(16, 6)]), SKIN_HI)
	for i in 10:
		var a := float(i) / 10.0 * TAU + 0.3
		var p := Vector2(cos(a) * 125.0, sin(a) * 55.0 - 10.0)
		ci.draw_circle(p, 6.0, Color(ACID, 0.3))
		ci.draw_circle(p, 3.5, ACID)
	# jaw
	ci.draw_colored_polygon(ellipse(Vector2(0, 62), 72, 28), SKIN)
	ci.draw_colored_polygon(ellipse(Vector2(0, 56), 60, 16), SKIN_HI.darkened(0.45))


static func _bullet(ci: CanvasItem, name: String) -> void:
	var c: Color = BULLET_COLORS.get(name, Color.WHITE)
	var big := name in ["bullet_kick", "bullet_snare", "bullet_tom", "bullet_crash"]
	var r := 32.0 if big else 16.0
	var core := r / 1.75
	ci.draw_circle(Vector2.ZERO, r, Color(c, 0.12))
	ci.draw_circle(Vector2.ZERO, r * 0.8, Color(c, 0.22))
	ci.draw_circle(Vector2.ZERO, core, c)
	ci.draw_circle(Vector2.ZERO, core * 0.5, Color(1, 1, 1, 0.92))
	if name == "bullet_crash":
		ci.draw_arc(Vector2.ZERO, core * 0.75, 0, TAU, 24, Color(1, 1, 1, 0.6), 2.0)


static func _power(ci: CanvasItem, name: String) -> void:
	var col: Color = POWER_COLORS.get(name, Color.WHITE)
	var r := Rect2(-29, -13, 58, 26)
	ci.draw_rect(r, col.darkened(0.55))
	ci.draw_rect(r, col, false, 2.5)
	var font := ThemeDB.fallback_font
	ci.draw_string(font, Vector2(-29, 6), POWER_LABELS.get(name, "?"), HORIZONTAL_ALIGNMENT_CENTER, 58, 15, Color.WHITE)


static func _minion(ci: CanvasItem) -> void:
	# a pocket-sized version of the boss
	for i in 3:
		var x := -10.0 + i * 10.0
		for sgm in 5:
			var f0 := float(sgm) / 5.0
			var f1 := float(sgm + 1) / 5.0
			ci.draw_line(Vector2(x + sin(f0 * 3.0 + i) * 3.0 * f0, 8 + f0 * 22.0), Vector2(x + sin(f1 * 3.0 + i) * 3.0 * f1, 8 + f1 * 22.0),
				SKIN.lerp(GLOW, f0), lerpf(5.0, 1.5, f0))
	for side in [-1.0, 1.0]:
		ci.draw_line(Vector2(side * 16, 0), Vector2(side * 26, 10), SKIN_HI, 4.0)
		ci.draw_circle(Vector2(side * 26, 11), 3.5, Color(0.6, 1.0, 1.0))
	ci.draw_colored_polygon(ellipse(Vector2(0, -2), 20, 13), SKIN)
	ci.draw_colored_polygon(ellipse(Vector2(0, -6), 16, 7), SKIN_HI.darkened(0.3))
	for i in 3:
		var a := lerpf(PI + 0.6, TAU - 0.6, float(i) / 2.0)
		var p := Vector2(cos(a) * 17.0, sin(a) * 11.0 - 2.0)
		ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-3, 2), p + Vector2(0, -8), p + Vector2(3, 2)]), SKIN_HI)
	ci.draw_circle(Vector2(0, 0), 7.5, Color(0.06, 0.0, 0.08))
	ci.draw_circle(Vector2(0, 0), 6.0, Color(1.0, 0.85, 0.2))
	ci.draw_colored_polygon(ellipse(Vector2(0, 0.5), 1.8, 4.5, 12), Color(0.05, 0.0, 0.05))
	ci.draw_circle(Vector2(-3.5, 5.5), 1.4, ACID)
	ci.draw_circle(Vector2(3.5, 5.5), 1.4, ACID)


static func _pickup(ci: CanvasItem, name: String) -> void:
	var c: Color = PICKUP_COLORS.get(name, Color.WHITE)
	ci.draw_circle(Vector2.ZERO, 17.0, Color(c, 0.2))
	var hexa := PackedVector2Array()
	for i in 6:
		var a := float(i) / 6.0 * TAU + PI / 6.0
		hexa.append(Vector2(cos(a), sin(a)) * 13.0)
	ci.draw_colored_polygon(hexa, c.darkened(0.55))
	hexa.append(hexa[0])
	ci.draw_polyline(hexa, c, 2.0)
	ci.draw_string(ThemeDB.fallback_font, Vector2(-13, 6), PICKUP_LABELS.get(name, "?"), HORIZONTAL_ALIGNMENT_CENTER, 26, 16, Color.WHITE)
