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


func setup(level: int) -> void:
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


func damage() -> float:
	var d: float = float(_cfg.base_damage) * (1.0 + float(_cfg.power_per_level) * levels.power)
	if combo >= int(_cfg.combo_bonus_at):
		d *= float(_cfg.combo_bonus)
	return d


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
		combo += 1
		best_combo = maxi(best_combo, combo)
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
	var big: float = 1.0 + 0.12 * levels.power + (0.25 if combo >= int(_cfg.combo_bonus_at) else 0.0)
	for k in n:
		var a: float = -90.0 + (k - (n - 1) * 0.5) * spread
		shots.append({"pos": player.position + Vector2(0, -16), "vel": Vector2.RIGHT.rotated(deg_to_rad(a)) * spd,
			"dmg": dmg, "scale": big, "seed": randf(), "pierce": levels.pierce > 0, "hit": {}})


func update(delta: float) -> void:
	_ring_flash = maxf(0.0, _ring_flash - delta * 5.0)
	_offbeat_flash = maxf(0.0, _offbeat_flash - delta * 4.0)
	var i := 0
	while i < shots.size():
		var sh: Dictionary = shots[i]
		sh.pos += sh.vel * delta
		var gone: bool = sh.pos.y < -30.0 or sh.pos.x < -30.0 or sh.pos.x > 890.0
		if not gone:
			var mi: int = minions.hit_test(sh.pos, 5.0)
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
	if _offbeat_flash > 0.0:
		draw_arc(pp, 22.0, 0, TAU, 32, Color(Assets.color("offbeat"), _offbeat_flash), 3.0)
	if combo >= 2:
		var hot := combo >= int(_cfg.combo_bonus_at)
		var w := 240.0 if hot else 80.0
		draw_string(Assets.ui_font, pp + Vector2(-w * 0.5, 40), "×%d%s" % [combo, "  IN THE POCKET" if hot else ""],
			HORIZONTAL_ALIGNMENT_CENTER, w, 13, Color(Assets.color("combo"), 0.9))
