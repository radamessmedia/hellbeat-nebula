@tool
extends RefCounted
## Standard MIDI File (format 0 / 1) parser.
## parse(bytes) -> {
##   ok, error, notes: Array[{start, end, pitch, vel, ch, track, program}],
##   track_names: Array[String], bpm: float, beats_per_bar: int,
##   beats: PackedFloat32Array (quarter-note times in seconds), length: float }


static func parse(bytes: PackedByteArray) -> Dictionary:
	var r := {"ok": false, "error": "", "notes": [], "track_names": [], "bpm": 120.0,
		"beats_per_bar": 4, "beats": PackedFloat32Array(), "length": 0.0}
	if bytes.size() < 14 or bytes.slice(0, 4).get_string_from_ascii() != "MThd":
		r.error = "Not a MIDI file"
		return r
	var hlen := _be32(bytes, 4)
	var ntrks := _be16(bytes, 10)
	var division := _be16(bytes, 12)
	var tpq := float(division)
	var smpte_tps := 0.0
	if division & 0x8000:
		var fps := 256 - ((division >> 8) & 0xFF)
		smpte_tps = float(fps * (division & 0xFF))
	var pos := 8 + hlen

	var tempo_events := []         # [tick, us_per_quarter]
	var raw_notes := []            # [start_tick, end_tick, pitch, vel, ch, track, program]
	var programs := PackedInt32Array()
	programs.resize(16)
	var max_tick := 0
	var beats_per_bar := 0

	for trk in ntrks:
		# find next MTrk chunk (skip unknown chunks)
		var found := false
		while pos + 8 <= bytes.size():
			var cid := bytes.slice(pos, pos + 4).get_string_from_ascii()
			var clen := _be32(bytes, pos + 4)
			if cid == "MTrk":
				found = true
				break
			pos += 8 + clen
		if not found:
			break
		var chunk_len := _be32(bytes, pos + 4)
		var p := pos + 8
		var end := mini(p + chunk_len, bytes.size())
		pos = p + chunk_len
		var tick := 0
		var status := 0
		var open := {}             # key ch*128+pitch -> Array of [tick, vel, program]
		var name := ""
		while p < end:
			var v := _vlq(bytes, p)
			tick += v[0]
			p = v[1]
			if p >= end:
				break
			var b := bytes[p]
			if b & 0x80:
				status = b
				p += 1
			if status == 0xFF:
				var mtype := bytes[p]
				var lv := _vlq(bytes, p + 1)
				var mlen: int = lv[0]
				var mdata := bytes.slice(lv[1], lv[1] + mlen)
				p = lv[1] + mlen
				if mtype == 0x51 and mlen == 3:
					tempo_events.append([tick, (mdata[0] << 16) | (mdata[1] << 8) | mdata[2]])
				elif mtype == 0x03 and name == "":
					name = mdata.get_string_from_utf8()
				elif mtype == 0x58 and mlen >= 1 and beats_per_bar == 0:
					beats_per_bar = mdata[0]
				elif mtype == 0x2F:
					break
				status = 0  # meta events cancel running status
			elif status == 0xF0 or status == 0xF7:
				var sv := _vlq(bytes, p)
				p = sv[1] + sv[0]
				status = 0
			elif status >= 0x80:
				var kind := status & 0xF0
				var ch := status & 0x0F
				var d1 := bytes[p]
				var d2 := 0
				if kind == 0xC0 or kind == 0xD0:
					p += 1
				else:
					d2 = bytes[p + 1] if p + 1 < end else 0
					p += 2
				if kind == 0x90 and d2 > 0:
					var key := ch * 128 + d1
					if not open.has(key):
						open[key] = []
					open[key].append([tick, d2, programs[ch]])
				elif kind == 0x80 or (kind == 0x90 and d2 == 0):
					var key := ch * 128 + d1
					if open.has(key) and open[key].size() > 0:
						var on: Array = open[key].pop_front()
						raw_notes.append([on[0], tick, d1, on[1], ch, trk, on[2]])
				elif kind == 0xC0:
					programs[ch] = d1
			else:
				p += 1  # garbage / data without status: skip byte
		# close hanging notes
		for key in open:
			for on in open[key]:
				raw_notes.append([on[0], tick, key % 128, on[1], key / 128, trk, on[2]])
		max_tick = maxi(max_tick, tick)
		r.track_names.append(name)

	if beats_per_bar <= 0:
		beats_per_bar = 4
	r.beats_per_bar = beats_per_bar

	# --- tempo map -> seconds
	tempo_events.sort_custom(func(a, b): return a[0] < b[0])
	if tempo_events.is_empty() or tempo_events[0][0] > 0:
		tempo_events.push_front([0, 500000])
	var seg_tick := PackedInt64Array()
	var seg_sec := PackedFloat64Array()
	var seg_spt := PackedFloat64Array()   # seconds per tick
	var acc := 0.0
	for i in tempo_events.size():
		var tk: int = tempo_events[i][0]
		if i > 0:
			acc += float(tk - seg_tick[i - 1]) * seg_spt[i - 1]
		seg_tick.append(tk)
		seg_sec.append(acc)
		var spt := (float(tempo_events[i][1]) / 1000000.0) / tpq
		if smpte_tps > 0.0:
			spt = 1.0 / smpte_tps
		seg_spt.append(spt)
	r.bpm = 60000000.0 / float(tempo_events[0][1])
	# tempo of the first event that actually matters (some files set 120 then change at tick 0)
	for te in tempo_events:
		if te[0] == 0:
			r.bpm = 60000000.0 / float(te[1])

	var to_sec := func(t: int) -> float:
		var lo := 0
		var hi := seg_tick.size() - 1
		while lo < hi:
			var mid := (lo + hi + 1) / 2
			if seg_tick[mid] <= t:
				lo = mid
			else:
				hi = mid - 1
		return seg_sec[lo] + float(t - seg_tick[lo]) * seg_spt[lo]

	var notes := []
	var length := 0.0
	for n in raw_notes:
		var s: float = to_sec.call(n[0])
		var e: float = to_sec.call(n[1])
		if e <= s:
			e = s + 0.05
		notes.append({"start": s, "end": e, "pitch": n[2], "vel": n[3], "ch": n[4], "track": n[5], "program": n[6]})
		length = maxf(length, e)
	notes.sort_custom(func(a, b): return a.start < b.start)
	r.notes = notes
	r.length = length

	# quarter-note beat grid
	var beats := PackedFloat32Array()
	var step := int(tpq) if smpte_tps == 0.0 else 480
	var t := 0
	while true:
		var sec: float = to_sec.call(t)
		if sec > length + 0.01:
			break
		beats.append(sec)
		t += step
		if beats.size() > 20000:
			break
	r.beats = beats
	r.ok = notes.size() > 0
	if not r.ok:
		r.error = "MIDI file has no notes"
	return r


static func _be32(b: PackedByteArray, i: int) -> int:
	return (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]


static func _be16(b: PackedByteArray, i: int) -> int:
	return (b[i] << 8) | b[i + 1]


static func _vlq(b: PackedByteArray, i: int) -> Array:
	var v := 0
	var n := b.size()
	for k in 4:
		if i >= n:
			break
		var c := b[i]
		i += 1
		v = (v << 7) | (c & 0x7F)
		if not (c & 0x80):
			break
	return [v, i]
