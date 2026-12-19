extends RefCounted
## Turns raw audio (mono, ~11 kHz) into a bullet chart.
## Three-band split with one-pole filters -> onset flux per band ->
##   low-band onsets that decay fast  = kick   (drum projectile)
##   low-band onsets that sustain      = bass   (laser, lasts while the bass rings)
##   high+mid transients               = snare  (drum projectile)
##   other mid-band onsets             = melody (bullets, pitch estimated by zero crossings)
## Tempo/beat grid comes from autocorrelation of the combined onset envelope.

const LOW_HZ := 160.0
const MID_HZ := 1800.0


static func analyze(mono: PackedFloat32Array, rate: float, bpm_hint: float = 0.0, progress: Array = []) -> Dictionary:
	var hop := maxi(32, int(round(rate * 0.01)))
	var fps := rate / float(hop)
	var nf := mono.size() / hop
	var e_low := PackedFloat32Array(); e_low.resize(nf)
	var e_mid := PackedFloat32Array(); e_mid.resize(nf)
	var e_high := PackedFloat32Array(); e_high.resize(nf)
	var zc_low := PackedInt32Array(); zc_low.resize(nf)
	var zc_mid := PackedInt32Array(); zc_mid.resize(nf)

	var a1 := exp(-TAU * LOW_HZ / rate)
	var a2 := exp(-TAU * MID_HZ / rate)
	var b1 := 1.0 - a1
	var b2 := 1.0 - a2
	var l1 := 0.0
	var l1b := 0.0
	var l2 := 0.0
	var pl := false
	var pm := false
	var i := 0
	for f in nf:
		var el := 0.0
		var em := 0.0
		var eh := 0.0
		var zl := 0
		var zm := 0
		for k in hop:
			var x := mono[i]
			i += 1
			l1 = l1 * a1 + x * b1
			l1b = l1b * a1 + l1 * b1
			l2 = l2 * a2 + x * b2
			var mid := l2 - l1b
			var high := x - l2
			el += l1b * l1b
			em += mid * mid
			eh += high * high
			var sl := l1b > 0.0
			if sl != pl:
				zl += 1
				pl = sl
			var sm := mid > 0.0
			if sm != pm:
				zm += 1
				pm = sm
		e_low[f] = sqrt(el / hop)
		e_mid[f] = sqrt(em / hop)
		e_high[f] = sqrt(eh / hop)
		zc_low[f] = zl
		zc_mid[f] = zm
		if progress.size() > 0 and (f & 255) == 0:
			progress[0] = 0.7 + 0.25 * float(f) / float(nf)

	var c_low := _compress(e_low)
	var c_mid := _compress(e_mid)
	var c_high := _compress(e_high)
	var f_low := _flux(c_low)
	var f_mid := _flux(c_mid)
	var f_high := _flux(c_high)

	var events := []
	# --- low band: kick or bass
	var low_peaks := _peaks(f_low, fps, 0.09, 1.6)
	var peak_vals := PackedFloat32Array()
	for p in low_peaks:
		peak_vals.append(f_low[p])
	var kick_min := _percentile(peak_vals, 0.35)
	var high_hit := _percentile(f_high, 0.985)
	var bass_onsets := []
	var drum_frames := {}
	for p in low_peaks:
		var pk := 0.0
		for k in range(p, mini(p + 4, nf)):
			pk = maxf(pk, e_low[k])
		var later := e_low[mini(p + int(0.15 * fps), nf - 1)]
		var pre := e_low[maxi(p - 3, 0)]
		var vel := clampf(f_low[p] * 1.5, 0.3, 1.0)
		# bass = energy that stays up AND ends above what was ringing before;
		# a kick on top of a held bass note falls back to the previous level
		var new_note: bool = bass_onsets.is_empty() or (p - int(bass_onsets[-1])) > int(0.2 * fps)
		if pk > 0.0 and later / pk > 0.55 and later > pre * 1.3:
			if new_note:
				bass_onsets.append(p)
		elif later < pk * 0.6 and f_low[p] >= kick_min:
			var hf := 0.0
			for k in range(maxi(0, p - 2), mini(p + 3, nf)):
				hf = maxf(hf, f_high[k])
			if hf < high_hit:   # strong highs at the same moment = snare, handled below
				events.append(_ev(p / fps, 0, 36, vel, 0.1, "kick"))
				drum_frames[p] = true
	# bass -> lasers that last while the low band keeps ringing
	for bi in bass_onsets.size():
		var p: int = bass_onsets[bi]
		var next_on: int = bass_onsets[bi + 1] if bi + 1 < bass_onsets.size() else nf
		var pk := 0.0
		for k in range(p, mini(p + 4, nf)):
			pk = maxf(pk, e_low[k])
		var endf := p + 1
		while endf < next_on and endf < nf and e_low[endf] > pk * 0.45 and (endf - p) < int(2.5 * fps):
			endf += 1
		var dur := maxf(0.15, (endf - p) / fps - 0.02)
		var zc := 0
		var span := mini(10, nf - p)
		for k in span:
			zc += zc_low[p + k]
		var freq := float(zc) / (2.0 * span * hop / rate) if span > 0 else 80.0
		var pitch := clampi(int(round(69.0 + 12.0 * log(maxf(freq, 20.0) / 440.0) / log(2.0))), 24, 60)
		events.append(_ev(p / fps, 1, pitch, 0.9, dur, ""))

	# --- snares: high-band transients that also carry mid energy
	var high_peaks := _peaks(f_high, fps, 0.1, 2.2)
	var mid_th := _percentile(f_mid, 0.97)
	for p in high_peaks:
		var m := 0.0
		for k in range(maxi(0, p - 2), mini(p + 3, nf)):
			m = maxf(m, f_mid[k])
		if m > mid_th and not _near(drum_frames, p, 3):
			events.append(_ev(p / fps, 0, 38, clampf(f_high[p] * 1.5, 0.3, 1.0), 0.1, "snare"))
			drum_frames[p] = true

	# --- melody: mid-band onsets that are not drums
	var mid_peaks := _peaks(f_mid, fps, 0.07, 1.4)
	for p in mid_peaks:
		if _near(drum_frames, p, 3):
			continue
		var zc := 0
		var span := mini(5, nf - p)
		for k in span:
			zc += zc_mid[p + k]
		var freq := float(zc) / (2.0 * span * hop / rate) if span > 0 else 440.0
		var pitch := clampi(int(round(69.0 + 12.0 * log(maxf(freq, 20.0) / 440.0) / log(2.0))), 48, 96)
		events.append(_ev(p / fps, 2, pitch, clampf(f_mid[p] * 1.5, 0.3, 1.0), 0.15, ""))

	events.sort_custom(func(a, b): return a.t < b.t)

	# --- tempo + beat grid
	var onset := PackedFloat32Array(); onset.resize(nf)
	for f in nf:
		onset[f] = f_low[f] + f_mid[f] + f_high[f]
	var grid := _beat_grid(onset, fps, bpm_hint)
	# loudness curve at ~20 fps for the structure analysis
	var energy := PackedFloat32Array()
	var block := maxi(1, int(round(fps / 20.0)))
	var f0 := 0
	while f0 < nf:
		var acc := 0.0
		var cnt := 0
		for f in range(f0, mini(f0 + block, nf)):
			acc += e_low[f] + e_mid[f] + e_high[f]
			cnt += 1
		energy.append(acc / maxf(1.0, cnt))
		f0 += block
	if progress.size() > 0:
		progress[0] = 1.0
	return {"events": events, "beats": grid.beats, "bpm": grid.bpm, "beats_per_bar": 4, "length": nf / fps,
		"energy": energy, "energy_fps": fps / block}


static func _ev(t: float, type: int, pitch: int, vel: float, dur: float, kind: String) -> Dictionary:
	return {"t": t, "type": type, "pitch": pitch, "vel": vel, "dur": dur, "kind": kind, "voice": 0}


static func _compress(e: PackedFloat32Array) -> PackedFloat32Array:
	# normalise by the 95th percentile so thresholds don't depend on loudness
	var s := e.duplicate()
	s.sort()
	var ref := maxf(s[int(s.size() * 0.95)] if s.size() > 0 else 1.0, 1e-6)
	var out := PackedFloat32Array(); out.resize(e.size())
	for i in e.size():
		out[i] = log(1.0 + 10.0 * e[i] / ref)
	return out


static func _flux(c: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array(); out.resize(c.size())
	for i in range(2, c.size()):
		out[i] = maxf(0.0, c[i] - maxf(c[i - 1], c[i - 2] * 0.98))
	return out


static func _percentile(a: PackedFloat32Array, q: float) -> float:
	var s := a.duplicate()
	s.sort()
	return s[clampi(int(s.size() * q), 0, s.size() - 1)] if s.size() > 0 else 0.0


static func _mean(a: PackedFloat32Array) -> float:
	var s := 0.0
	for v in a:
		s += v
	return s / maxf(1.0, a.size())


static func _near(d: Dictionary, f: int, r: int) -> bool:
	for k in range(f - r, f + r + 1):
		if d.has(k):
			return true
	return false


static func _peaks(flux: PackedFloat32Array, fps: float, min_gap_s: float, k: float) -> Array:
	var n := flux.size()
	var w := int(0.25 * fps)
	var prefix := PackedFloat64Array(); prefix.resize(n + 1)
	for i in n:
		prefix[i + 1] = prefix[i] + flux[i]
	var g := prefix[n] / maxf(1.0, n)
	var gap := int(min_gap_s * fps)
	var out := []
	var last := -100000
	for i in range(1, n - 1):
		var v := flux[i]
		if v <= 0.0:
			continue
		var a := maxi(0, i - w)
		var b := mini(n, i + w + 1)
		var local := (prefix[b] - prefix[a]) / float(b - a)
		if v < local * k + g * 0.8:
			continue
		var is_max := true
		for j in range(maxi(0, i - 3), mini(n, i + 4)):
			if flux[j] > v:
				is_max = false
				break
		if not is_max or i - last < gap:
			continue
		out.append(i)
		last = i
	return out


static func _beat_grid(o: PackedFloat32Array, fps: float, bpm_hint: float) -> Dictionary:
	var n := o.size()
	var m := _mean(o)
	var x := PackedFloat32Array(); x.resize(n)
	for i in n:
		x[i] = o[i] - m
	var period := 0.0
	if bpm_hint > 0.0:
		period = fps * 60.0 / bpm_hint
	else:
		var lmin := int(fps * 60.0 / 200.0)
		var lmax := int(fps * 60.0 / 65.0)
		var best := -INF
		var best_l := lmin
		var acs := {}
		var limit := mini(n, int(fps * 90.0))  # first 90 s is plenty
		for lag in range(lmin, lmax + 1):
			var s := 0.0
			for i in range(0, limit - lag):
				s += x[i] * x[i + lag]
			acs[lag] = s
			var bpm := fps * 60.0 / lag
			var oct := log(bpm / 125.0) / log(2.0)
			var wgt := exp(-0.5 * (oct / 0.8) * (oct / 0.8))
			if s * wgt > best:
				best = s * wgt
				best_l = lag
		# parabolic refinement
		period = float(best_l)
		if acs.has(best_l - 1) and acs.has(best_l + 1):
			var y0: float = acs[best_l - 1]
			var y1: float = acs[best_l]
			var y2: float = acs[best_l + 1]
			var den := y0 - 2.0 * y1 + y2
			if absf(den) > 1e-9:
				period += clampf(0.5 * (y0 - y2) / den, -0.5, 0.5)
	# phase
	var best_phi := 0.0
	var best_s := -INF
	var steps := int(period)
	for ph in steps:
		var s := 0.0
		var t := float(ph)
		while t < n:
			s += o[int(t)]
			t += period
		if s > best_s:
			best_s = s
			best_phi = ph
	# phase-locked walk: each beat is nudged toward the strongest onset near it,
	# so the grid follows small tempo drift in live/recorded material
	var beats := PackedFloat32Array()
	var strong := m * 2.5
	var t2 := best_phi
	while t2 > period:
		t2 -= period
	while t2 < n:
		var lo := maxi(0, int(t2 - period * 0.08))
		var hi := mini(n - 1, int(t2 + period * 0.08))
		var bi := -1
		var bv := strong
		for k in range(lo, hi + 1):
			if o[k] > bv:
				bv = o[k]
				bi = k
		if bi >= 0:
			t2 = lerpf(t2, float(bi), 0.35)
		beats.append(t2 / fps)
		t2 += period
	return {"bpm": fps * 60.0 / period, "beats": beats}
