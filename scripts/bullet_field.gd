extends Node2D
## All projectiles, lasers and sparks (packed arrays, one draw pass) + the pattern logic.
##
## Pattern rules (deterministic, and locked to the song's beat position):
##   DRUMS (big, fast)  kick  -> one orb aimed at the ship (Hard: 3-way)
##                      snare -> both claws: one at the ship, one at its mirror image
##                      tom   -> fan whose angle follows the tom's pitch
##                      crash -> ring of 12, rotated 7.5 deg more on every beat
##   BASS  (lasers)     from the eye; pitch = angle, sides alternate L/R,
##                      long notes sweep inward. Telegraphed N beats ahead (gameplay.json).
##   MELODY (bullets)   lead voice changes pattern every 8 bars:
##                        Mirror - pair mirrored around the centre, pitch class = spread
##                        Spiral - claws rotate opposite ways; rotation = 45 deg per beat
##                        Fan    - aimed fan, pitch = width
##                      other voices: "rotor" from the claws, 90 deg per beat, mirrored
## Look: theme.json "bullet_style" / "laser_style":
##   "energy" (default) -> assets/shaders/energy_bullet.gdshader / energy_laser.gdshader,
##                         colours from theme.json "energy_colors" / "laser_colors", knobs in "energy_fx"
##   "sprite"           -> the PNGs bullet_kick/snare/tom/crash/lead/lead2/harmony, laser, laser_warning

signal player_hit(amount: float, kind: String)
signal grazed

const ProceduralArt = preload("res://scripts/procedural_art.gd")
const FIELD := Rect2(0, 0, 860, 720)
const KINDS := ["bullet_kick", "bullet_snare", "bullet_tom", "bullet_crash", "bullet_lead", "bullet_lead2", "bullet_harmony", "bullet_player", "bullet_power"]
enum { K_KICK, K_SNARE, K_TOM, K_CRASH, K_LEAD, K_LEAD2, K_HARM, K_PLAYER, K_POWER }

var boss: Node2D
var player: Node2D
var weapon: Node2D          # its shots are drawn here with the same energy shader

var speed_mult := 1.0
var melody_gap := 0.11
var damage_mult := 1.0
var warn_beats := 1.5
var laser_warn := 0.6
var hard_extras := false
var spb := 0.5               # seconds per beat
var beat := 0.0              # song position in beats (set by the game)
var now := 0.0               # song time in seconds
var level := 1.0             # loudness level of the current shot's bar (0..1), set per event
var _speed_quiet := 0.85
var _speed_loud := 1.12
var _extra_above := 0.72

var bass_lo := 28
var bass_hi := 52

var b_pos := PackedVector2Array()
var b_vel := PackedVector2Array()
var b_rad := PackedFloat32Array()
var b_kind := PackedByteArray()
var b_dmg := PackedFloat32Array()
var b_graze := PackedByteArray()
var b_tag := PackedByteArray()      # 1 = Meteor Rain orb
var b_seed := PackedFloat32Array()
var lasers: Array = []        # {a0, a1, warn, start, end, width, dmg}
var p_pos := PackedVector2Array()
var p_vel := PackedVector2Array()
var p_life := PackedFloat32Array()
var p_col := PackedColorArray()

var _bass_count := 0
var _last_voice_t := {}
var _dmg := {}
var _radius := PackedFloat32Array()
var _fallback_col := []

const ENERGY_QUAD := 8.0          # bullet quad width in core radii (matches the shader)
var energy_bullets := true
var energy_lasers := true
var _bullet_layer: Node2D
var _laser_layer: Node2D
var _white: Texture2D


func _ready() -> void:
	energy_bullets = String(Assets.theme_cfg.get("bullet_style", "energy")) == "energy"
	energy_lasers = String(Assets.theme_cfg.get("laser_style", "energy")) == "energy"
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	_white = ImageTexture.create_from_image(img)
	var fx: Dictionary = Assets.theme_cfg.get("energy_fx", {})
	if energy_lasers:
		_laser_layer = Node2D.new()
		_laser_layer.show_behind_parent = true
		var m := ShaderMaterial.new()
		m.shader = load("res://assets/shaders/energy_laser.gdshader")
		var lc: Dictionary = Assets.theme_cfg.get("laser_colors", {})
		for k in ["core_color", "inner_color", "outer_color", "warn_color"]:
			if lc.has(k):
				m.set_shader_parameter(k, Color.html(lc[k]))
		m.set_shader_parameter("flow_speed", float(fx.get("laser_flow_speed", 1.0)))
		m.set_shader_parameter("sparks", float(fx.get("laser_sparks", 1.0)))
		m.set_shader_parameter("glow", float(fx.get("laser_glow", 1.0)))
		_laser_layer.material = m
		_laser_layer.draw.connect(_draw_energy_lasers)
		add_child(_laser_layer)
	if energy_bullets:
		_bullet_layer = Node2D.new()
		var m2 := ShaderMaterial.new()
		m2.shader = load("res://assets/shaders/energy_bullet.gdshader")
		m2.set_shader_parameter("palette", _make_palette())
		m2.set_shader_parameter("quad_scale", ENERGY_QUAD)
		for k in ["glow", "halo_falloff", "motes", "mote_brightness", "mote_size_px", "flicker", "wobble"]:
			if fx.has(k):
				m2.set_shader_parameter(k, float(fx[k]))
		_bullet_layer.material = m2
		_bullet_layer.draw.connect(_draw_energy_bullets)
		add_child(_bullet_layer)


## 7x3 texture: column = bullet type, rows = inner / mid / outer colour.
func _make_palette() -> Texture2D:
	var ec: Dictionary = Assets.theme_cfg.get("energy_colors", {})
	var img := Image.create(KINDS.size(), 3, false, Image.FORMAT_RGBA8)
	for k in KINDS.size():
		var cols: Array = ec.get(KINDS[k], ["#ffffff", "#ff80ff", "#8020ff"])
		for row in 3:
			img.set_pixel(k, row, Color.html(cols[mini(row, cols.size() - 1)]))
	return ImageTexture.create_from_image(img)


func setup(level: int, bpm: float) -> void:
	var d: Dictionary = Assets.diff(level)
	var sync: Dictionary = Assets.gameplay.sync
	var tempo := 1.0
	if sync.get("scale_bullet_speed_with_bpm", true):
		tempo = clampf(sqrt(bpm / float(sync.get("reference_bpm", 130.0))), 0.85, 1.25)
	speed_mult = float(d.bullet_speed) * tempo
	melody_gap = float(d.get("melody_min_gap", 0.02))   # the note grid does the real thinning now
	damage_mult = float(d.damage)
	warn_beats = float(d.laser_warning_beats)
	hard_extras = bool(d.extra_shots)
	var dyn: Dictionary = Assets.gameplay.get("dynamics", {})
	_speed_quiet = float(dyn.get("speed_quiet", 0.85))
	_speed_loud = float(dyn.get("speed_loud", 1.12))
	_extra_above = float(dyn.get("extra_shots_above", 0.72))
	spb = 60.0 / maxf(bpm, 30.0)
	laser_warn = clampf(warn_beats * spb, 0.3, 1.3)
	_dmg = Assets.gameplay.damage
	_radius.clear()
	for k in KINDS:
		_radius.append(Assets.size(k))
	_fallback_col = [Color(1.0, 0.45, 0.1), Color(1.0, 0.2, 0.25), Color(1.0, 0.6, 0.15), Color(1.0, 0.85, 0.2),
		Color(0.35, 0.95, 1.0), Color(1.0, 0.4, 0.95), Color(0.75, 0.6, 1.0), Color(0.5, 1.0, 0.85), Color(1.0, 0.85, 0.3)]


func clear_all() -> void:
	b_pos.clear(); b_vel.clear(); b_rad.clear(); b_kind.clear(); b_dmg.clear(); b_graze.clear(); b_seed.clear(); b_tag.clear()
	lasers.clear()


# ---------------------------------------------------------------- firing
func fire(ev: Dictionary, beat_index: int, section := -1) -> void:
	level = float(ev.get("level", 1.0))
	match int(ev.type):
		0:
			_fire_drum(ev, beat_index)
		2:
			_fire_melody(ev, beat_index, section)


## Generic spawn used by minions and specials.
func spawn(p: Vector2, angle_deg: float, speed: float, kind_name: String, dmg: float) -> void:
	_spawn(p, angle_deg, speed, maxi(0, KINDS.find(kind_name)), dmg)


func _spawn(p: Vector2, angle_deg: float, speed: float, kind: int, dmg: float) -> void:
	b_pos.append(p)
	b_vel.append(Vector2.RIGHT.rotated(deg_to_rad(angle_deg)) * speed * speed_mult * lerpf(_speed_quiet, _speed_loud, level))
	b_rad.append(_radius[kind])
	b_kind.append(kind)
	b_dmg.append(dmg * damage_mult)
	b_graze.append(0)
	b_seed.append(randf())
	b_tag.append(0)


func _aim(from: Vector2, to: Vector2) -> float:
	return rad_to_deg((to - from).angle())


func _fire_drum(ev: Dictionary, beat_index: int) -> void:
	var mouth: Vector2 = boss.emitter("mouth")
	match String(ev.kind):
		"kick":
			var a := _aim(mouth, player.position)
			var dm: float = _dmg.kick
			_spawn(mouth, a, 390.0, K_KICK, dm)
			if hard_extras and level >= _extra_above:
				_spawn(mouth, a - 14.0, 390.0, K_KICK, dm)
				_spawn(mouth, a + 14.0, 390.0, K_KICK, dm)
			boss.flash("mouth")
		"snare":
			var l: Vector2 = boss.emitter("claw_l")
			var r: Vector2 = boss.emitter("claw_r")
			var mirror := Vector2(FIELD.size.x - player.position.x, player.position.y)
			_spawn(l, _aim(l, player.position), 350.0, K_SNARE, _dmg.snare)
			_spawn(r, _aim(r, mirror), 350.0, K_SNARE, _dmg.snare)
			boss.flash("claw_l"); boss.flash("claw_r")
		"tom":
			var center := 90.0 + (clampf((ev.pitch - 41) / 9.0, 0.0, 1.0) - 0.5) * 80.0
			var offs := [-13.0, 0.0, 13.0] if hard_extras and level >= _extra_above else ([0.0] if melody_gap > 0.15 else [-7.0, 7.0])
			for k in offs:
				_spawn(mouth, center + k, 320.0, K_TOM, _dmg.tom)
			boss.flash("mouth", 0.7)
		"crash":
			var rot := float(beat_index % 8) * 7.5
			for k in 12:
				_spawn(mouth, rot + k * 30.0, 230.0, K_CRASH, _dmg.crash)
			boss.flash("mouth")


func _fire_melody(ev: Dictionary, beat_index: int, section := -1) -> void:
	var voice: int = ev.voice
	var last: float = _last_voice_t.get(voice, -10.0)
	if ev.t - last < melody_gap:
		return
	_last_voice_t[voice] = ev.t
	var pc := float(int(ev.pitch) % 12) / 11.0
	var spd := 150.0 + float(ev.vel) * 80.0
	var bt: float = (ev.t - now) / spb + beat   # beat position of the note itself
	if voice == 0:
		# pattern changes with the song's sections (structure analysis); fallback every 8 bars
		var mode := (section if section >= 0 else beat_index / 32) % 3
		var mouth: Vector2 = boss.emitter("mouth")
		match mode:
			0:  # Mirror
				var a := 16.0 + pc * 54.0
				_spawn(mouth, 90.0 - a, spd, K_LEAD, _dmg.bullet)
				_spawn(mouth, 90.0 + a, spd, K_LEAD, _dmg.bullet)
				if hard_extras and level >= _extra_above:
					_spawn(mouth, 90.0, spd * 1.1, K_LEAD, _dmg.bullet)
				boss.flash("mouth", 0.4)
			1:  # Spiral: angle advances 45 deg per beat -> rotation speed follows the tempo
				var a := 90.0 + 65.0 * sin(deg_to_rad(bt * 45.0 + pc * 30.0))
				_spawn(boss.emitter("claw_l"), a, spd, K_LEAD2, _dmg.bullet)
				_spawn(boss.emitter("claw_r"), 180.0 - a, spd, K_LEAD2, _dmg.bullet)
				boss.flash("claw_l", 0.5); boss.flash("claw_r", 0.5)
			2:  # Aimed fan, width from pitch
				var base := _aim(mouth, player.position)
				var n := 3 if int(ev.pitch) % 2 == 0 else 2
				var sp := 9.0 + pc * 12.0
				for k in n:
					_spawn(mouth, base + (k - (n - 1) * 0.5) * sp, spd * 1.1, K_LEAD, _dmg.bullet)
				boss.flash("mouth", 0.4)
	else:
		var a := 30.0 + fposmod(bt * 90.0 + voice * 37.0, 120.0)
		_spawn(boss.emitter("claw_l"), a, spd * 0.85, K_HARM, _dmg.harmony)
		_spawn(boss.emitter("claw_r"), 180.0 - a, spd * 0.85, K_HARM, _dmg.harmony)
		boss.flash("claw_l", 0.3); boss.flash("claw_r", 0.3)


## Called laser_warn seconds before the bass note.
func add_laser(ev: Dictionary) -> void:
	var side := 1.0 if _bass_count % 2 == 0 else -1.0
	_bass_count += 1
	var f := clampf(inverse_lerp(float(bass_lo), float(maxi(bass_hi, bass_lo + 1)), float(ev.pitch)), 0.0, 1.0)
	var off := lerpf(12.0, 50.0, f)
	var a0 := 90.0 + side * off
	var a1 := 90.0 + side * off * (0.45 if ev.dur > spb else 0.85)
	lasers.append({"a0": a0, "a1": a1, "warn": ev.t - laser_warn, "start": ev.t, "end": ev.t + ev.dur,
		"width": Assets.size("laser_width") * (0.8 + float(ev.vel) * 0.4), "dmg": float(_dmg.laser_per_second) * damage_mult})
	Assets.play("laser_charge", -8.0, 1.0, 0.1)


func _laser_angle(l: Dictionary, t: float) -> float:
	if t <= l.start:
		return l.a0
	var k := clampf((t - l.start) / maxf(0.01, l.end - l.start), 0.0, 1.0)
	return lerpf(l.a0, l.a1, k * k * (3.0 - 2.0 * k))


# ---------------------------------------------------------------- update
func update(delta: float) -> void:
	var pp: Vector2 = player.position
	var alive: bool = player.alive
	var hit_r: float = player.hitbox
	var bounds := FIELD.grow(40.0)
	var i := 0
	while i < b_pos.size():
		var p := b_pos[i] + b_vel[i] * delta
		b_pos[i] = p
		if not bounds.has_point(p):
			_remove_bullet(i)
			continue
		if alive:
			var d := p.distance_to(pp)
			var r := b_rad[i]
			if d < r * 0.72 + hit_r:
				if player.invuln <= 0.0:
					player_hit.emit(b_dmg[i], "rain" if b_tag[i] == 1 else "bullet")
					_burst(p, Assets.color("spark_hit"), 10)
					_remove_bullet(i)
					continue
			elif d < r + 20.0 and b_graze[i] == 0:
				b_graze[i] = 1
				grazed.emit()
				_burst(p.lerp(pp, 0.6), Assets.color("spark_graze"), 2)
		i += 1

	var charging := 0.0
	var j := 0
	while j < lasers.size():
		var l: Dictionary = lasers[j]
		var eye: Vector2 = boss.emitter(l.get("origin", "eye"))
		if now > l.end + 0.15:
			lasers.remove_at(j)
			continue
		if now < l.start:
			if l.get("origin", "eye") == "eye":
				charging = maxf(charging, 1.0 - (l.start - now) / maxf(0.01, l.start - l.warn))
		elif now <= l.end and alive:
			var dir := Vector2.RIGHT.rotated(deg_to_rad(_laser_angle(l, now)))
			var rel := pp - eye
			if rel.dot(dir) > 0.0 and absf(rel.cross(dir)) < l.width * 0.42 + hit_r:
				player_hit.emit(l.dmg * delta, "laser")
				if randf() < 0.5:
					_burst(pp, Assets.color("spark_hit"), 1)
		j += 1
	boss.eye_charge = charging

	var k := 0
	while k < p_pos.size():
		p_life[k] -= delta
		if p_life[k] <= 0.0:
			var last := p_pos.size() - 1
			p_pos[k] = p_pos[last]; p_vel[k] = p_vel[last]; p_life[k] = p_life[last]; p_col[k] = p_col[last]
			p_pos.resize(last); p_vel.resize(last); p_life.resize(last); p_col.resize(last)
			continue
		p_pos[k] += p_vel[k] * delta
		p_vel[k] *= 0.94
		k += 1
	queue_redraw()
	if _bullet_layer:
		_bullet_layer.queue_redraw()
	if _laser_layer:
		_laser_layer.queue_redraw()


func _remove_bullet(i: int) -> void:
	var last := b_pos.size() - 1
	b_pos[i] = b_pos[last]; b_vel[i] = b_vel[last]; b_rad[i] = b_rad[last]
	b_kind[i] = b_kind[last]; b_dmg[i] = b_dmg[last]; b_graze[i] = b_graze[last]; b_seed[i] = b_seed[last]; b_tag[i] = b_tag[last]
	b_pos.resize(last); b_vel.resize(last); b_rad.resize(last)
	b_kind.resize(last); b_dmg.resize(last); b_graze.resize(last); b_seed.resize(last); b_tag.resize(last)


func _burst(p: Vector2, c: Color, n: int) -> void:
	for i in n:
		p_pos.append(p)
		p_vel.append(Vector2.RIGHT.rotated(randf() * TAU) * randf_range(60.0, 260.0))
		p_life.append(randf_range(0.2, 0.5))
		p_col.append(c)


func burst(p: Vector2, c: Color, n: int) -> void:
	_burst(p, c, n)


# ---------------------------------------------------------------- draw
func _draw() -> void:
	if boss == null:
		return
	var eye: Vector2 = boss.emitter("eye")
	var tint := Assets.color("laser_tint")
	var beat8 := beat * 2.0 - floorf(beat * 2.0)   # blink on 8th notes
	for l in (lasers if not energy_lasers else []):
		eye = boss.emitter(l.get("origin", "eye"))
		var ang := deg_to_rad(_laser_angle(l, now))
		var base := Transform2D(ang, eye)
		draw_set_transform_matrix(base)
		if now < l.start:
			var k := clampf((now - l.warn) / maxf(0.01, l.start - l.warn), 0.0, 1.0)
			var blink := 0.55 + 0.45 * (1.0 - beat8)
			var h := 8.0 * (0.6 + k * 0.8)
			Assets.draw_slot_rect(self, "laser_warning", Rect2(0, -h * 0.5, 1500, h), Color(tint, (0.3 + 0.7 * k) * blink), base)
		else:
			var fade := 1.0
			if now > l.end:
				fade = clampf(1.0 - (now - l.end) / 0.15, 0.0, 1.0)
			var throb := 0.9 + 0.1 * (1.0 - beat8)
			var h: float = l.width * (40.0 / 18.0) * throb * fade
			Assets.draw_slot_rect(self, "laser", Rect2(0, -h * 0.5, 1500, h), Color(tint, fade), base)
			draw_circle(Vector2.ZERO, l.width * 1.1 * fade, Color(1.0, 0.7, 0.85, 0.8 * fade))
	draw_set_transform_matrix(Transform2D.IDENTITY)

	for kind in (range(KINDS.size()) if not energy_bullets else []):
		var slot: String = KINDS[kind]
		var t := Assets.tex(slot)
		var canvas: float = ProceduralArt.PARTS[slot][0].x
		var core_in_canvas := canvas * 0.5 / 1.75
		for i in b_pos.size():
			if b_kind[i] != kind:
				continue
			var sc := b_rad[i] / core_in_canvas
			if t:
				var sz := canvas * sc
				draw_texture_rect(t, Rect2(b_pos[i] - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), false)
			else:
				var c: Color = _fallback_col[kind]
				var r := b_rad[i]
				draw_circle(b_pos[i], r * 1.7, Color(c, 0.22))
				draw_circle(b_pos[i], r, c)
				draw_circle(b_pos[i], r * 0.5, Color(1, 1, 1, 0.9))
	if weapon and not energy_bullets:
		for sh in weapon.shots:
			var kind := K_POWER if int(sh.get("power", 0)) > 0 else K_PLAYER
			var pt := Assets.tex(KINDS[kind])
			var r: float = _radius[kind] * sh.scale
			if pt:
				draw_texture_rect(pt, Rect2(sh.pos - Vector2(r, r) * 1.75, Vector2(r, r) * 3.5), false)
			else:
				draw_circle(sh.pos, r * 1.6, Color(_fallback_col[kind], 0.25))
				draw_circle(sh.pos, r, _fallback_col[kind])
	var spark := Assets.tex("spark")
	for i in p_pos.size():
		var c := Color(p_col[i], clampf(p_life[i] * 3.0, 0.0, 1.0))
		if spark:
			draw_texture_rect(spark, Rect2(p_pos[i] - Vector2(4, 4), Vector2(8, 8)), false, c)
		else:
			draw_circle(p_pos[i], 1.8, c)


# ---------------------------------------------------------------- energy (shader) drawing
func _draw_energy_lasers() -> void:
	if boss == null:
		return
	for l in lasers:
		var eye: Vector2 = boss.emitter(l.get("origin", "eye"))
		var ang := deg_to_rad(_laser_angle(l, now))
		_laser_layer.draw_set_transform(eye, ang)
		var seed := fmod(float(l.start) * 0.37, 1.0)
		if now < l.start:
			var k := clampf((now - l.warn) / maxf(0.01, l.start - l.warn), 0.0, 1.0)
			var h := 10.0 + k * 6.0
			_laser_layer.draw_texture_rect(_white, Rect2(0, -h * 0.5, 1500, h), false, Color(0.0, k, seed, 1.0))
		else:
			var fade := 1.0
			if now > l.end:
				fade = clampf(1.0 - (now - l.end) / 0.15, 0.0, 1.0)
			var h: float = l.width * 3.2 * (0.6 + 0.4 * fade)
			_laser_layer.draw_texture_rect(_white, Rect2(0, -h * 0.5, 1500, h), false, Color(1.0, h * 0.5 / 100.0, seed, fade))
	_laser_layer.draw_set_transform(Vector2.ZERO)


func _draw_energy_bullets() -> void:
	if _radius.size() < KINDS.size():
		return   # not set up yet (still loading)
	if weapon:
		for sh in weapon.shots:
			var kind := K_POWER if int(sh.get("power", 0)) > 0 else K_PLAYER
			var r: float = _radius[kind] * sh.scale
			var sz := r * ENERGY_QUAD
			_bullet_layer.draw_texture_rect(_white, Rect2(sh.pos - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), false,
				Color((float(kind) + 0.5) / 16.0, sh.seed, r / 32.0, 1.0))
	for i in b_pos.size():
		var r := b_rad[i]
		var sz := r * ENERGY_QUAD
		var code := (float(b_kind[i]) + 0.5) / 16.0
		_bullet_layer.draw_texture_rect(_white, Rect2(b_pos[i] - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), false,
			Color(code, b_seed[i], r / 32.0, 1.0))


# ---------------------------------------------------------------- special attacks
## Lasers from any emitter, swept from a0 to a1 (degrees) between start and end.
func add_special_laser(origin: String, a0: float, a1: float, warn_t: float, start: float, end: float, width: float) -> void:
	lasers.append({"origin": origin, "a0": a0, "a1": a1, "warn": warn_t, "start": start, "end": end,
		"width": width, "dmg": float(_dmg.get("special_laser_per_second", 34.0)) * damage_mult})


## NOVA BLOOM: a ring per beat, rotated half a step each time; double ring on the last beat.
func special_nova(step: int, last: bool, count: int) -> void:
	var mouth: Vector2 = boss.emitter("mouth")
	var rot := (step % 2) * (180.0 / count)
	var dm: float = _dmg.get("special_orb", 10.0)
	for k in count:
		_spawn(mouth, rot + k * 360.0 / count, 200.0, K_CRASH, dm)
		if last:
			_spawn(mouth, rot + (k + 0.5) * 360.0 / count, 140.0, K_LEAD2, dm * 0.6)
	boss.flash("mouth")


## METEOR RAIN: rows of orbs fall from the top, each with one safe gap. Consecutive rows
## form a winding corridor: the gap starts above the ship and drifts at `speed_px` per second
## (well under the ship's speed), turning around every few rows and at the walls.
## Falling at the same speed, the corridor keeps its shape all the way down to the ship.
var rain_log: Array = []      # [time, gap x, fall speed] per row (used by the test bot)
var _rain_x := 430.0
var _rain_dir := 1.0

func special_rain(step: int, dt: float, gap_px: float, speed_px: float, zig_every: int, spacing: float, fall: float, jitter := 0.0) -> void:
	var half := gap_px * 0.5
	var lo := half + 16.0
	var hi := FIELD.size.x - half - 16.0
	if step == 0:
		_rain_x = clampf(player.position.x, lo, hi)
		_rain_dir = 1.0 if _rain_x < FIELD.size.x * 0.5 else -1.0   # head toward the open side
	else:
		if zig_every > 0 and step % zig_every == 0:
			# on harder settings a turn is sometimes skipped or comes early, so the route can't be memorised
			if randf() >= jitter * 0.5:
				_rain_dir = -_rain_dir
		elif jitter > 0.0 and randf() < jitter * 0.15:
			_rain_dir = -_rain_dir
		_rain_x += _rain_dir * speed_px * dt
		if _rain_x < lo or _rain_x > hi:
			_rain_x = clampf(_rain_x, lo, hi)
			_rain_dir = -_rain_dir
	rain_log.append([now, _rain_x, fall])
	var dm: float = _dmg.get("special_orb", 10.0)
	var off := fmod(step * spacing * 0.5, spacing)          # rows alternate offsets, so no straight lanes
	var x := off + spacing * 0.5
	while x < FIELD.size.x:
		if absf(x - _rain_x) > half:
			_spawn(Vector2(x, -12.0), 90.0, 0.0, K_KICK, dm)
			b_vel[b_vel.size() - 1] = Vector2(0, fall)
			b_tag[b_tag.size() - 1] = 1
		x += spacing


## SPIRAL STORM: n arms from the mouth, rotating a fixed angle per grid step.
func special_spiral(step: int, arms: int) -> void:
	var mouth: Vector2 = boss.emitter("mouth")
	var dm: float = _dmg.get("special_orb", 10.0) * 0.7
	for a in arms:
		_spawn(mouth, step * 17.0 + a * 360.0 / arms, 190.0, K_LEAD, dm)
		_spawn(mouth, -step * 17.0 + a * 360.0 / arms + 180.0 / arms, 160.0, K_LEAD2, dm)
	boss.flash("mouth", 0.6)
