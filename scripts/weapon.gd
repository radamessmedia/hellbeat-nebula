extends Node2D
## The ship's rhythm weapon. Press Space ON the song's grid to fire:
## level 0 = 1/4 notes, 1 = 1/8, 2 = 1/16, 3 = 1/32 (upgrades from minions raise it).
## An off-beat press doesn't fire and resets the combo; 8+ in a row = stronger shots.
## A ring around the ship closes in on the next grid point to help you lock in.

const ChartBuilder = preload("res://scripts/chart_builder.gd")
const RATE_NAMES := ["1/4", "1/8", "1/16", "1/32"]

signal fired(on_beat: bool)
signal boss_hit(amount: float, crit: bool, pos: Vector2)
signal minion_killed(pos: Vector2)
signal boss_burn(amount: float, pos: Vector2)      # overdrive laser damage (per frame)
signal purged(count: int)                          # overdrive purge cleared this many bullets
signal power_tier_up(tier: int)                    # every 16 on-beat shots in a row

var player: Node2D
var minions: Node2D
var boss: Node2D
var bullets: Node2D
var beats := PackedFloat32Array()
var beat := 0.0
var now := 0.0
var spb := 0.5

var levels := {"rate": 0, "power": 0, "split": 0, "speed": 0, "pierce": 0}
var shots: Array = []       # {pos, vel, dmg, scale, seed, pierce, hit: {}}
var combo := 0
var best_combo := 0
var on_beat_shots := 0
var off_beat_presses := 0
var window := 0.095
var _last_slot := -999999
var _ring_flash := 0.0
var _offbeat_flash := 0.0
var _cfg: Dictionary

# overdrive specials (earned by completing a gold combo phrase in the lane)
var _od: Dictionary
var od_laser_from := INF
var od_laser_until := -INF
var _nova_times: Array = []
var _purge_t := INF
var _purge_fx := 0.0
var _laser_layer: Node2D
var _white: Texture2D


func _ready() -> void:
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	_white = ImageTexture.create_from_image(img)
	_laser_layer = Node2D.new()
	_laser_layer.show_behind_parent = true
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/energy_laser.gdshader")
	var lc: Dictionary = Assets.theme_cfg.get("player_laser_colors", {})
	for k in lc:
		if not String(k).begins_with("_"):
			m.set_shader_parameter(k, Color.html(lc[k]))
	_laser_layer.material = m
	_laser_layer.draw.connect(_draw_od_laser)
	add_child(_laser_layer)


func setup(level: int) -> void:
	_od = Assets.gameplay.overdrive
	_cfg = Assets.gameplay.weapon
	levels.rate = int(_cfg.get("start_rate_level", 0))
	window = float(Assets.diff(level).get("fire_window_ms", 95.0)) / 1000.0


func is_maxed(kind: String) -> bool:
	return levels[kind] >= int(_cfg.max_levels.get(kind, 1))


func upgrade(kind: String) -> String:
	if is_maxed(kind):
		return ""
	levels[kind] += 1
	match kind:
		"rate":
			return "FIRE RATE  %s NOTES" % RATE_NAMES[levels.rate]
		"power":
			return "POWER  LV %d" % (levels.power + 1)
		"split":
			return "SPLIT  ×%d" % (1 + levels.split * 2)
		"speed":
			return "SHOT SPEED  LV %d" % (levels.speed + 1)
		"pierce":
			return "PIERCING SHOTS"
	return ""


func divisions() -> int:
	return [1, 2, 4, 8][clampi(levels.rate, 0, 3)]


## Total weapon upgrade levels collected (minions scale with this).
func upgrade_count() -> int:
	var n := 0
	for k in levels:
		n += int(levels[k])
	return n - int(_cfg.get("start_rate_level", 0))


## How much damage per second the weapon deals compared with a fresh one (power-shot streak
## not counted, so streaks stay a reward). Minion HP follows this.
func output_factor() -> float:
	var rate := float(divisions()) / float([1, 2, 4, 8][clampi(int(_cfg.get("start_rate_level", 0)), 0, 3)])
	var power: float = 1.0 + float(_cfg.power_per_level) * levels.power
	var split := pow(1.0 + levels.split * 2.0, 0.6)       # side shots only partly hit one target
	var pierce := 1.2 if levels.pierce > 0 else 1.0
	var speed: float = 1.0 + 0.1 * levels.speed
	return rate * power * split * pierce * speed


## Power-shot tier: +1 for every `power_shot_every` on-beat shots in a row (max 4).
func power_tier() -> int:
	return mini(combo / maxi(1, int(_cfg.get("power_shot_every", 16))), int(_cfg.get("power_shot_max_tier", 4)))


func damage() -> float:
	var d: float = float(_cfg.base_damage) * (1.0 + float(_cfg.power_per_level) * levels.power)
	return d * (1.0 + float(_cfg.get("power_shot_damage_per_tier", 0.5)) * power_tier())


## Called on every Space press. Fires only if close enough to a grid point.
func try_fire() -> bool:
	if not player.alive or beats.size() < 2:
		return false
	var div := divisions()
	var b := ChartBuilder.beat_at(beats, now)
	var slot := int(roundf(b * div))
	var tg := ChartBuilder.time_at(beats, float(slot) / div)
	var win := minf(window, 0.45 * spb / div)
	if absf(now - tg) <= win and slot != _last_slot:
		_last_slot = slot
		var before := power_tier()
		combo += 1
		best_combo = maxi(best_combo, combo)
		if power_tier() > before:
			power_tier_up.emit(power_tier())
			Assets.play("power_shot_up")
		on_beat_shots += 1
		_shoot()
		_ring_flash = 1.0
		Assets.play("player_shot", -10.0, 1.0, 0.02)
		fired.emit(true)
		return true
	combo = 0
	off_beat_presses += 1
	_offbeat_flash = 1.0
	Assets.play("offbeat", -8.0, 1.0, 0.05)
	fired.emit(false)
	return false


func _shoot() -> void:
	var n: int = 1 + levels.split * 2
	var spread := float(_cfg.split_spread_deg)
	var spd: float = float(_cfg.shot_speed) * (1.0 + float(_cfg.speed_per_level) * levels.speed)
	var dmg := damage()
	var tier := power_tier()
	var big: float = (1.0 + 0.12 * levels.power) * (1.0 + float(_cfg.get("power_shot_size_per_tier", 0.35)) * tier)
	var pierce_all: bool = tier >= int(_cfg.get("power_shot_pierce_tier", 3))
	for k in n:
		var a: float = -90.0 + (k - (n - 1) * 0.5) * spread
		shots.append({"pos": player.position + Vector2(0, -16), "vel": Vector2.RIGHT.rotated(deg_to_rad(a)) * spd,
			"dmg": dmg, "scale": big, "seed": randf(), "pierce": levels.pierce > 0 or pierce_all, "hit": {}, "power": tier})


## Schedules an overdrive special to start on the next beat.
func queue_overdrive(kind: String) -> void:
	var b0 := ceilf(beat + 0.05)
	match kind:
		"beat_laser":
			od_laser_from = ChartBuilder.time_at(beats, b0)
			od_laser_until = ChartBuilder.time_at(beats, b0 + float(_od.laser_beats))
		"pulse_nova":
			for k in int(_od.nova_beats):
				_nova_times.append(ChartBuilder.time_at(beats, b0 + k))
		"purge":
			_purge_t = ChartBuilder.time_at(beats, b0)


func laser_active() -> bool:
	return now >= od_laser_from and now < od_laser_until


func _run_overdrive(delta: float) -> void:
	# PULSE NOVA: a ring of shots from the ship on each beat
	while not _nova_times.is_empty() and now >= _nova_times[0]:
		_nova_times.pop_front()
		var n := int(_od.nova_count)
		var spd: float = float(_cfg.shot_speed) * 0.8
		var off := randf() * 360.0
		for k in n:
			var a := off + k * 360.0 / n
			shots.append({"pos": player.position, "vel": Vector2.RIGHT.rotated(deg_to_rad(a)) * spd,
				"dmg": damage(), "scale": 1.3, "seed": randf(), "pierce": true, "hit": {}})
		_ring_flash = 1.0
	# PURGE: every enemy bullet on screen is destroyed
	if now >= _purge_t:
		_purge_t = INF
		var count: int = bullets.b_pos.size()
		for i in count:
			if i % 3 == 0:
				bullets.burst(bullets.b_pos[i], Color(0.5, 1.0, 0.9), 2)
		bullets.b_pos.clear(); bullets.b_vel.clear(); bullets.b_rad.clear(); bullets.b_kind.clear()
		bullets.b_dmg.clear(); bullets.b_graze.clear(); bullets.b_seed.clear()
		_purge_fx = 1.0
		purged.emit(count)
	_purge_fx = maxf(0.0, _purge_fx - delta * 1.5)
	# BEAT LASER: a beam straight up from the ship
	if laser_active() and player.alive:
		var px: float = player.position.x
		var half: float = float(_od.laser_width) * 0.5
		var y := player.position.y - 20.0
		while y > 0.0:
			var zone: int = boss.hit_zone(Vector2(px, y))
			if zone > 0:
				var mult: float = float(Assets.gp("boss", "eye_crit_multiplier", 2.0)) if zone == 2 else 1.0
				boss_burn.emit(float(_od.laser_dps_boss) * mult * delta, Vector2(px, y))
				break
			y -= 10.0
		var mi := 0
		while mi < minions.minions.size():
			var m: Dictionary = minions.minions[mi]
			if absf(m.pos.x - px) < half + 16.0 and m.pos.y < player.position.y:
				if minions.damage(mi, float(_od.laser_dps_minion) * delta):
					minion_killed.emit(m.pos)
					continue
			mi += 1
		# the beam soaks up enemy bullets in its path
		var bi := 0
		while bi < bullets.b_pos.size():
			var bp: Vector2 = bullets.b_pos[bi]
			if absf(bp.x - px) < half + bullets.b_rad[bi] and bp.y < player.position.y:
				bullets.burst(bp, Color(0.5, 1.0, 0.9), 1)
				bullets._remove_bullet(bi)
				continue
			bi += 1
	_laser_layer.queue_redraw()


func _draw_od_laser() -> void:
	if not laser_active() or player == null:
		return
	var fade := clampf((od_laser_until - now) / 0.2, 0.0, 1.0)
	var h := float(_od.laser_width) * 3.2
	_laser_layer.draw_set_transform(player.position + Vector2(0, -14), -PI / 2.0)
	_laser_layer.draw_texture_rect(_white, Rect2(0, -h * 0.5, 1500, h), false, Color(1.0, h * 0.5 / 100.0, 0.3, fade))
	_laser_layer.draw_set_transform(Vector2.ZERO)


func update(delta: float) -> void:
	_run_overdrive(delta)
	_ring_flash = maxf(0.0, _ring_flash - delta * 5.0)
	_offbeat_flash = maxf(0.0, _offbeat_flash - delta * 4.0)
	var i := 0
	while i < shots.size():
		var sh: Dictionary = shots[i]
		sh.pos += sh.vel * delta
		var gone: bool = sh.pos.y < -30.0 or sh.pos.x < -30.0 or sh.pos.x > 890.0
		if not gone:
			var mi: int = minions.hit_test(sh.pos, 5.0 * float(sh.scale))
			if mi >= 0 and not sh.hit.has(minions.minions[mi].id):
				var mid: int = minions.minions[mi].id
				var p: Vector2 = minions.minions[mi].pos
				if minions.damage(mi, sh.dmg):
					minion_killed.emit(p)
				if sh.pierce:
					sh.hit[mid] = true
				else:
					gone = true
		if not gone and boss and boss.hittable():
			var h: int = boss.hit_zone(sh.pos)
			if h > 0:
				var crit := h == 2
				boss_hit.emit(sh.dmg * (float(Assets.gp("boss", "eye_crit_multiplier", 2.0)) if crit else 1.0), crit, sh.pos)
				gone = true
		if gone:
			shots.remove_at(i)
			continue
		i += 1
	queue_redraw()


func _draw() -> void:
	if player == null or not player.alive or beats.size() < 2:
		return
	var pp: Vector2 = player.position
	var div := divisions()
	var b := ChartBuilder.beat_at(beats, now) * div
	var frac := b - floorf(b)                # 0 just after a grid point -> 1 right before the next
	var ring_col := Assets.color("beat_ring")
	# approach ring: shrinks onto the ship as the next grid point arrives
	var r := lerpf(40.0, 15.0, frac)
	draw_arc(pp, r, 0, TAU, 40, Color(ring_col, 0.15 + 0.45 * frac), 1.5 + frac)
	draw_arc(pp, 15.0, 0, TAU, 32, Color(ring_col, 0.25 + 0.6 * _ring_flash), 1.0 + _ring_flash * 3.0)
	if _purge_fx > 0.0:
		var pr := (1.0 - _purge_fx) * 900.0
		draw_arc(pp, pr, 0, TAU, 96, Color(0.5, 1.0, 0.9, _purge_fx), 6.0 * _purge_fx + 1.0)
		draw_arc(pp, pr * 0.8, 0, TAU, 96, Color(1, 1, 1, _purge_fx * 0.5), 2.0)
	if _offbeat_flash > 0.0:
		draw_arc(pp, 22.0, 0, TAU, 32, Color(Assets.color("offbeat"), _offbeat_flash), 3.0)
	if combo >= 2:
		var tier := power_tier()
		var every := maxi(1, int(_cfg.get("power_shot_every", 16)))
		var col: Color = Assets.color("phrase") if tier > 0 else Assets.color("combo")
		var txt := "×%d" % combo + (("   POWER %d" % tier) if tier > 0 else "")
		draw_string(Assets.ui_font, pp + Vector2(-120, 40), txt, HORIZONTAL_ALIGNMENT_CENTER, 240, 13, Color(col, 0.9))
		# progress to the next power tier
		if tier < int(_cfg.get("power_shot_max_tier", 4)):
			var k := float(combo % every) / every
			draw_rect(Rect2(pp + Vector2(-24, 46), Vector2(48, 3)), Color(col, 0.25))
			draw_rect(Rect2(pp + Vector2(-24, 46), Vector2(48 * k, 3)), Color(col, 0.9))
