extends Node2D
## Game scene: loads the selected song on a thread, then runs the level.
## Everything that moves on its own is driven by `beat` (song position on the beat grid).
##
## Flow per frame: clock -> beat -> specials / minion waves / regular shots (already locked to
## the difficulty's note grid by the loader) -> bullets, minions, weapon -> HUD.

const SongLoader = preload("res://scripts/song_loader.gd")
const ChartBuilder = preload("res://scripts/chart_builder.gd")
const Structure = preload("res://scripts/structure.gd")
const SidePanel = preload("res://scripts/side_panel.gd")

const FIELD := Rect2(0, 0, 860, 720)
const SPECIAL_NAMES := {"nova": "NOVA BLOOM", "cross": "CROSS LOCK", "rain": "METEOR RAIN", "swarm": "HIVE SWARM", "spiral": "SPIRAL STORM"}

# every node lives in scenes/game.tscn - move or restyle them there
@onready var starfield: Node2D = $Starfield
@onready var boss: Node2D = $Boss
@onready var player: Node2D = $Player
@onready var bullets: Node2D = $Bullets
@onready var minions: Node2D = $Minions
@onready var weapon: Node2D = $Weapon
@onready var panel: Node2D = $SidePanel
@onready var hud: Node2D = $HUD
@onready var audio: AudioStreamPlayer = $Music
@onready var center_label: Label = %CenterLabel
@onready var pause_box: Control = %PauseBox
@onready var result_box: Control = %ResultBox
@onready var result_label: Label = %ResultBox.get_node("VBox/Title")

var _thread: Thread
var _progress := [0.0]
var _load_result := {}
var state := "loading"          # loading, playing, dead, done, error
var chart := {}
var structure := {}
var bpb := 4
var fire_events: Array = []
var bass_events: Array = []
var specials: Array = []        # {bar, type, name, warn_t, land_t, end_t, announced}
var timed: Array = []           # special sub-events + minion waves: {t, kind, ...} sorted
var _fi := 0
var _bi := 0
var _ti := 0
var _beat_i := 0
var now := 0.0
var beat := 0.0
var bpm := 120.0
var spb := 0.5
var lead_in := 2.0
var _last_count_beat := 999
var _audio_started := false
var _offset_s := 0.0
var _shake := 0.0
var _damage_flash := 0.0
var _end_timer := 0.0
var _toasts: Array = []         # {text, pos, t, col}

var hp := 100.0
var max_hp := 100.0
var stacks := [0, 0, 0, 0]
var score := 0.0
var graze := 0
var notes_hit := 0
var damage_taken := 0.0
var kills := 0
var boss_hp := 100.0
var boss_max := 100.0
var staggers := 0
var overdrives := 0
var _pw: Dictionary
var _level := 1


func _ready() -> void:
	_level = Global.difficulty
	hud.draw.connect(_draw_hud)
	audio.volume_db = float(Assets.theme_cfg.get("music_volume_db", 0.0))
	for c in [starfield, boss, minions, bullets, player, weapon, hud, panel, audio]:
		c.process_mode = Node.PROCESS_MODE_PAUSABLE
	process_mode = Node.PROCESS_MODE_ALWAYS   # so Esc can unpause
	bullets.boss = boss
	bullets.player = player
	bullets.weapon = weapon
	minions.boss = boss
	minions.player = player
	minions.bullets = bullets
	minions.weapon = weapon
	weapon.player = player
	weapon.minions = minions
	weapon.boss = boss
	weapon.bullets = bullets
	bullets.player_hit.connect(_on_player_hit)
	bullets.grazed.connect(_on_graze)
	minions.player_rammed.connect(func(a): _on_player_hit(a, "bullet"))
	minions.picked.connect(_on_pickup)
	minions.killed.connect(func(_p, _d):
		kills += 1
		score += float(Assets.gp("minions", "score", 200)))
	weapon.boss_hit.connect(_on_boss_hit)
	weapon.boss_burn.connect(func(a, p): _damage_boss(a, false, p, true))
	weapon.purged.connect(_on_purged)
	weapon.power_tier_up.connect(func(tier): _toast("POWER SHOT  %d" % tier, player.position + Vector2(0, -56), Assets.color("phrase")))
	weapon.minion_killed.connect(func(_p): pass)
	panel.phrase_completed.connect(_on_phrase_completed)
	panel.phrase_note_hit.connect(func(_perfect): score += float(Assets.gp("overdrive", "phrase_note_score", 150)))
	panel.power_collected.connect(_on_power)
	_pw = Assets.gameplay.powerups
	hp = float(Assets.gp("player", "hp", 100.0))
	max_hp = hp
	_offset_s = Global.audio_offset_ms / 1000.0
	_build_ui()
	if Global.selected_song.is_empty():
		Global.scan_songs()
		if Global.songs.is_empty():
			_show_error("No songs found.")
			return
		Global.selected_song = Global.songs[0]
	var key: String = ["easy", "normal", "hard"][_level]
	var d: Dictionary = Assets.diff(_level)
	var sync: Dictionary = Assets.gameplay.sync
	var opts := {
		"interval": _pw.interval_seconds[key],
		"quantize": sync.get("quantize_wav_analysis", true),
		"quantize_tol": float(sync.get("quantize_tolerance_ms", 45.0)) / 1000.0,
		"bpm_mult": Global.bpm_mult(Global.selected_song),
		"grid": int(d.get("grid", 8)),
		"echoes": bool(d.get("thirty_second_echoes", false)),
		"intense_fraction": float(sync.get("intense_bar_fraction", 0.2)),
		"specials": Assets.gameplay.specials,
		"dynamics": Assets.gameplay.get("dynamics", {}),
		"phrases": {
			"every": Assets.gameplay.overdrive.phrase_every_seconds[key],
			"length": int(Assets.gameplay.overdrive.phrase_length[key]),
			"eighths": bool(Assets.gameplay.overdrive.allow_eighths[key]),
			"types": Assets.gameplay.overdrive.types,
		},
	}
	_thread = Thread.new()
	_thread.start(_load_worker.bind(Global.selected_song.duplicate(), Global.selected_source, opts))


func _load_worker(song: Dictionary, source: int, opts: Dictionary) -> void:
	_load_result = SongLoader.load_song(song, source, opts, _progress)


func _exit_tree() -> void:
	if _thread and _thread.is_started():
		_thread.wait_to_finish()


func _start_level() -> void:
	var r := _load_result
	if not r.ok:
		_show_error(r.error)
		return
	chart = r.chart
	structure = chart.structure
	bpb = maxi(1, int(chart.beats_per_bar))
	audio.stream = r.stream
	for e in chart.events:
		if e.type == 1:
			bass_events.append(e)
		else:
			fire_events.append(e)
	var b: PackedFloat32Array = chart.beats
	if b.size() > 2:
		var dl := PackedFloat32Array()
		for i in range(1, b.size()):
			dl.append(b[i] - b[i - 1])
		dl.sort()
		spb = dl[dl.size() / 2]
	else:
		spb = 60.0 / maxf(30.0, float(chart.get("bpm", 120.0)))
	# the analysed/MIDI tempo is exact (decimals included); the median beat length is the fallback
	if float(chart.get("bpm", 0.0)) > 0.0 and absf(60.0 / float(chart.bpm) - spb) / spb < 0.03:
		spb = 60.0 / float(chart.bpm)
	bpm = 60.0 / spb
	bullets.setup(_level, bpm)
	bullets.bass_lo = chart.bass_lo
	bullets.bass_hi = chart.bass_hi
	starfield.bpm = bpm
	minions.setup(_level)
	weapon.setup(_level)
	weapon.beats = b
	weapon.spb = spb
	panel.lane_notes = chart.lane_notes
	panel.beats = b
	panel.beats_per_bar = bpb
	panel.prepare(_level)
	var key: String = ["easy", "normal", "hard"][_level]
	boss_max = maxf(40.0, float(Assets.gameplay.boss.hp_per_minute[key]) * float(chart.length) / 60.0)
	boss_hp = boss_max
	_plan_timed()
	var n_beats: int = int(Assets.diff(_level).get("lead_in_beats", 8))
	var first: float = b[0] if b.size() > 0 else 0.0
	lead_in = n_beats * spb - first
	while lead_in < 1.2:
		lead_in += spb
	now = -lead_in
	state = "playing"


func _t_of_beat(bt: float) -> float:
	return ChartBuilder.time_at(chart.beats, bt)


## Builds the timeline of special-attack steps and minion waves (all on the beat grid).
func _plan_timed() -> void:
	timed.clear()
	var sub: int = [1, 2, 4][_level]          # 1/4, 1/8, 1/16 steps for specials too
	for sp in chart.specials:
		var land := float(sp.bar * bpb)
		var e := {"bar": sp.bar, "type": sp.type, "name": SPECIAL_NAMES.get(sp.type, String(sp.type).to_upper()),
			"warn_t": _t_of_beat(land - bpb), "land_t": _t_of_beat(land), "end_t": _t_of_beat(land + bpb), "announced": false}
		specials.append(e)
		match String(sp.type):
			"nova":
				for k in bpb:
					timed.append({"t": _t_of_beat(land + k), "kind": "nova", "step": k, "last": k == bpb - 1})
			"cross":
				timed.append({"t": e.warn_t, "kind": "cross", "sp": e})
				for k in bpb:
					timed.append({"t": _t_of_beat(land + k), "kind": "nova_small", "step": k})
			"rain":
				var rc: Dictionary = Assets.gameplay.specials.get("rain", {})
				var key2: String = ["easy", "normal", "hard"][_level]
				var rpb := int(rc.get("rows_per_beat", {}).get(key2, 2))
				var steps := bpb * rpb
				for k in steps:
					timed.append({"t": _t_of_beat(land + float(k) / rpb), "kind": "rain", "step": k, "dt": spb / rpb,
						"gap": float(rc.get("gap_px", {}).get(key2, 185)), "speed": float(rc.get("gap_speed_px", {}).get(key2, 140)),
						"zig": int(rc.get("zigzag_every_rows", {}).get(key2, 4)), "spacing": float(rc.get("orb_spacing_px", 58)),
						"fall": float(rc.get("fall_speed", 230)), "jitter": float(rc.get("jitter", {}).get(key2, 0.0))})
			"spiral":
				var steps2 := bpb * maxi(2, sub)
				for k in steps2:
					timed.append({"t": _t_of_beat(land + float(k) / maxi(2, sub)), "kind": "spiral", "step": k})
			"swarm":
				var n: int = [3, 5, 7][_level]
				for k in n:
					timed.append({"t": _t_of_beat(land + k * 0.5), "kind": "swarm", "j": k, "n": n})
	# regular minion waves on bar downbeats
	var every: int = int(Assets.gameplay.minions.every_bars[["easy", "normal", "hard"][_level]])
	var n_bars: int = structure.bars
	var modes := ["drift", "dive", "swoop"]
	var wave := 0
	var bar := 2
	while bar < n_bars - 2:
		if not _bar_in_special(bar):
			# wave size follows the music (and the ease-in); quiet bars get no wave
			var lv: PackedFloat32Array = chart.get("bar_levels", structure.intensity)
			var inten: float = lv[mini(bar, lv.size() - 1)]
			if inten < 0.25:
				bar += every
				continue
			var count := 1 + int(inten * 1.8) + (1 if _level == 2 and inten > 0.7 else 0)
			var sec := Structure.section_of(structure, bar)
			timed.append({"t": _t_of_beat(float(bar * bpb)), "kind": "minions", "count": count, "mode": modes[sec % modes.size()], "wave": wave})
			wave += 1
		bar += every
	timed.sort_custom(func(a, b): return a.t < b.t)


func _bar_in_special(bar: int) -> bool:
	for sp in chart.specials:
		if bar >= sp.bar - 1 and bar <= sp.bar:
			return true
	return false


func _special_active(t: float) -> Dictionary:
	for sp in specials:
		if t >= sp.land_t and t < sp.end_t:
			return sp
	return {}


func _special_warning(t: float) -> Dictionary:
	for sp in specials:
		if t >= sp.warn_t and t < sp.land_t:
			return sp
	return {}


# ------------------------------------------------------------------ main loop
func _process(delta: float) -> void:
	if get_tree().paused:
		return
	if state == "loading":
		center_label.text = "LOADING\n%s\n%d%%" % [Global.selected_song.get("title", ""), int(_progress[0] * 100.0)]
		if _thread and _thread.is_started() and not _thread.is_alive():
			_thread.wait_to_finish()
			_start_level()
		return
	if state == "error":
		return
	_update_clock(delta)
	var t := now
	beat = ChartBuilder.beat_at(chart.beats, t)
	for n in [boss, starfield, player, bullets, panel, minions, weapon]:
		n.beat = beat
	minions.now = t
	minions.progress = clampf(t / maxf(1.0, float(chart.length)), 0.0, 1.0)
	minions.upgrades = weapon.upgrade_count()
	minions.weapon_factor = weapon.output_factor()
	weapon.now = t
	while _beat_i < chart.beats.size() and chart.beats[_beat_i] <= t:
		_beat_i += 1

	var active := _special_active(t)
	var warn := _special_warning(t)
	boss.special_glow = 1.0 if not (active.is_empty() and warn.is_empty()) else maxf(0.0, boss.special_glow - delta * 2.0)
	if not warn.is_empty() and not warn.announced:
		warn.announced = true
		Assets.play("special_warning")
	var quiet: bool = not active.is_empty() or boss.stagger > 0.0   # regular fire pauses during specials / stagger

	if state == "playing" or state == "done":
		while _fi < fire_events.size() and fire_events[_fi].t <= t:
			if state == "playing" and not quiet:
				var ev: Dictionary = fire_events[_fi]
				var bar := int(floorf(ChartBuilder.beat_at(chart.beats, ev.t) / bpb))
				bullets.fire(ev, _beat_i, Structure.section_of(structure, bar))
			_fi += 1
		while _bi < bass_events.size() and bass_events[_bi].t - bullets.laser_warn <= t:
			var be: Dictionary = bass_events[_bi]
			if state == "playing" and _special_active(be.t).is_empty() and boss.stagger <= 0.0:
				bullets.level = float(be.get("level", 1.0))
				bullets.add_laser(be)
			_bi += 1
		while _ti < timed.size() and timed[_ti].t <= t:
			if state == "playing" and (boss.stagger <= 0.0 or timed[_ti].kind == "minions"):
				_run_timed(timed[_ti])
			_ti += 1

	bullets.now = t
	panel.now = t
	bullets.update(delta)
	minions.update(delta)
	weapon.update(delta)
	panel.update(delta)
	boss.look_at_pos = player.position

	if state == "playing" and stacks[3] > 0:
		hp = minf(max_hp, hp + float(_pw.regen_per_stack) * stacks[3] * delta)
	if state == "playing" and t > 0.0:
		score += delta * 10.0

	if state == "playing" and t < 0.0:
		var to_go := int(ceil(-beat - 0.001))
		var label := ["GO!", "1", "2", "3"]
		center_label.text = label[to_go] if to_go < 4 else "READY"
		if to_go != _last_count_beat:
			_last_count_beat = to_go
			if to_go < 4:
				Assets.play("countdown_go" if to_go == 0 else "countdown")
	elif state == "playing":
		center_label.text = "GO!" if beat < 1.0 and beat > -0.05 else ""
		if _last_count_beat != 0:
			_last_count_beat = 0
			Assets.play("countdown_go")

	if state == "playing" and t > float(chart.length) + 0.8:
		state = "done"
		Assets.play("victory")
		_finish(true)
	if state == "dead":
		_end_timer -= delta
		if _end_timer <= 0.0 and not result_box.visible:
			_finish(false)

	var i := 0
	while i < _toasts.size():
		_toasts[i].t -= delta
		if _toasts[i].t <= 0.0:
			_toasts.remove_at(i)
			continue
		i += 1
	_shake = maxf(0.0, _shake - delta * 3.0)
	_damage_flash = maxf(0.0, _damage_flash - delta * 2.5)
	position = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake * 8.0
	_push_stats()
	queue_redraw()
	hud.queue_redraw()
	if not Global.autotest.is_empty():
		_autotest_step()


func _run_timed(e: Dictionary) -> void:
	bullets.level = 1.0
	var counts := [10, 14, 18]
	match String(e.kind):
		"nova":
			bullets.special_nova(e.step, e.last, counts[_level])
		"nova_small":
			bullets.special_nova(e.step, false, counts[_level] / 2)
		"rain":
			bullets.special_rain(e.step, e.dt, e.gap, e.speed, e.zig, e.spacing, e.fall, e.jitter)
		"spiral":
			bullets.special_spiral(e.step, [3, 4, 5][_level])
		"cross":
			var sp: Dictionary = e.sp
			var sweep: float = [8.0, 12.0, 16.0][_level]
			var w := Assets.size("laser_width") * 1.2
			bullets.add_special_laser("claw_l", 52.0, 52.0 + sweep, sp.warn_t, sp.land_t, sp.end_t, w)
			bullets.add_special_laser("claw_r", 128.0, 128.0 - sweep, sp.warn_t, sp.land_t, sp.end_t, w)
		"swarm":
			var a: float = 90.0 + (float(e.j) - (e.n - 1) * 0.5) * 24.0
			minions.spawn(boss.emitter("mouth"), "swoop", Vector2.RIGHT.rotated(deg_to_rad(a)))
			boss.flash("mouth")
		"minions":
			for k in int(e.count):
				var side := "claw_l" if (k + int(e.wave)) % 2 == 0 else "claw_r"
				var dir := Vector2(-0.6 if side == "claw_l" else 0.6, 1.0).normalized()
				minions.spawn(boss.emitter(side) + Vector2(0, k * 6.0), e.mode, dir)
				boss.flash(side)


func _update_clock(delta: float) -> void:
	if not _audio_started:
		now += delta
		if now >= 0.0 and audio.stream:
			audio.play()
			_audio_started = true
		return
	now += delta
	if audio.playing:
		var at := audio.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency() - _offset_s
		if at > 0.05:
			var diff := at - now
			if absf(diff) > 0.08:
				now = at
			else:
				now += diff * 0.15


func _draw() -> void:
	if _damage_flash > 0.0:
		draw_rect(FIELD, Color(Assets.color("damage_flash"), _damage_flash * 0.25))


## Boss HP, special-attack banner, toasts (drawn above the play field).
func _draw_hud() -> void:
	if state == "loading" or state == "error":
		return
	var font := Assets.ui_font
	var tf: Font = Assets.title_font if Assets.title_font else font
	# boss HP
	var bx := 230.0
	var bw := 400.0
	hud.draw_rect(Rect2(bx, 8, bw, 7), Assets.color("boss_hp_bg"))
	hud.draw_rect(Rect2(bx, 8, bw * clampf(boss_hp / boss_max, 0.0, 1.0), 7), Assets.color("boss_hp"))
	hud.draw_rect(Rect2(bx, 8, bw, 7), Color(1, 1, 1, 0.35), false, 1.0)
	var bname: String = Assets.gp("boss", "name", "BOSS")
	if boss.stagger > 0.0:
		bname += "  —  STAGGERED!"
	hud.draw_string(font, Vector2(bx, 30), bname, HORIZONTAL_ALIGNMENT_CENTER, bw, 11, Color(Assets.color("text"), 0.8))
	# special warning banner (flashes on every beat of the warning bar)
	var warn := _special_warning(now)
	if not warn.is_empty():
		var f := beat - floorf(beat)
		var a := 0.55 + 0.45 * (1.0 - f)
		var y := 250.0
		hud.draw_rect(Rect2(0, y - 34, FIELD.size.x, 76), Color(Assets.color("warning"), 0.16 * a))
		hud.draw_rect(Rect2(0, y - 34, FIELD.size.x, 3), Color(Assets.color("warning"), a))
		hud.draw_rect(Rect2(0, y + 39, FIELD.size.x, 3), Color(Assets.color("warning"), a))
		hud.draw_string(tf, Vector2(0, y + 4), "WARNING", HORIZONTAL_ALIGNMENT_CENTER, FIELD.size.x, 30, Color(Assets.color("warning_text"), a))
		var beats_left := int(ceil((warn.land_t - now) / spb))
		hud.draw_string(font, Vector2(0, y + 30), "%s  in %d" % [warn.name, beats_left], HORIZONTAL_ALIGNMENT_CENTER, FIELD.size.x, 16, Color(Assets.color("text"), a))
	var act := _special_active(now)
	if not act.is_empty():
		hud.draw_string(tf, Vector2(0, 220), act.name, HORIZONTAL_ALIGNMENT_CENTER, FIELD.size.x, 16, Color(Assets.color("warning_text"), 0.5))
	for to in _toasts:
		var k: float = clampf(to.t / 1.2, 0.0, 1.0)
		hud.draw_string(font, to.pos + Vector2(-150, -(1.0 - k) * 24.0), to.text, HORIZONTAL_ALIGNMENT_CENTER, 300, 15, Color(to.col, k))


func _toast(text: String, pos: Vector2, col: Color) -> void:
	_toasts.append({"text": text, "pos": pos, "t": 1.2, "col": col})


# ------------------------------------------------------------------ input
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and state in ["playing", "dead"]:
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if state != "playing" or get_tree().paused:
		return
	if event.is_action_pressed("fire", false, true) and now >= 0.0:
		weapon.try_fire()
		return
	for i in 4:
		if event.is_action_pressed("lane_%d" % i, false, true):
			panel.press(i)


# ------------------------------------------------------------------ gameplay events
func _on_player_hit(amount: float, kind: String) -> void:
	if state != "playing":
		return
	var resist: float = float(_pw.shield_per_stack) * stacks[2]
	var dmg: float = amount * (1.0 - resist)
	hp -= dmg
	damage_taken += dmg
	if kind == "rain":
		rain_orb_damage += dmg
		kind = "bullet"
	if kind == "bullet":
		player.invuln = float(Assets.gp("player", "invulnerable_after_hit", 0.7))
		_shake = 1.0
		_damage_flash = 1.0
		score = maxf(0.0, score - 50.0)
		weapon.combo = 0
		Assets.play("hit")
	else:
		_shake = maxf(_shake, 0.35)
		_damage_flash = maxf(_damage_flash, 0.4)
		Assets.play("laser_burn", -6.0, 1.0, 0.12)
	if hp <= 0.0:
		hp = 0.0
		_die()


func _on_graze() -> void:
	if state == "playing":
		graze += 1
		score += 25.0
		Assets.play("graze", -10.0, randf_range(0.95, 1.1), 0.06)


func _on_power(power: int, perfect: bool) -> void:
	notes_hit += 1
	score += 500.0 if perfect else 300.0
	var cap: int = int(_pw.max_stacks)
	match power:
		0:
			stacks[0] = mini(stacks[0] + 1, cap)
			player.speed_mult = 1.0 + float(_pw.speed_per_stack) * stacks[0]
		1:
			stacks[1] += 1
			var heal: float = _pw.heal
			if hp + heal > max_hp:
				max_hp = minf(float(_pw.max_hp_cap), max_hp + float(_pw.max_hp_bonus_when_full))
			hp = minf(max_hp, hp + heal)
		2:
			stacks[2] = mini(stacks[2] + 1, cap)
		3:
			stacks[3] = mini(stacks[3] + 1, cap)
	bullets.burst(player.position, SidePanel.power_color(power), 24)


func _on_pickup(kind: String) -> void:
	var msg: String = weapon.upgrade(kind)
	score += 100.0
	Assets.play("pickup_weapon")
	if msg != "":
		_toast(msg, player.position + Vector2(0, -40), Assets.color("combo"))


func _on_boss_hit(amount: float, crit: bool, pos: Vector2) -> void:
	_damage_boss(amount, crit, pos, false)


## quiet = continuous damage (overdrive laser): no sparks/toasts every frame
func _damage_boss(amount: float, crit: bool, pos: Vector2, quiet: bool) -> void:
	if state != "playing" or boss.stagger > 0.0:
		if not quiet:
			bullets.burst(pos, Color(1, 1, 1, 0.6), 3)
		return
	boss_hp -= amount
	boss.hurt_flash = maxf(boss.hurt_flash, 0.6 if quiet else 1.0)
	score += amount * float(Assets.gp("boss", "score_per_damage", 10))
	if not quiet:
		bullets.burst(pos, Color(1.0, 0.9, 0.5) if crit else Color(0.7, 1.0, 0.95), 8 if crit else 4)
		Assets.play("boss_hit", -10.0, 1.0, 0.05)
		if crit:
			_toast("CRIT", pos, Color(1.0, 0.9, 0.4))
	if boss_hp <= 0.0:
		_stun_boss()


## The stun reward: big score (bigger each time), heal, weapon drops, a breather.
func _stun_boss() -> void:
	var cfg: Dictionary = Assets.gameplay.boss
	var bonus := float(cfg.stagger_score) + float(cfg.get("stagger_score_step", 0)) * staggers
	staggers += 1
	boss.stagger = float(cfg.stagger_bars) * bpb * spb
	boss_hp = boss_max
	score += bonus
	var heal := float(cfg.get("stagger_heal", 0))
	if hp + heal > max_hp:
		max_hp = minf(float(_pw.max_hp_cap), max_hp + float(_pw.max_hp_bonus_when_full))
	hp = minf(max_hp, hp + heal)
	for k in int(cfg.get("stagger_drops", 0)):
		var drop: String = minions._next_drop()
		if drop != "":
			minions.pickups.append({"pos": boss.emitter("mouth") + Vector2((k - 0.5) * 120.0, 30.0), "kind": drop, "t": k * 0.5})
	bullets.clear_all()
	_shake = 1.5
	bullets.burst(boss.emitter("eye"), Color(1.0, 0.9, 0.5), 60)
	Assets.play("boss_stagger")
	_toast("BOSS STUNNED!  +%d   +%d HP" % [int(bonus), int(heal)], Vector2(430, 300), Assets.color("warning_text"))


func _on_phrase_completed(kind: String) -> void:
	weapon.queue_overdrive(kind)
	score += float(Assets.gp("overdrive", "phrase_bonus_score", 1500))
	Assets.play("overdrive")
	var names := {"beat_laser": "BEAT LASER", "pulse_nova": "PULSE NOVA", "purge": "PURGE"}
	_toast("OVERDRIVE: " + String(names.get(kind, kind)), player.position + Vector2(0, -50), Assets.color("phrase"))
	overdrives += 1


func _on_purged(count: int) -> void:
	var od: Dictionary = Assets.gameplay.overdrive
	score += count * float(od.purge_score_per_bullet)
	hp = minf(max_hp, hp + float(od.purge_heal))
	_damage_boss(count * float(od.purge_boss_damage_per_bullet), false, boss.emitter("eye"), true)
	_toast("PURGED %d" % count, player.position + Vector2(0, -70), Assets.color("combo"))


func _die() -> void:
	state = "dead"
	player.alive = false
	bullets.burst(player.position, Color(0.6, 1, 1), 60)
	bullets.burst(player.position, Color(1, 0.6, 0.2), 40)
	_shake = 2.0
	_end_timer = 2.2
	Assets.play("death")
	var tw := create_tween()
	tw.tween_property(audio, "pitch_scale", 0.25, 1.8)
	tw.parallel().tween_property(audio, "volume_db", -40.0, 2.0)


func _finish(won: bool) -> void:
	var total := 0
	for n in chart.lane_notes:
		if n.get("phrase", -1) < 0:
			total += 1
	result_label.text = "%s\n\n%s\nScore  %d\nPower-ups  %d / %d   ·   Graze  %d\nOn-beat shots  %d   ·   Best combo  %d\nMinions  %d   ·   Boss stuns  %d   ·   Overdrives  %d\nDamage taken  %d" % [
		"SURVIVED!" if won else "SHIP DESTROYED",
		Global.selected_song.get("title", ""),
		int(score) + (int(hp) * 20 if won else 0), notes_hit, total, graze,
		weapon.on_beat_shots, weapon.best_combo, kills, staggers, overdrives, int(damage_taken)]
	result_box.visible = true
	result_box.get_node("VBox/Retry").grab_focus()


func _push_stats() -> void:
	var length: float = maxf(1.0, chart.get("length", 1.0))
	panel.stats = {
		"hp": hp, "max_hp": max_hp, "score": score, "graze": graze, "stacks": stacks, "bpm": bpm,
		"buff_text": [
			"+%d%%" % int(round(stacks[0] * float(_pw.speed_per_stack) * 100.0)),
			"MAX %d" % int(max_hp),
			"-%d%%" % int(round(stacks[2] * float(_pw.shield_per_stack) * 100.0)),
			"+%.1f/s" % (stacks[3] * float(_pw.regen_per_stack))],
		"weapon": weapon.levels, "rate_name": weapon.RATE_NAMES[clampi(weapon.levels.rate, 0, 3)],
		"combo": weapon.combo, "kills": kills, "power_tier": weapon.power_tier(),
		"title": Global.selected_song.get("title", ""),
		"difficulty": Global.DIFFICULTY_NAMES[_level],
		"progress": now / length,
	}


# ------------------------------------------------------------------ UI
func _build_ui() -> void:
	if Assets.ui_font != ThemeDB.fallback_font:
		var root: Control = $UI/Root
		root.theme = root.theme.duplicate()
		root.theme.default_font = Assets.ui_font
	%Mixer.add_child(Assets.make_mixer())
	var actions := {"PauseBox/VBox/Resume": _toggle_pause, "PauseBox/VBox/Restart": _restart, "PauseBox/VBox/Quit": _to_menu,
		"ResultBox/VBox/Retry": _restart, "ResultBox/VBox/Song": _to_menu}
	for path in actions:
		var btn: Button = $UI/Root.get_node(path)
		btn.pressed.connect(func(): Assets.play("ui_select"))
		btn.pressed.connect(actions[path])
		btn.focus_entered.connect(func(): Assets.play("ui_move", -6.0))


func _toggle_pause() -> void:
	if result_box.visible:
		return
	var p := not get_tree().paused
	get_tree().paused = p
	pause_box.visible = p
	if p:
		pause_box.get_node("VBox/Resume").grab_focus()


func _restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _to_menu() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _show_error(msg: String) -> void:
	state = "error"
	result_label.text = "Could not load song\n\n" + msg
	result_box.visible = true
	result_box.get_node("VBox/Retry").visible = false
	result_box.get_node("VBox/Song").grab_focus()


# ------------------------------------------------------------------ dev autotest
## godot --path . -- autotest <song_idx> <source> <seconds> [shot.png] [difficulty] [pause]
## The bot weaves, hits every power-up note, fires on every grid point and grabs drops.
var _shot_done := false
var _rain_dmg_watch := false
var _rain_dmg_start := 0.0
var rain_orb_damage := 0.0
var _bot_last_slot := -1
func _autotest_step() -> void:
	if state == "loading":
		return
	if player.alive:
		var tx := 430.0 + sin(now * 0.9) * 300.0
		if not minions.pickups.is_empty():
			tx = minions.pickups[0].pos.x
		if "power" in Global.autotest:
			weapon.combo = maxi(weapon.combo, 48)   # preview tier-3 power shots
		# "rainbot": steer through Meteor Rain like a player would (gap of the row now at ship height)
		if "rainbot" in Global.autotest and not bullets.rain_log.is_empty():
			for r in bullets.rain_log:
				var arrive: float = r[0] + (player.position.y + 12.0) / r[2]
				if absf(arrive - now) < 0.25:
					tx = r[1]
			if _special_active(now).get("type", "") == "rain" or _special_warning(now).get("type", "") == "rain":
				_rain_dmg_watch = true
		if _rain_dmg_watch and _special_active(now - 3.0).get("type", "") != "rain" and _special_active(now).get("type", "") != "rain" and now > 3.0 and not bullets.rain_log.is_empty() and now - bullets.rain_log[-1][0] > 3.5:
			_rain_dmg_watch = false
			print("RAIN damage during meteor rain: %.1f total, %.1f from rain orbs  (rows %d)" % [damage_taken - _rain_dmg_start, rain_orb_damage, bullets.rain_log.size()])
		if not _rain_dmg_watch:
			_rain_dmg_start = damage_taken
		player.position.x = move_toward(player.position.x, tx, 400.0 * get_process_delta_time())
	if "mash" in Global.autotest:
		if fmod(now, 0.5) < get_process_delta_time():
			panel.press(1)
	else:
		for n in panel.lane_notes:
			if n.state == 0 and absf(n.t - now) < 0.02:
				panel.press(n.lane)
	if now > 0.0:
		var div: int = weapon.divisions()
		var bslot := int(roundf(beat * div))
		if bslot != _bot_last_slot and absf(ChartBuilder.time_at(chart.beats, float(bslot) / div) - now) < 0.02:
			_bot_last_slot = bslot
			weapon.try_fire()
	var secs := float(Global.autotest[2])
	if (now >= secs or result_box.visible) and not _shot_done:
		_shot_done = true
		var sp_txt := []
		for sp in specials:
			sp_txt.append("%s@bar%d" % [sp.type, sp.bar])
		print("AUTOTEST t=%.2f bpm=%.1f beat=%.2f hp=%.1f score=%d bullets=%d minions=%d kills=%d weapon=%s combo=%d boss=%d/%d staggers=%d notes=%d/%d overdrives=%d/%d specials=%s fps=%d state=%s" % [
			now, bpm, beat, hp, int(score), bullets.b_pos.size(), minions.minions.size(), kills, str(weapon.levels), weapon.combo,
			int(boss_hp), int(boss_max), staggers, notes_hit, chart.lane_notes.size(), overdrives, int(chart.get("phrases", 0)), str(sp_txt), Engine.get_frames_per_second(), state])
		if "pause" in Global.autotest and not get_tree().paused:
			_toggle_pause()
			await get_tree().create_timer(0.3, true).timeout
		if Global.autotest.size() > 3:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(Global.autotest[3])
		get_tree().quit()
