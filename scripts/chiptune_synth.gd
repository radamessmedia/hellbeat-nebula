extends RefCounted
## Tiny offline chiptune renderer so a .mid file can be played with no audio file.
## Pulse waves for melodic parts, a 4-bit triangle for bass, noise/sine drums.
## Result is cached in user://cache so a song only renders once.

const RATE := 22050


static func render(midi: Dictionary, cache_key: String, progress: Array = []) -> AudioStreamWAV:
	var cache_path := "user://cache/%s.pcm" % cache_key
	var stream := AudioStreamWAV.new()
	stream.mix_rate = RATE
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.stereo = false
	if FileAccess.file_exists(cache_path):
		stream.data = FileAccess.get_file_as_bytes(cache_path)
		if stream.data.size() > 0:
			return stream

	var length: float = midi.length + 1.5
	var n := int(length * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var notes: Array = midi.notes
	var names: Array = midi.track_names
	var seed := 22222
	var done := 0
	for note in notes:
		done += 1
		if progress.size() > 0 and (done & 31) == 0:
			progress[0] = 0.9 * float(done) / float(notes.size())
		var start := int(note.start * RATE)
		var vel: float = note.vel / 127.0
		if note.ch == 9:
			seed = _drum(buf, start, note.pitch, vel, seed)
			continue
		var tname: String = (names[note.track] if note.track < names.size() else "").to_lower()
		var is_bass: bool = "bass" in tname or (note.program >= 32 and note.program <= 39) or note.pitch < 45
		var freq := 440.0 * pow(2.0, (note.pitch - 69) / 12.0)
		var gate := int((note.end - note.start) * RATE)
		var rel := int(0.04 * RATE)
		var total := mini(gate + rel, n - start)
		if total <= 0:
			continue
		var inc := freq / RATE
		var ph := 0.0
		var duty := 0.25 if note.ch % 2 == 0 else 0.125
		var amp := (0.30 if is_bass else 0.11) * (0.4 + 0.6 * vel)
		var att := 0.005 * RATE
		var dec := 0.08 * RATE
		for i in total:
			var e := 1.0
			if i < att:
				e = i / att
			elif i < att + dec:
				e = 1.0 - 0.35 * (i - att) / dec
			else:
				e = 0.65
			if i >= gate:
				e *= 1.0 - float(i - gate) / rel
			var s := 0.0
			if is_bass:
				# 4-bit stepped triangle
				var tri := 2.0 * absf(2.0 * ph - 1.0) - 1.0
				s = floorf(tri * 7.5 + 0.5) / 7.5
			else:
				s = 1.0 if ph < duty else -1.0
			buf[start + i] += s * e * amp
			ph += inc
			if ph >= 1.0:
				ph -= 1.0

	# normalise -> 16-bit
	var peak := 0.001
	for v in buf:
		peak = maxf(peak, absf(v))
	var g := 0.9 / peak
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(buf[i] * g, -1.0, 1.0) * 32767.0))
	if progress.size() > 0:
		progress[0] = 1.0
	stream.data = data
	DirAccess.make_dir_recursive_absolute("user://cache")
	var f := FileAccess.open(cache_path, FileAccess.WRITE)
	if f:
		f.store_buffer(data)
	return stream


static func _drum(buf: PackedFloat32Array, start: int, pitch: int, vel: float, seed: int) -> int:
	var n := buf.size()
	var kind := "noise"
	var dur := 0.05
	var decay := 80.0
	var amp := 0.15 * vel
	var tone_hz := 0.0
	var drop := 0.0
	if pitch == 35 or pitch == 36:
		kind = "tone"; dur = 0.2; decay = 14.0; amp = 0.55 * vel; tone_hz = 55.0; drop = 140.0
	elif pitch >= 37 and pitch <= 40:
		kind = "snare"; dur = 0.18; decay = 18.0; amp = 0.35 * vel
	elif pitch in [41, 43, 45, 47, 48, 50]:
		kind = "tone"; dur = 0.22; decay = 12.0; amp = 0.4 * vel; tone_hz = 70.0 + (pitch - 41) * 10.0; drop = 60.0
	elif pitch in [49, 52, 55, 57]:
		dur = 1.0; decay = 3.5; amp = 0.16 * vel
	elif pitch == 46:
		dur = 0.16; decay = 18.0; amp = 0.1 * vel
	else:
		dur = 0.04; decay = 90.0; amp = 0.08 * vel
	var total := mini(int(dur * RATE), n - start)
	var ph := 0.0
	var hold := 0.0
	for i in total:
		var t := float(i) / RATE
		var env := exp(-t * decay)
		var s := 0.0
		if kind == "tone":
			var f := tone_hz + drop * exp(-t * 30.0)
			ph += f / RATE
			s = sin(TAU * ph)
		else:
			seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
			var r := float(seed) / 1073741823.5 - 1.0
			if kind == "snare":
				if i % 2 == 0:
					hold = r
				s = hold * 0.8 + sin(TAU * 190.0 * t) * exp(-t * 30.0) * 0.4
			else:
				s = r
		buf[start + i] += s * env * amp
	return seed
