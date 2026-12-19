extends Node2D
## Right-hand screen: Guitar-Hero style highway where power-ups fall like notes,
## plus the status readout. The highway scrolls in BEATS (gameplay.json sync.lane_scroll_beats),
## so beat lines and notes move in time with the song's tempo.
## Sprites: power_speed / power_hp / power_shield / power_regen, lane_pad. Colours: theme.json.

signal power_collected(power: int, perfect: bool)
signal power_missed(power: int)

const PANEL := Rect2(860, 0, 420, 720)
const LANES := 4
const LANE_W := 70.0
const TOP_Y := 34.0
const HIT_Y := 372.0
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


func _ready() -> void:
	_font = Assets.ui_font
	scroll_beats = float(Assets.gp("sync", "lane_scroll_beats", 4.0))
	window = float(Assets.gp("powerups", "hit_window_ms", 130.0)) / 1000.0
	perfect_window = float(Assets.gp("powerups", "perfect_window_ms", 50.0)) / 1000.0
	for s in POWER_SLOTS:
		power_colors.append(Assets.color(s))


static func power_color(p: int) -> Color:
	return Assets.color(POWER_SLOTS[p])


func x0() -> float:
	return PANEL.position.x + (PANEL.size.x - LANES * LANE_W) * 0.5


func press(lane: int) -> void:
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
		Assets.play("lane_tap", -10.0, 1.0 + lane * 0.12, 0.03)
		return
	var note: Dictionary = lane_notes[best]
	note.state = 1
	var perfect := best_d <= perfect_window
	_judge(("PERFECT! " if perfect else "GOOD ") + POWER_NAMES[note.power] + " UP", power_colors[note.power])
	Assets.play("powerup_perfect" if perfect else "powerup")
	power_collected.emit(note.power, perfect)


func _judge(text: String, col: Color) -> void:
	_judge_text = text
	_judge_col = col
	_judge_t = 1.0


func update(delta: float) -> void:
	for i in LANES:
		_lane_flash[i] = maxf(0.0, _lane_flash[i] - delta * 5.0)
	_judge_t = maxf(0.0, _judge_t - delta * 0.9)
	for n in lane_notes:
		if n.state == 0 and now - n.t > window:
			n.state = 2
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
		draw_line(Vector2(lx, TOP_Y), Vector2(lx, HIT_Y + 40), Color(lane_col, 0.6), 1.0)
	draw_line(Vector2(x + w, TOP_Y), Vector2(x + w, HIT_Y + 40), Color(lane_col, 0.6), 1.0)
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
		var pressed: float = _lane_flash[i]
		var s := 0.9 + 0.08 * throb + pressed * 0.12
		draw_set_transform(c, 0.0, Vector2(s, s))
		Assets.draw_slot(self, "lane_pad", Color(0.75, 0.7, 1.0).lerp(power_colors[i], pressed))
		draw_set_transform(Vector2.ZERO)
		draw_string(_font, c + Vector2(-20, 48), KEY_LABELS[i], HORIZONTAL_ALIGNMENT_CENTER, 40, 18, Color(Assets.color("text"), 0.8))
	# notes
	for n in lane_notes:
		if n.state == 1:
			continue
		var y := _y_for_beat(_beat_of(n.t))
		if y < TOP_Y - 20 or y > HIT_Y + 40:
			continue
		var c := Vector2(x + (n.lane + 0.5) * LANE_W, y)
		var a := 0.35 if n.state == 2 else 1.0
		draw_circle(c, 26.0, Color(power_colors[n.power], 0.18 * a))
		draw_set_transform(c)
		Assets.draw_slot(self, POWER_SLOTS[n.power], Color(1, 1, 1, a))
		draw_set_transform(Vector2.ZERO)
	if _judge_t > 0.0:
		draw_string(_font, Vector2(x - 40, TOP_Y + 120 - (1.0 - _judge_t) * 20.0), _judge_text, HORIZONTAL_ALIGNMENT_CENTER, w + 80, 22, Color(_judge_col, _judge_t))
	draw_string(_font, Vector2(PANEL.position.x, 22), "POWER-UP LANE", HORIZONTAL_ALIGNMENT_CENTER, PANEL.size.x, 14, Assets.color("text_dim"))
	_draw_stats()


func _draw_stats() -> void:
	if stats.is_empty():
		return
	var px := PANEL.position.x + 24
	var bw := PANEL.size.x - 48
	var txt := Assets.color("text")
	var dim := Assets.color("text_dim")
	var y := 448.0
	draw_string(_font, Vector2(px, y - 6), "HULL", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, dim)
	draw_string(_font, Vector2(px, y - 6), "%d BPM" % int(round(stats.get("bpm", 0.0))), HORIZONTAL_ALIGNMENT_RIGHT, bw, 13, dim)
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
	draw_string(_font, Vector2(px, y), "COMBO ×%d" % combo, HORIZONTAL_ALIGNMENT_RIGHT, bw, 14, Assets.color("combo") if combo >= 2 else txt)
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
