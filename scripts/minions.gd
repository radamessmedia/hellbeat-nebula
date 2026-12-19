extends Node2D
## Minions (little aliens) + the weapon upgrades they drop.
## Minions leave the boss's claws on bar downbeats, sway in time with the beat, fire small
## aimed shots on the beat, can be shot down, and hurt if you ram them.
## Sprites: minion, pickup_rate / pickup_power / pickup_split / pickup_speed / pickup_pierce.

signal killed(pos: Vector2, dropped: String)
signal player_rammed(amount: float)
signal picked(kind: String)

const PICKUPS := ["rate", "power", "split", "speed", "pierce"]

var boss: Node2D
var player: Node2D
var bullets: Node2D
var weapon: Node2D

var minions: Array = []      # {id, pos, base_x, vel, mode, hp, max_hp, phase, flash, next_fire, born}
var pickups: Array = []      # {pos, kind, t}
var beat := 0.0
var now := 0.0
var fire_every := 2.0
var hp := 3
var speed := 70.0
var drop_chance := 0.65
var progress := 0.0          # 0..1 through the song (set by the game)
var upgrades := 0            # weapon upgrade levels collected (set by the game)
var weapon_factor := 1.0     # player's weapon damage output vs. a fresh weapon (set by the game)
var _cfg: Dictionary
var _id := 0
var _bag: Array = []
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func setup(level: int) -> void:
	var key: String = ["easy", "normal", "hard"][level]
	var cfg: Dictionary = Assets.gameplay.minions
	fire_every = float(cfg.fire_every_beats[key])
	hp = int(cfg.hp[key])
	speed = float(cfg.speed)
	drop_chance = float(cfg.drop_chance)
	_cfg = cfg
	_rng.seed = 777


## mode: "drift" (sways down), "dive" (heads for where the ship was), "swoop" (fans out in a V)
## HP and speed multipliers right now: start at 2/3 HP, then grow with how far into the song
## we are AND how many weapon upgrades the player has, so upgrading never makes them trivial.
func hp_mult() -> float:
	var m := float(_cfg.get("start_hp_mult", 0.667))
	m *= 1.0 + float(_cfg.get("hp_growth_by_song_end", 1.2)) * progress
	m *= pow(maxf(1.0, weapon_factor), float(_cfg.get("hp_follows_weapon", 0.8)))
	return minf(m, float(_cfg.get("max_hp_mult", 12.0)))


func speed_mult() -> float:
	var m := 1.0 + float(_cfg.get("speed_growth_by_song_end", 0.35)) * progress + float(_cfg.get("speed_growth_per_upgrade", 0.04)) * upgrades
	return minf(m, float(_cfg.get("max_speed_mult", 1.8)))


func spawn(from: Vector2, mode: String, dir := Vector2.DOWN) -> void:
	_id += 1
	var mhp := maxf(1.0, roundf(hp * hp_mult() * 2.0) / 2.0)   # half-HP steps
	var spd := speed * speed_mult()
	minions.append({"id": _id, "pos": from, "base_x": from.x, "vel": dir * spd * 1.6, "mode": mode, "speed": spd,
		"hp": mhp, "max_hp": mhp, "phase": _rng.randf() * TAU, "flash": 0.0,
		"next_fire": ceilf(beat) + 1.0, "born": now, "target": player.position})


func hit_test(p: Vector2, r: float) -> int:
	var rad := 18.0 * Assets.size("minion_scale")
	for i in minions.size():
		if minions[i].pos.distance_to(p) < rad + r:
			return i
	return -1


## Returns true if the minion died.
func damage(i: int, amount: float) -> bool:
	var m: Dictionary = minions[i]
	m.hp -= amount
	m.flash = 1.0
	Assets.play("minion_hit", -8.0, 1.0, 0.04)
	if m.hp > 0.0:
		return false
	var drop := ""
	if _rng.randf() < drop_chance:
		drop = _next_drop()
		if drop != "":
			pickups.append({"pos": m.pos, "kind": drop, "t": 0.0})
	bullets.burst(m.pos, Color(1.0, 0.5, 0.9), 26)
	bullets.burst(m.pos, Color(0.6, 1.0, 1.0), 12)
	Assets.play("minion_die", -4.0)
	minions.remove_at(i)
	killed.emit(m.pos, drop)
	return true


func _next_drop() -> String:
	# shuffled bag of upgrades that aren't maxed yet
	for attempt in 2:
		if _bag.is_empty():
			_bag = PICKUPS.duplicate()
			for i in range(_bag.size() - 1, 0, -1):
				var j := _rng.randi_range(0, i)
				var tmp = _bag[i]; _bag[i] = _bag[j]; _bag[j] = tmp
		while not _bag.is_empty():
			var k: String = _bag.pop_back()
			if weapon == null or not weapon.is_maxed(k):
				return k
	return ""


func update(delta: float) -> void:
	_t += delta
	var dmg: Dictionary = Assets.gameplay.damage
	var i := 0
	while i < minions.size():
		var m: Dictionary = minions[i]
		m.flash = maxf(0.0, m.flash - delta * 6.0)
		var age: float = now - m.born
		match String(m.mode):
			"drift":
				# ease out of the claw, then sway on a 4-beat cycle while sinking
				m.vel = m.vel.lerp(Vector2(0, m.speed), clampf(delta * 1.5, 0.0, 1.0))
				m.base_x += m.vel.x * delta
				m.pos.y += m.vel.y * delta
				m.pos.x = m.base_x + sin(beat * PI * 0.5 + m.phase) * 55.0 * clampf(age, 0.0, 1.0)
			"dive":
				var to: Vector2 = (m.target - m.pos)
				if m.pos.y < m.target.y - 40.0:
					m.vel = m.vel.lerp(to.normalized() * m.speed * 2.6, clampf(delta * 2.0, 0.0, 1.0))
				m.pos += m.vel * delta
			_:
				m.vel = m.vel.lerp(Vector2(m.vel.x * 0.98, m.speed * 1.4), clampf(delta * 0.8, 0.0, 1.0))
				m.pos += m.vel * delta
		m.pos.x = clampf(m.pos.x, 14.0, 846.0)
		# fire on the beat
		if beat >= m.next_fire:
			m.next_fire += fire_every / (1.0 + float(_cfg.get("fire_rate_growth_by_song_end", 0.0)) * progress)
			if m.pos.y > 40.0 and m.pos.y < 560.0 and player.alive:
				var a := rad_to_deg((player.position - m.pos).angle())
				bullets.spawn(m.pos, a, 190.0, "bullet_harmony", float(dmg.minion_bullet))
		# ram
		if player.alive and m.pos.distance_to(player.position) < 16.0 * Assets.size("minion_scale") + player.hitbox and player.invuln <= 0.0:
			player_rammed.emit(float(dmg.minion_contact))
			bullets.burst(m.pos, Color(1.0, 0.4, 0.6), 20)
			minions.remove_at(i)
			continue
		if m.pos.y > 760.0:
			minions.remove_at(i)
			continue
		i += 1
	var k := 0
	while k < pickups.size():
		var pk: Dictionary = pickups[k]
		pk.t += delta
		pk.pos.y += 75.0 * delta
		pk.pos.x += sin(pk.t * 3.0) * 20.0 * delta
		if player.alive and pk.pos.distance_to(player.position) < 30.0:
			picked.emit(pk.kind)
			bullets.burst(pk.pos, Color(0.6, 1.0, 0.9), 20)
			pickups.remove_at(k)
			continue
		if pk.pos.y > 740.0:
			pickups.remove_at(k)
			continue
		k += 1
	queue_redraw()


func _draw() -> void:
	var sc := Assets.size("minion_scale")
	var pulse := pow(1.0 - (beat - floorf(beat)), 3.0) if beat >= 0.0 else 0.0
	for m in minions:
		var s := sc * (1.0 + pulse * 0.08)
		var tilt := clampf(m.vel.x / 300.0, -0.4, 0.4) + sin(beat * PI + m.phase) * 0.08
		draw_set_transform(m.pos, tilt, Vector2(s, s))
		Assets.draw_slot(self, "minion")
		if m.flash > 0.0:
			draw_circle(Vector2(0, 0), 20.0, Color(1, 1, 1, m.flash * 0.6))
		if m.hp < m.max_hp:
			draw_set_transform(m.pos)
			draw_rect(Rect2(-14, -26, 28, 3), Color(0.2, 0.05, 0.15))
			draw_rect(Rect2(-14, -26, 28.0 * m.hp / m.max_hp, 3), Assets.color("boss_hp"))
	for pk in pickups:
		var bob := sin(pk.t * 5.0) * 2.0
		var glow := 0.5 + 0.5 * pulse
		draw_set_transform(pk.pos + Vector2(0, bob))
		draw_circle(Vector2.ZERO, 22.0, Color(1, 1, 1, 0.08 + 0.1 * glow))
		draw_arc(Vector2.ZERO, 20.0 + pulse * 4.0, _t * 3.0, _t * 3.0 + PI * 1.4, 20, Color(1, 1, 1, 0.5), 1.5)
		Assets.draw_slot(self, "pickup_" + pk.kind)
	draw_set_transform(Vector2.ZERO)
