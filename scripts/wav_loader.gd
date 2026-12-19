extends RefCounted
## Runtime WAV loader (no import step needed, works on any file path).
## load_wav(path, analysis_rate) -> {ok, error, stream: AudioStreamWAV, mono: PackedFloat32Array,
##                                   mono_rate: float, length: float}
## Supports PCM 8/16/24/32-bit and 32-bit float, any channel count, any sample rate.
## 16-bit files load fastest (bytes are passed straight to the AudioStreamWAV).


static func load_wav(path: String, analysis_rate: float = 11025.0, progress: Array = [], need_mono := true) -> Dictionary:
	var r := {"ok": false, "error": "", "stream": null, "mono": PackedFloat32Array(), "mono_rate": analysis_rate, "length": 0.0}
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 44 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		r.error = "Not a RIFF/WAVE file: " + path.get_file()
		return r
	var pos := 12
	var fmt_tag := 0
	var channels := 0
	var rate := 0
	var bits := 0
	var data_off := -1
	var data_len := 0
	while pos + 8 <= bytes.size():
		var cid := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var clen := bytes.decode_u32(pos + 4)
		if cid == "fmt ":
			fmt_tag = bytes.decode_u16(pos + 8)
			channels = bytes.decode_u16(pos + 10)
			rate = bytes.decode_u32(pos + 12)
			bits = bytes.decode_u16(pos + 22)
			if fmt_tag == 0xFFFE and clen >= 26:
				fmt_tag = bytes.decode_u16(pos + 32)  # sub-format GUID starts with the tag
		elif cid == "data":
			data_off = pos + 8
			data_len = mini(clen, bytes.size() - data_off)
			break
		pos += 8 + clen + (clen & 1)
	if data_off < 0 or channels <= 0 or rate <= 0:
		r.error = "WAV is missing fmt/data chunks"
		return r
	if not ((fmt_tag == 1 and bits in [8, 16, 24, 32]) or (fmt_tag == 3 and bits == 32)):
		r.error = "Unsupported WAV encoding (tag %d, %d bit). Export as 16-bit PCM." % [fmt_tag, bits]
		return r

	var bps := bits / 8
	var frame := bps * channels
	var frames := data_len / frame
	r.length = float(frames) / float(rate)
	var data := bytes.slice(data_off, data_off + frames * frame)
	bytes = PackedByteArray()  # free

	# ---- playback stream (16-bit, mono or stereo)
	var stream := AudioStreamWAV.new()
	stream.mix_rate = rate
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.stereo = channels >= 2
	if fmt_tag == 1 and bits == 16 and channels <= 2:
		stream.data = data
	else:
		var out_ch := 2 if channels >= 2 else 1
		var out := PackedByteArray()
		out.resize(frames * out_ch * 2)
		var floats := PackedFloat32Array()
		if fmt_tag == 3:
			floats = data.to_float32_array()
		var o := 0
		for f in frames:
			for c in out_ch:
				var s := 0.0
				if fmt_tag == 3:
					s = floats[f * channels + c]
				else:
					s = _sample(data, f * frame + c * bps, bits)
				out.encode_s16(o, int(clampf(s, -1.0, 1.0) * 32767.0))
				o += 2
			if progress.size() > 0 and (f & 0xFFFF) == 0:
				progress[0] = 0.4 * float(f) / float(frames)
		stream.data = out
	r.stream = stream

	if not need_mono:
		r.ok = true
		return r
	# ---- decimated mono copy for analysis
	var stride := maxi(1, int(round(float(rate) / analysis_rate)))
	r.mono_rate = float(rate) / float(stride)
	var n := frames / stride
	var mono := PackedFloat32Array()
	mono.resize(n)
	var fl := PackedFloat32Array()
	if fmt_tag == 3:
		fl = data.to_float32_array()
	var use_ch := mini(channels, 2)
	var inv := 1.0 / float(use_ch)
	for i in n:
		var base := i * stride
		var acc := 0.0
		for c in use_ch:
			if fmt_tag == 3:
				acc += fl[base * channels + c]
			elif bits == 16:
				acc += data.decode_s16(base * frame + c * 2) * 0.000030517578125
			else:
				acc += _sample(data, base * frame + c * bps, bits)
		mono[i] = acc * inv
		if progress.size() > 0 and (i & 0x7FFF) == 0:
			progress[0] = 0.4 + 0.3 * float(i) / float(n)
	r.mono = mono
	r.ok = true
	return r


static func _sample(d: PackedByteArray, off: int, bits: int) -> float:
	match bits:
		8:
			return (float(d[off]) - 128.0) / 128.0
		16:
			return d.decode_s16(off) / 32768.0
		24:
			var v := d[off] | (d[off + 1] << 8) | (d[off + 2] << 16)
			if v & 0x800000:
				v -= 0x1000000
			return float(v) / 8388608.0
		32:
			return float(d.decode_s32(off)) / 2147483648.0
	return 0.0
