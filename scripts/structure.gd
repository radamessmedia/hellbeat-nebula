extends RefCounted
## Song structure analysis: works on any chart (MIDI or analysed WAV).
##
## Per bar it measures drum / melody / bass activity, loudness (when a WAV energy curve exists)
## and cymbal crashes. From that:
##   intensity[bar]  0..1, how busy/loud the bar is (used for 1/32 echoes, minion group size)
##   novelty[bar]    how different the 4 bars after this downbeat are from the 4 bars before
##   sections        bar indices where a new section starts (novelty peaks)
##   contrast        section starts ranked by novelty x energy jump (drops, breakdown ends...)
## plan_specials() turns that into the special-attack schedule.

const ChartBuilder = preload("res://scripts/chart_builder.gd")


static func analyze(chart: Dictionary) -> Dictionary:
	var beats: PackedFloat32Array = chart.beats
	var bpb: int = maxi(1, int(chart.get("beats_per_bar", 4)))
	var n_bars := maxi(1, int(ceil(float(beats.size()) / bpb)))
	var feats := []
	for i in n_bars:
		feats.append([0.0, 0.0, 0.0, 0.0, 0.0])   # drums, melody, bass, velocity, energy
	var crash := {}
	var vel_n := PackedFloat32Array(); vel_n.resize(n_bars)
	for e in chart.events:
		var bar := clampi(int(floorf(ChartBuilder.beat_at(beats, e.t) / bpb)), 0, n_bars - 1)
		var f: Array = feats[bar]
		match int(e.type):
			0:
				f[0] += 1.0
				if e.kind == "crash":
					crash[bar] = true
			1:
				f[2] += minf(float(e.dur), 2.0) * 4.0
			_:
				f[1] += 1.0
		f[3] += float(e.vel)
		vel_n[bar] += 1.0
	for i in n_bars:
		feats[i][3] = feats[i][3] / maxf(1.0, vel_n[i]) * 10.0
	# loudness per bar from the WAV energy curve, if any
	var energy: PackedFloat32Array = chart.get("energy", PackedFloat32Array())
	var efps: float = chart.get("energy_fps", 20.0)
	if energy.size() > 0:
		for i in n_bars:
			var t0 := ChartBuilder.time_at(beats, float(i * bpb))
			var t1 := ChartBuilder.time_at(beats, float((i + 1) * bpb))
			var a := clampi(int(t0 * efps), 0, energy.size() - 1)
			var b := clampi(int(t1 * efps), a + 1, energy.size())
			var s := 0.0
			for k in range(a, b):
				s += energy[k]
			feats[i][4] = s / float(b - a)
	# normalise each feature to 0..1
	for k in 5:
		var mx := 0.0
		for i in n_bars:
			mx = maxf(mx, feats[i][k])
		if mx > 0.0:
			for i in n_bars:
				feats[i][k] /= mx
	var intensity := PackedFloat32Array(); intensity.resize(n_bars)
	var has_energy := energy.size() > 0
	for i in n_bars:
		var f: Array = feats[i]
		var v: float = 0.35 * f[0] + 0.3 * f[1] + 0.15 * f[2] + 0.2 * f[3]
		if has_energy:
			v = v * 0.5 + f[4] * 0.5
		intensity[i] = v
	var imax := 0.0
	for v in intensity:
		imax = maxf(imax, v)
	for i in n_bars:
		intensity[i] = intensity[i] / maxf(imax, 0.0001)

	# novelty: 4 bars after vs 4 bars before each downbeat
	var w := 4
	var novelty := PackedFloat32Array(); novelty.resize(n_bars)
	for i in range(1, n_bars):
		var before := _mean_feat(feats, maxi(0, i - w), i)
		var after := _mean_feat(feats, i, mini(n_bars, i + w))
		var d := 0.0
		for k in 5:
			d += (after[k] - before[k]) * (after[k] - before[k])
		novelty[i] = sqrt(d) + (0.25 if crash.has(i) else 0.0)
	var mean := 0.0
	for v in novelty:
		mean += v
	mean /= n_bars
	var sd := 0.0
	for v in novelty:
		sd += (v - mean) * (v - mean)
	sd = sqrt(sd / n_bars)
	var sections := [0]
	var contrast := []
	for i in range(2, n_bars - 1):
		var is_peak := true
		for j in range(maxi(1, i - 3), mini(n_bars, i + 4)):
			if novelty[j] > novelty[i]:
				is_peak = false
				break
		if is_peak and novelty[i] > mean + 0.5 * sd:
			sections.append(i)
			var jump := _mean_arr(intensity, i, mini(n_bars, i + 2)) - _mean_arr(intensity, maxi(0, i - 2), i)
			contrast.append({"bar": i, "score": novelty[i] * (1.0 + maxf(0.0, jump) * 2.0), "jump": jump})
	contrast.sort_custom(func(a, b): return a.score > b.score)
	return {"bars": n_bars, "bpb": bpb, "intensity": intensity, "novelty": novelty, "sections": sections, "contrast": contrast}


## Which section (index into sections) a bar belongs to.
static func section_of(structure: Dictionary, bar: int) -> int:
	var s: Array = structure.sections
	var idx := 0
	for i in s.size():
		if s[i] <= bar:
			idx = i
	return idx


## Bars in the top `fraction` of intensity.
static func intense_bars(structure: Dictionary, fraction: float) -> Dictionary:
	var vals := Array(structure.intensity)
	var sorted := vals.duplicate()
	sorted.sort()
	var cut: float = sorted[clampi(int(sorted.size() * (1.0 - fraction)), 0, sorted.size() - 1)] if sorted.size() > 0 else 1.0
	var out := {}
	for i in vals.size():
		if vals[i] >= cut and vals[i] > 0.0:
			out[i] = true
	return out


## Special attacks: the last bar of every `every_bars` block, plus the strongest contrast
## points (each special lands on that bar's downbeat and lasts one bar).
static func plan_specials(structure: Dictionary, cfg: Dictionary) -> Array:
	var n: int = structure.bars
	var every: int = int(cfg.get("every_bars", 32))
	var min_gap: int = int(cfg.get("min_gap_bars", 8))
	var types: Array = cfg.get("types", ["nova", "cross", "rain", "swarm", "spiral"])
	var chosen := []
	var k := every
	while k <= n - 1 and every > 0:
		chosen.append({"bar": k - 1, "why": "section end"})
		k += every
	if cfg.get("use_structure", true):
		var extra := 0
		for c in structure.contrast:
			if extra >= int(cfg.get("max_extra", 3)):
				break
			var bar: int = c.bar
			if bar < 6 or bar > n - 3:
				continue
			var ok := true
			for ch in chosen:
				if absi(ch.bar - bar) < min_gap:
					ok = false
					break
			if ok:
				chosen.append({"bar": bar, "why": "drop" if c.jump > 0.15 else "contrast"})
				extra += 1
	chosen.sort_custom(func(a, b): return a.bar < b.bar)
	var ti := 0
	for ch in chosen:
		if ch.why == "drop" and types.has("nova"):
			ch.type = "nova" if ti % 2 == 0 else ("spiral" if types.has("spiral") else "nova")
		else:
			ch.type = types[ti % types.size()]
		ti += 1
	return chosen


static func _mean_feat(feats: Array, a: int, b: int) -> Array:
	var m := [0.0, 0.0, 0.0, 0.0, 0.0]
	for i in range(a, b):
		for k in 5:
			m[k] += feats[i][k]
	var n := maxf(1.0, b - a)
	for k in 5:
		m[k] /= n
	return m


static func _mean_arr(a: PackedFloat32Array, i0: int, i1: int) -> float:
	var s := 0.0
	for i in range(i0, i1):
		s += a[i]
	return s / maxf(1.0, i1 - i0)
