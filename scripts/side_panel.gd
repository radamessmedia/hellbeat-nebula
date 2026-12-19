@tool
extends Node2D
## Right-hand screen: Guitar-Hero style highway where power-ups fall like notes,
## plus the status readout. The highway scrolls in BEATS (gameplay.json sync.lane_scroll_beats),
## so beat lines and notes move in time with the song's tempo.
## Sprites: power_speed / power_hp / power_shield / power_regen, lane_pad. Colours: theme.json.

signal power_collected(power: int, perfect: bool)
signal power_missed(power: int)
signal phrase_note_hit(perfect: bool)
signal phrase_completed(kind: String)
signal phrase_broken
signal lane_locked

const ChartBuilder = preload("res://scripts/chart_builder.gd")
const PHRASE_NAMES := {"beat_laser": "BEAT LASER", "pulse_nova": "PULSE NOVA", "purge": "PURGE"}

const PANEL := Rect2(860, 0, 420, 720)
const LANES := 4
const LANE_W := 70.0
# Layout: theme.json -> "side_panel_layout": "lane_bottom" (lane level with your ship,
# stats on top - default) or "lane_top" (the original layout).
var TOP_Y := 284.0
var HIT_Y := 642.0
var STATS_Y := 30.0
var LABEL_Y := 270.0
const KEY_LABELS := ["A", "S", "D", "F"]
const POWER_NAMES := ["SPEED", "HP", "SHIELD", "REGEN"]
const POWER_SHORT := ["SPD", "HP", "DEF", "REG"]
const POWER_SLOTS := ["power_speed", "power_hp", "power_shield", "power_regen"]

var lane_notes: Array = []
var beats := PackedFloat32Array()
var beats_per_bar := 4
var now := 0.0
var beat := 0.0               # song position in beats
var scroll_beats := 4.0
var window := 0.13
var perfect_window := 0.05
var stats := {}
var power_colors: Array = []
var _lane_flash := [0.0, 0.0, 0.0, 0.0]
var _judge_text := ""
var _judge_col := Color.WHITE
var _judge_t := 0.0
var _font: Font
var lockout_beats := 1.5          # wrong press = all lanes locked this many beats
var lockout_until := -INF
var _lockout_from := 0.0
var _phrase_len := {}             # phrase id -> number of notes
var _phrase_hits := {}            # phrase id -> notes hit so far
var _phrase_dead := {}            # phrase id -> true once a note was missed
var _glow: Node2D                 # lane dividers drawn by assets/shaders/lane_glow.gdshader
var _glow_mat: ShaderMaterial
var _white: Texture2D


func _apply_layout() -> void:
	if String(Assets.theme_cfg.get("side_panel_layout", "lane_bottom")) == "lane_top":
		TOP_Y = 34.0; HIT_Y = 372.0; STATS_Y = 448.0; LABEL_Y = 22.0
	else:
		TOP_Y = 284.0; HIT_Y = 642.0; STATS_Y = 30.0; LABEL_Y = 270.0


func _ready() -> void:
	_apply_layout()
	_font = Assets.ui_font
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	_white = ImageTexture.create_from_image(img)
	_glow_mat = ShaderMaterial.new()
	_glow_mat.shader = load("res://assets/shaders/lane_glow.gdshader")
	_glow_mat.set_shader_parameter("glow_color", Assets.color("lane_glow"))
	_glow_mat.set_shader_parameter("bar_color", Assets.color("lane_glow_bar"))
	_glow_mat.set_shader_parameter("strength", float(Assets.theme_cfg.get("energy_fx", {}).get("lane_glow_strength", 1.0)))
	_glow = Node2D.new()
	_glow.material = _glow_mat
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	scroll_beats = float(Assets.gp("sync", "lane_scroll_beats", 4.0))
	window = float(Assets.gp("powerups", "hit_window_ms", 130.0)) / 1000.0
	perfect_window = float(Assets.gp("powerups", "perfect_window_ms", 50.0)) / 1000.0
	for s in POWER_SLOTS:
		power_colors.append(Assets.color(s))


## Call after setting lane_notes: counts each combo phrase's notes.
func prepare(level: int) -> void:
	lockout_beats = float(Assets.gameplay.lane.lockout_beats[["easy", "normal", "hard"][level]])
	_phrase_len.clear()
	for n in lane_notes:
		if n.get("phrase", -1) >= 0:
			_phrase_len[n.phrase] = int(_phrase_len.get(n.phrase, 0)) + 1


func locked() -> bool:
	return now < lockout_until


static func power_color(p: int) -> Color:
	return Assets.color(POWER_SLOTS[p])


func x0() -> float:
	return PANEL.position.x + (PANEL.size.x - LANES * LANE_W) * 0.5


func press(lane: int) -> void:
	if locked():
		_lane_flash[lane] = -1.0    # red flash: still locked
		return
	_lane_flash[lane] = 1.0
	var best := -1
	var best_d := 999.0
	for i in lane_notes.size():
		var n: Dictionary = lane_notes[i]
		if n.state != 0 or n.lane != lane:
			continue
		var d := absf(n.t - now)
		if d <= window and d < best_d:
			best = i
			best_d = d
	if best < 0:
		# no note here: lock every lane for a beat or two (no button-mashing for power-ups)
		_lockout_from = now
		lockout_until = ChartBuilder.time_at(beats, beat + lockout_beats) if beats.size() > 1 else now + 0.75
		_judge("LOCKED", Assets.color("offbeat"))
		Assets.play("lane_lockout", -4.0)
		lane_locked.emit()
		return
	var note: Dictionary = lane_notes[best]
	note.state = 1
	var perfect := best_d <= perfect_window
	if note.get("phrase", -1) >= 0:
		_hit_phrase_note(note, perfect)
		return
	_judge(("PERFECT! " if perfect else "GOOD ") + POWER_NAMES[note.power] + " UP", power_colors[note.power])
	Assets.play("powerup_perfect" if perfect else "powerup")
	power_collected.emit(note.power, perfect)


func _hit_phrase_note(note: Dictionary, perfect: bool) -> void:
	var pid: int = note.phrase
	if _phrase_dead.has(pid):
		return
	_phrase_hits[pid] = int(_phrase_hits.get(pid, 0)) + 1
	phrase_note_hit.emit(perfect)
	var total: int = _phrase_len.get(pid, 1)
	if _phrase_hits[pid] >= total:
		_judge("OVERDRIVE!  " + PHRASE_NAMES.get(note.phrase_type, "SPECIAL"), Assets.color("phrase"))
		Assets.play("phrase_complete")
		phrase_completed.emit(note.phrase_type)
	else:
		_judge("COMBO  %d / %d" % [_phrase_hits[pid], total], Assets.color("phrase"))
		Assets.play("lane_tap", -6.0, 1.0 + 0.1 * _phrase_hits[pid])


func _break_phrase(pid: int) -> void:
	if _phrase_dead.has(pid):
		return
	_phrase_dead[pid] = true
	for n in lane_notes:
		if n.get("phrase", -1) == pid and n.state == 0:
			n.state = 2
	_judge("PHRASE BROKEN", Assets.color("text_dim"))
	Assets.play("miss", -4.0)
	phrase_broken.emit()


func _judge(text: String, col: Color) -> void:
	_judge_text = text
	_judge_col = col
	_judge_t = 1.0


func _process(delta: float) -> void:
	if Engine.is_editor_hint():     # animate the lane glow in the editor preview
		beat = Time.get_ticks_msec() / 1000.0 * 2.2
		update(delta)


func _draw_glow() -> void:
	var x := x0()
	for i in LANES + 1:
		var lx := x + i * LANE_W
		_glow.draw_texture_rect(_white, Rect2(lx - 14.0, TOP_Y, 28.0, HIT_Y - TOP_Y), false)


func update(delta: float) -> void:
	# beat-synced strobe for the lane dividers
	var ph := 1.0
	var accent := 0.0
	if beat >= 0.0:
		ph = beat - floorf(beat)
		accent = 1.0 if int(floorf(beat)) % maxi(1, beats_per_bar) == 0 else 0.0
	_glow_mat.set_shader_parameter("beat_phase", ph)
	_glow_mat.set_shader_parameter("bar_accent", accent)
	_glow.queue_redraw()
	for i in LANES:
		_lane_flash[i] = move_toward(_lane_flash[i], 0.0, delta * 5.0)
	_judge_t = maxf(0.0, _judge_t - delta * 0.9)
	for n in lane_notes:
		if n.state == 0 and now - n.t > window:
			n.state = 2
			if n.get("phrase", -1) >= 0:
				_break_phrase(n.phrase)
				continue
			_judge("MISS", Assets.color("text_dim"))
			Assets.play("miss", -4.0)
			power_missed.emit(n.power)
	queue_redraw()


## Notes are placed by beat position, so the highway speed follows the tempo.
func _y_for_beat(b: float) -> float:
	return HIT_Y - (b - beat) / scroll_beats * (HIT_Y - TOP_Y)


func _beat_of(t: float) -> float:
	var n := beats.size()
	if n < 2:
		return t * 2.0
	var i := beats.bsearch(t) - 1
	if i < 0:
		return (t - beats[0]) / (beats[1] - beats[0])
	if i >= n - 1:
		return (n - 1) + (t - beats[n - 1]) / (beats[n - 1] - beats[n - 2])
	return i + (t - beats[i]) / maxf(0.001, beats[i + 1] - beats[i])


func _draw() -> void:
	draw_rect(PANEL, Assets.color("panel_bg"))
	draw_line(PANEL.position, PANEL.position + Vector2(0, PANEL.size.y), Assets.color("panel_border"), 3.0)
	var x := x0()
	var w := LANES * LANE_W
	var lane_col := Assets.color("lane_lines")
	draw_rect(Rect2(x, TOP_Y, w, HIT_Y - TOP_Y + 40), Assets.color("highway_bg"))
	for i in LANES:
		var lx := x + i * LANE_W
		if _lane_flash[i] > 0.0:
			draw_rect(Rect2(lx, TOP_Y, LANE_W, HIT_Y - TOP_Y), Color(power_colors[i], 0.12 * _lane_flash[i]))
		elif _lane_flash[i] < 0.0:
			draw_rect(Rect2(lx, TOP_Y, LANE_W, HIT_Y - TOP_Y), Color(Assets.color("offbeat"), 0.2 * -_lane_flash[i]))
		draw_line(Vector2(lx, TOP_Y), Vector2(lx, HIT_Y + 40), Color(lane_col, 0.3), 1.0)
	draw_line(Vector2(x + w, TOP_Y), Vector2(x + w, HIT_Y + 40), Color(lane_col, 0.3), 1.0)
	# beat lines: one per beat, brighter on the bar
	var bl := Assets.color("beat_line")
	var first := int(floorf(beat))
	for k in range(first, first + int(ceil(scroll_beats)) + 2):
		var y := _y_for_beat(float(k))
		if y < TOP_Y or y > HIT_Y + 30:
			continue
		var bar := k % maxi(1, beats_per_bar) == 0
		draw_line(Vector2(x, y), Vector2(x + w, y), Color(bl, 0.4 if bar else 0.14), 2.0 if bar else 1.0)
	# hit line + pads (pads throb on the beat)
	var throb := 0.0
	if beat >= 0.0:
		throb = pow(1.0 - (beat - floorf(beat)), 3.0)
	draw_line(Vector2(x - 6, HIT_Y), Vector2(x + w + 6, HIT_Y), Color(Assets.color("hit_line"), 0.6 + 0.4 * throb), 3.0)
	for i in LANES:
		var c := Vector2(x + (i + 0.5) * LANE_W, HIT_Y)
		var pressed: float = maxf(0.0, _lane_flash[i])
		var s := 0.9 + 0.08 * throb + pressed * 0.12
		draw_set_transform(c, 0.0, Vector2(s, s))
		Assets.draw_slot(self, "lane_pad", Color(0.75, 0.7, 1.0).lerp(power_colors[i], pressed))
		draw_set_transform(Vector2.ZERO)
		draw_string(_font, c + Vector2(-20, 48), KEY_LABELS[i], HORIZONTAL_ALIGNMENT_CENTER, 40, 18, Color(Assets.color("text"), 0.8))
	# combo phrases: a gold line joins the notes of each phrase, its name above the first
	var gold := Assets.color("phrase")
	var prev := {}
	for n in lane_notes:
		if n.get("phrase", -1) < 0 or n.state == 1:
			continue
		var y := _y_for_beat(_beat_of(n.t))
		var c := Vector2(x + (n.lane + 0.5) * LANE_W, y)
		var a := 0.3 if n.state == 2 else 0.8
		if prev.has(n.phrase) and y > TOP_Y - 40 and prev[n.phrase].y < HIT_Y + 40:
			draw_line(prev[n.phrase], c, Color(gold, a * 0.6), 3.0)
		prev[n.phrase] = c
		if n.get("phrase_first", false) and y > TOP_Y and y < HIT_Y and n.state == 0:
			draw_string(_font, Vector2(x, y + 30), "COMBO \u2192 " + PHRASE_NAMES.get(n.phrase_type, ""), HORIZONTAL_ALIGNMENT_CENTER, w, 12, Color(gold, 0.9))
	# notes
	for n in lane_notes:
		if n.state == 1:
			continue
		var y := _y_for_beat(_beat_of(n.t))
		if y < TOP_Y - 20 or y > HIT_Y + 40:
			continue
		var c := Vector2(x + (n.lane + 0.5) * LANE_W, y)
		var a := 0.35 if n.state == 2 else 1.0
		var is_phrase: bool = n.get("phrase", -1) >= 0
		var col: Color = gold if is_phrase else power_colors[n.power]
		draw_circle(c, 26.0, Color(col, 0.18 * a))
		draw_set_transform(c)
		Assets.draw_slot(self, "phrase_note" if is_phrase else POWER_SLOTS[n.power], Color(1, 1, 1, a))
		draw_set_transform(Vector2.ZERO)
	# lockout: lanes greyed out with a bar that empties until they unlock
	if locked():
		var k := clampf((lockout_until - now) / maxf(0.01, lockout_until - _lockout_from), 0.0, 1.0)
		var red := Assets.color("offbeat")
		draw_rect(Rect2(x, TOP_Y, w, HIT_Y - TOP_Y + 40), Color(0, 0, 0, 0.35))
		draw_rect(Rect2(x, HIT_Y - 12, w * k, 6), Color(red, 0.9))
		draw_string(_font, Vector2(x, HIT_Y - 22), "LOCKED", HORIZONTAL_ALIGNMENT_CENTER, w, 16, Color(red, 0.9))
	if _judge_t > 0.0:
		draw_string(_font, Vector2(x - 40, TOP_Y + 120 - (1.0 - _judge_t) * 20.0), _judge_text, HORIZONTAL_ALIGNMENT_CENTER, w + 80, 22, Color(_judge_col, _judge_t))
	draw_string(_font, Vector2(PANEL.position.x, LABEL_Y), "POWER-UP LANE", HORIZONTAL_ALIGNMENT_CENTER, PANEL.size.x, 14, Assets.color("text_dim"))
	_draw_stats()


func _draw_stats() -> void:
	if stats.is_empty() and Engine.is_editor_hint():
		stats = {"hp": 82.0, "max_hp": 100.0, "score": 12345, "graze": 12, "stacks": [1, 0, 2, 0], "bpm": 150.0,
			"buff_text": ["+10%", "MAX 100", "-16%", "+0.0/s"], "weapon": {"rate": 1, "power": 0, "split": 1, "speed": 0, "pierce": 0},
			"rate_name": "1/8", "combo": 6, "kills": 3, "title": "Editor preview", "difficulty": "Normal", "progress": 0.4}
	if stats.is_empty():
		return
	var px := PANEL.position.x + 24
	var bw := PANEL.size.x - 48
	var txt := Assets.color("text")
	var dim := Assets.color("text_dim")
	var y := STATS_Y
	draw_string(_font, Vector2(px, y - 6), "HULL", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, dim)
	draw_string(_font, Vector2(px, y - 6), Assets.fmt_bpm(stats.get("bpm", 0.0)) + " BPM", HORIZONTAL_ALIGNMENT_RIGHT, bw, 13, dim)
	var hp: float = stats.get("hp", 0.0)
	var mx: float = maxf(1.0, stats.get("max_hp", 100.0))
	draw_rect(Rect2(px, y, bw, 14), Color(0.15, 0.05, 0.1))
	var frac := clampf(hp / mx, 0.0, 1.0)
	draw_rect(Rect2(px, y, bw * frac, 14), Assets.color("hp_full").lerp(Assets.color("hp_low"), 1.0 - frac))
	draw_rect(Rect2(px, y, bw, 14), Color(1, 1, 1, 0.5), false, 1.0)
	draw_string(_font, Vector2(px, y + 12), "%d / %d" % [int(ceil(hp)), int(mx)], HORIZONTAL_ALIGNMENT_RIGHT, bw - 6, 12, Color.WHITE)
	# power-ups (A S D F lane)
	y += 26
	var stacks: Array = stats.get("stacks", [0, 0, 0, 0])
	var desc: Array = stats.get("buff_text", ["", "", "", ""])
	_boxes(px, y, bw, 4, func(i): return [POWER_SHORT[i], desc[i], power_colors[i], stacks[i] > 0])
	# weapon (drops from minions)
	y += 56
	draw_string(_font, Vector2(px, y + 2), "WEAPON", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, dim)
	draw_string(_font, Vector2(px, y + 2), "SPACE on the beat", HORIZONTAL_ALIGNMENT_RIGHT, bw, 12, dim)
	y += 8
	var w: Dictionary = stats.get("weapon", {})
	var wc := [Color(0.5, 1.0, 0.85), Color(1.0, 0.45, 0.3), Color(1.0, 0.85, 0.3), Color(0.45, 0.75, 1.0), Color(0.9, 0.5, 1.0)]
	var wn := ["RATE", "PWR", "SPLIT", "SPD", "PIERCE"]
	var wv := [String(stats.get("rate_name", "1/4")), "%d" % (int(w.get("power", 0)) + 1), "×%d" % (1 + int(w.get("split", 0)) * 2),
		"%d" % (int(w.get("speed", 0)) + 1), "ON" if int(w.get("pierce", 0)) > 0 else "—"]
	var won := [int(w.get("rate", 0)) > 0, int(w.get("power", 0)) > 0, int(w.get("split", 0)) > 0, int(w.get("speed", 0)) > 0, int(w.get("pierce", 0)) > 0]
	_boxes(px, y, bw, 5, func(i): return [wn[i], wv[i], wc[i], won[i]])
	y += 72
	draw_string(_font, Vector2(px, y), "SCORE  %d" % int(stats.get("score", 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, txt)
	var combo: int = stats.get("combo", 0)
	var tier: int = stats.get("power_tier", 0)
	var ctxt := "COMBO ×%d" % combo + (("  ·  POWER %d" % tier) if tier > 0 else "")
	draw_string(_font, Vector2(px, y), ctxt, HORIZONTAL_ALIGNMENT_RIGHT, bw, 14, Assets.color("phrase") if tier > 0 else (Assets.color("combo") if combo >= 2 else txt))
	y += 22
	draw_string(_font, Vector2(px, y), "GRAZE %d   ·   MINIONS %d" % [int(stats.get("graze", 0)), int(stats.get("kills", 0))], HORIZONTAL_ALIGNMENT_LEFT, bw, 12, dim)
	y += 20
	draw_string(_font, Vector2(px, y), "%s  ·  %s" % [stats.get("title", ""), stats.get("difficulty", "")], HORIZONTAL_ALIGNMENT_LEFT, bw, 12, dim)
	var prog: float = stats.get("progress", 0.0)
	draw_rect(Rect2(px, y + 8, bw, 4), Color(dim, 0.3))
	draw_rect(Rect2(px, y + 8, bw * clampf(prog, 0.0, 1.0), 4), Assets.color("accent"))


## Row of n labelled boxes; info(i) -> [label, value, colour, active]
func _boxes(px: float, y: float, bw: float, n: int, info: Callable) -> void:
	var cw := bw / n
	for i in n:
		var d: Array = info.call(i)
		var c: Color = d[2]
		var on: bool = d[3]
		var cx := px + i * cw
		draw_rect(Rect2(cx + 2, y, cw - 4, 44), Color(c.darkened(0.7), 0.9 if on else 0.4))
		draw_rect(Rect2(cx + 2, y, cw - 4, 44), Color(c, 1.0 if on else 0.3), false, 1.5)
		draw_string(_font, Vector2(cx, y + 17), d[0], HORIZONTAL_ALIGNMENT_CENTER, cw, 13, Color(1, 1, 1, 1.0 if on else 0.45))
		draw_string(_font, Vector2(cx, y + 36), d[1], HORIZONTAL_ALIGNMENT_CENTER, cw, 12, Color(c, 1.0 if on else 0.45))
