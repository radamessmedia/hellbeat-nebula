extends RefCounted
## Builds the bullet chart (list of fire events) from parsed MIDI, and adds the
## power-up notes for the side highway.
##
## Event: {t, type, pitch, vel(0..1), dur, kind, voice}
##   type 0 = DRUM   (kind: kick / snare / tom / crash)  -> big fast projectiles
##   type 1 = BASS   -> long lasers (dur = laser length)
##   type 2 = MELODY -> single bullets (voice 0 = top/lead line, 1+ = other parts)

const DRUM := 0
const BASS := 1
const MELODY := 2

enum Power { SPEED, HP, RESIST, REGEN }


static func drum_kind(pitch: int) -> String:
	if pitch == 35 or pitch == 36:
		return "kick"
	if pitch >= 37 and pitch <= 40:
		return "snare"
	if pitch in [41, 43, 45, 47, 48, 50]:
		return "tom"
	if pitch in [49, 52, 55, 57]:
		return "crash"
	return ""   # hats, rides, misc percussion: audible but don't fire


static func from_midi(midi: Dictionary) -> Dictionary:
	var notes: Array = midi.notes
	var names: Array = midi.track_names
	# group notes by (track, channel)
	var groups := {}
	for n in notes:
		var key := "%d:%d" % [n.track, n.ch]
		if not groups.has(key):
			groups[key] = {"notes": [], "sum": 0.0, "ch": n.ch, "track": n.track, "program": n.program}
		groups[key].notes.append(n)
		groups[key].sum += n.pitch
	var bass_key := ""
	var melodic := []
	for key in groups:
		var g: Dictionary = groups[key]
		g.mean = g.sum / g.notes.size()
		if g.ch == 9:
			continue
		var tname: String = (names[g.track] if g.track < names.size() else "").to_lower()
		var is_bass: bool = "bass" in tname or (g.program >= 32 and g.program <= 39)
		if is_bass and bass_key == "":
			bass_key = key
		else:
			melodic.append(key)
	if bass_key == "":
		# fallback: the lowest melodic part becomes the bass if it is low enough
		var lowest := ""
		for key in melodic:
			if lowest == "" or groups[key].mean < groups[lowest].mean:
				lowest = key
		if lowest != "" and groups[lowest].mean < 55.0 and melodic.size() > 1:
			bass_key = lowest
			melodic.erase(lowest)
	# voice 0 = highest mean pitch (usually the lead)
	melodic.sort_custom(func(a, b): return groups[a].mean > groups[b].mean)

	var events := []
	for key in groups:
		var g: Dictionary = groups[key]
		if g.ch == 9:
			for n in g.notes:
				var k := drum_kind(n.pitch)
				if k != "":
					events.append({"t": n.start, "type": DRUM, "pitch": n.pitch, "vel": n.vel / 127.0, "dur": 0.1, "kind": k, "voice": 0})
		elif key == bass_key:
			events.append_array(_bass_lasers(g.notes))
		else:
			var voice := melodic.find(key)
			for n in g.notes:
				events.append({"t": n.start, "type": MELODY, "pitch": n.pitch, "vel": n.vel / 127.0, "dur": n.end - n.start, "kind": "", "voice": voice})
	events.sort_custom(func(a, b): return a.t < b.t)
	return {"events": events, "beats": midi.beats, "bpm": midi.bpm, "beats_per_bar": midi.beats_per_bar, "length": midi.length}


## Monophonic bass line: chords keep their lowest note, repeated same-pitch notes
## with tiny gaps merge into one longer laser.
static func _bass_lasers(src: Array) -> Array:
	var ns := src.duplicate()
	ns.sort_custom(func(a, b): return a.start < b.start or (a.start == b.start and a.pitch < b.pitch))
	var out := []
	for n in ns:
		if out.size() > 0:
			var last: Dictionary = out[-1]
			if absf(n.start - last.t) < 0.02:
				continue  # chord: keep lowest
			if n.pitch == last.pitch and n.start - (last.t + last.dur) < 0.04:
				last.dur = n.end - last.t
				continue
			if n.start < last.t + last.dur:
				last.dur = maxf(0.08, n.start - last.t - 0.02)
		out.append({"t": n.start, "type": BASS, "pitch": n.pitch, "vel": n.vel / 127.0, "dur": maxf(0.12, n.end - n.start), "kind": "", "voice": 0})
	return out


## Doubles or halves the beat grid (fixes half/double-time tempo detection).
static func apply_bpm_mult(chart: Dictionary, mult: float) -> void:
	var b: PackedFloat32Array = chart.beats
	if b.size() < 2 or is_equal_approx(mult, 1.0):
		return
	var out := PackedFloat32Array()
	if mult > 1.5:
		for i in b.size():
			out.append(b[i])
			if i + 1 < b.size():
				out.append((b[i] + b[i + 1]) * 0.5)
	elif mult < 0.75:
		for i in range(0, b.size(), 2):
			out.append(b[i])
	else:
		return
	chart.beats = out
	chart.bpm = chart.bpm * (2.0 if mult > 1.5 else 0.5)


## Time -> position in beats on the (possibly uneven) beat grid.
static func beat_at(beats: PackedFloat32Array, t: float) -> float:
	var n := beats.size()
	if n < 2:
		return t * 2.0
	var i := beats.bsearch(t) - 1
	if i < 0:
		return (t - beats[0]) / (beats[1] - beats[0])
	if i >= n - 1:
		return (n - 1) + (t - beats[n - 1]) / (beats[n - 1] - beats[n - 2])
	return i + (t - beats[i]) / maxf(0.001, beats[i + 1] - beats[i])


## Beat position -> time (inverse of beat_at).
static func time_at(beats: PackedFloat32Array, b: float) -> float:
	var n := beats.size()
	if n < 2:
		return b * 0.5
	if b <= 0.0:
		return beats[0] + b * (beats[1] - beats[0])
	if b >= n - 1:
		return beats[n - 1] + (b - (n - 1)) * (beats[n - 1] - beats[n - 2])
	var i := int(floorf(b))
	return lerpf(beats[i], beats[i + 1], b - i)


## Snaps event times to the nearest 1/16 note when they are within `tol` seconds of it,
## so analysed hits land exactly on the song's grid.
static func quantize(chart: Dictionary, tol: float) -> void:
	var beats: PackedFloat32Array = chart.beats
	if beats.size() < 2:
		return
	for e in chart.events:
		var b := beat_at(beats, e.t)
		var q := time_at(beats, roundf(b * 4.0) / 4.0)
		if absf(q - e.t) <= tol:
			if e.type == BASS:
				e.dur = maxf(0.12, e.dur + (e.t - q))
			e.t = q
	chart.events.sort_custom(func(a, b): return a.t < b.t)


## Adds the side-lane notes, all ON the beat grid: power-ups, and gold combo phrases
## (runs of notes on real hits; completing one triggers a player special).
## interval = [min_s, max_s] between notes (from gameplay.json, per difficulty).
## Deterministic per song title.
static func finalize(chart: Dictionary, seed_text: String, offset_s: float, interval: Array, phrase_cfg := {}) -> Dictionary:
	if offset_s != 0.0:
		for e in chart.events:
			e.t += offset_s
		var ob: PackedFloat32Array = chart.beats
		for i in ob.size():
			ob[i] += offset_s
		chart.beats = ob
	var lo := 999
	var hi := -999
	for e in chart.events:
		if e.type == BASS:
			lo = mini(lo, e.pitch)
			hi = maxi(hi, e.pitch)
	chart.bass_lo = lo if lo <= hi else 28
	chart.bass_hi = hi if lo <= hi else 52

	var mn: float = interval[0] if interval.size() > 0 else 4.0
	var mx: float = interval[1] if interval.size() > 1 else 7.5
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed_text)
	var beats: PackedFloat32Array = chart.beats
	var events: Array = chart.events

	# candidate slots: every beat (and every 8th when phrases may use them),
	# remembering whether a real drum/melody hit sits on it
	var use8: bool = phrase_cfg.get("eighths", false)
	var cands := []
	var ei := 0
	var nslots := beats.size() * (2 if use8 else 1)
	for si in nslots:
		var bpos := float(si) / (2.0 if use8 else 1.0)
		var t := time_at(beats, bpos)
		if t > chart.length - 2.5:
			break
		while ei < events.size() and events[ei].t < t - 0.06:
			ei += 1
		var hit = null
		var k := ei
		while k < events.size() and events[k].t <= t + 0.06:
			if events[k].type != BASS:
				hit = events[k]
				break
			k += 1
		cands.append({"t": t, "beat": bpos, "on_beat": is_equal_approx(bpos, floorf(bpos)), "hit": hit})

	var lane_notes := []
	var bag := []
	var t_power := maxf(3.0, mn * 0.6) + rng.randf_range(0.0, 1.5)
	var every: Array = phrase_cfg.get("every", [])
	var plen: int = int(phrase_cfg.get("length", 0))
	var ptypes: Array = phrase_cfg.get("types", ["beat_laser"])
	var t_phrase: float = (float(every[0]) * 0.6 + rng.randf_range(0.0, 3.0)) if every.size() == 2 and plen > 0 else INF
	var phrase_id := 0
	var i := 0
	while i < cands.size():
		var c: Dictionary = cands[i]
		# a combo phrase: the next `plen` slots that carry real hits, within two bars
		if c.t >= t_phrase and c.hit != null:
			var picks := []
			var j := i
			while j < cands.size() and picks.size() < plen:
				var cj: Dictionary = cands[j]
				if cj.hit != null and (picks.is_empty() or cj.t - picks[-1].t >= 0.17):
					picks.append(cj)
				if cj.beat - c.beat > 8.0:
					break
				j += 1
			if picks.size() == plen:
				var lane_prev := -1
				var run := 0
				var ptype: String = ptypes[phrase_id % ptypes.size()]
				for n in plen:
					var pc: Dictionary = picks[n]
					var lane: int = int(pc.hit.pitch) % 4
					run = run + 1 if lane == lane_prev else 0
					if run >= 2:
						lane = (lane + 1 + n) % 4   # no three in a row on one key
						run = 0
					lane_prev = lane
					lane_notes.append({"t": pc.t, "lane": lane, "power": -1, "state": 0,
						"phrase": phrase_id, "phrase_type": ptype, "phrase_last": n == plen - 1, "phrase_first": n == 0})
				phrase_id += 1
				var end_t: float = picks[-1].t
				t_phrase = end_t + rng.randf_range(float(every[0]), float(every[1]))
				t_power = maxf(t_power, end_t + 1.0)
				while i < cands.size() and cands[i].t <= end_t:
					i += 1
				continue
			t_phrase += 2.0   # not enough hits here; try a bit later
		# a power-up: on a beat with a real hit, or anywhere once it's overdue
		if c.on_beat and c.t >= t_power and (c.hit != null or c.t > t_power + mx):
			if bag.is_empty():
				bag = [Power.SPEED, Power.HP, Power.RESIST, Power.REGEN]
				for q in range(bag.size() - 1, 0, -1):
					var w := rng.randi_range(0, q)
					var tmp = bag[q]; bag[q] = bag[w]; bag[w] = tmp
			var lane2: int = (int(c.hit.pitch) if c.hit != null else int(c.beat)) % 4
			lane_notes.append({"t": c.t, "lane": lane2, "power": bag.pop_back(), "state": 0, "phrase": -1})
			t_power = c.t + rng.randf_range(mn, mx)
		i += 1
	lane_notes.sort_custom(func(x, y): return x.t < y.t)
	chart.phrases = phrase_id
	chart.lane_notes = lane_notes
	return chart


## Per-bar "level" 0..1: how loud/busy each bar is (structure intensity), scaled down over
## the opening bars so every song eases in. Drives shot density, bullet speed and extras.
##   ease bars: 8 for short songs, 16 for medium, 32 for long ones (gameplay.json "dynamics").
static func bar_levels(intensity: PackedFloat32Array, cfg: Dictionary) -> PackedFloat32Array:
	var n := intensity.size()
	var ease := int(cfg.get("ease_bars_short", 8))
	if n >= int(cfg.get("long_song_bars", 96)):
		ease = int(cfg.get("ease_bars_long", 32))
	elif n >= int(cfg.get("medium_song_bars", 40)):
		ease = int(cfg.get("ease_bars_medium", 16))
	var start := float(cfg.get("ease_start", 0.3))
	# mix absolute loudness with each bar's rank inside the song, so even a song that is loud
	# all the way through still has peaks and valleys for the density to follow
	var sorted := Array(intensity)
	sorted.sort()
	var rank := PackedFloat32Array(); rank.resize(n)
	for i in n:
		rank[i] = float(sorted.bsearch(intensity[i])) / maxf(1.0, n - 1)
	var mix := float(cfg.get("rank_weight", 0.5))
	var out := PackedFloat32Array(); out.resize(n)
	for i in n:
		var ramp := 1.0
		if i < ease:
			var x := float(i) / float(ease)
			ramp = lerpf(start, 1.0, x * x * (3.0 - 2.0 * x))
		out[i] = clampf(lerpf(intensity[i], rank[i], mix) * ramp, 0.0, 1.0)
	return out


## Grid steps per beat for one bar: the difficulty's full grid only in loud bars,
## half as fine in medium bars, a quarter in quiet ones (never coarser than half notes).
static func grid_for_level(base: float, level: float, cfg: Dictionary) -> float:
	if level >= float(cfg.get("full_grid_above", 0.62)):
		return base
	if level >= float(cfg.get("half_grid_above", 0.32)):
		return maxf(0.5, base * 0.5)
	return maxf(0.5, base * 0.25)


## Locks every enemy shot to a note grid that follows the music:
##   base = the difficulty's finest grid in steps per beat (1 = 1/4 notes, 2 = 1/8, 4 = 1/16);
##   each bar uses base, base/2 or base/4 depending on its level (see grid_for_level).
## Only one shot per voice (or drum type) per grid slot survives, so quiet passages and the
## ease-in really are sparser. With echoes on, lead shots on an 8th in the loudest bars get a
## second shot 1/32 later.
static func lock_to_grid(chart: Dictionary, base: float, levels: PackedFloat32Array, bpb: int, echoes: bool, cfg: Dictionary) -> void:
	var beats: PackedFloat32Array = chart.beats
	if beats.size() < 2:
		return
	var seen := {}
	var out := []
	for e in chart.events:
		var b := beat_at(beats, e.t)
		var bar := clampi(int(floorf(b / bpb)), 0, maxi(0, levels.size() - 1))
		var level: float = levels[bar] if levels.size() > 0 else 1.0
		var g := grid_for_level(base, level, cfg)
		var slot_b := roundf(b * g) / g            # snapped beat position
		var slot := int(roundf(slot_b * 16.0))     # common id on a 1/64 lattice
		var key := ""
		match int(e.type):
			DRUM:
				key = "d:%s:%d" % [e.kind, slot]
			BASS:
				key = "b:%d" % slot
			_:
				key = "m:%d:%d" % [e.voice, slot]
		if seen.has(key):
			continue
		seen[key] = true
		var ne: Dictionary = e.duplicate()
		ne.t = time_at(beats, slot_b)
		ne.level = level
		if int(e.type) == BASS:
			ne.dur = maxf(0.12, (e.t + e.dur) - ne.t)
		out.append(ne)
		if echoes and int(e.type) == MELODY and int(e.voice) == 0 and level >= float(cfg.get("echo_above", 0.8)):
			var on_eighth := is_equal_approx(fmod(slot_b * 2.0, 1.0), 0.0)
			if on_eighth:
				var echo: Dictionary = ne.duplicate()
				echo.t = time_at(beats, slot_b + 0.125)   # + 1/32 note (1/8 of a beat)
				echo.echo = true
				out.append(echo)
	out.sort_custom(func(x, y): return x.t < y.t)
	chart.events = out
