extends RefCounted
## Song import analysis + loading for play (both meant to run on worker threads).
##
## analyze_song(): run once when a song is imported/scanned. Gets the BPM from the MIDI
##   tempo and/or from the WAV (onset autocorrelation + beat tracking), and caches the
##   full WAV analysis chart in user://cache so playing never re-analyses.
## load_song(): builds everything the level needs.

const MidiParser = preload("res://scripts/midi_parser.gd")
const WavLoader = preload("res://scripts/wav_loader.gd")
const AudioAnalyzer = preload("res://scripts/audio_analyzer.gd")
const ChartBuilder = preload("res://scripts/chart_builder.gd")
const ChiptuneSynth = preload("res://scripts/chiptune_synth.gd")
const Structure = preload("res://scripts/structure.gd")

const CACHE := "user://cache"
const ANALYSIS_VERSION := 5     # bump to invalidate old caches


## Changes whenever one of the song's files changes.
static func cache_key(song: Dictionary) -> String:
	var parts := [str(ANALYSIS_VERSION), str(song.get("bpm", 0.0))]
	for k in ["mid", "wav"]:
		var p: String = song.get(k, "")
		if p == "":
			continue
		var f := FileAccess.open(p, FileAccess.READ)
		var length := f.get_length() if f else 0
		parts.append("%s|%d|%d" % [p, length, FileAccess.get_modified_time(p)])
	return "|".join(parts).md5_text()


static func analyze_song(song: Dictionary, progress: Array = []) -> Dictionary:
	var key := cache_key(song)
	var info := {"key": key, "bpm": 0.0, "midi_bpm": 0.0, "wav_bpm": 0.0, "length": 0.0, "error": ""}
	if song.mid != "":
		var midi := MidiParser.parse(FileAccess.get_file_as_bytes(song.mid))
		retime(midi, float(song.get("bpm", 0.0)))
		if midi.ok:
			info.midi_bpm = midi.bpm
			info.length = midi.length
		else:
			info.error = "MIDI: " + midi.error
	if song.wav != "":
		var wav := WavLoader.load_wav(song.wav, 11025.0, progress)
		if wav.ok:
			var chart := AudioAnalyzer.analyze(wav.mono, wav.mono_rate, song.get("bpm", 0.0), progress)
			chart.length = wav.length
			info.wav_bpm = chart.bpm
			info.length = maxf(info.length, wav.length)
			DirAccess.make_dir_recursive_absolute(CACHE)
			var f := FileAccess.open(CACHE.path_join(key + ".chart"), FileAccess.WRITE)
			if f:
				f.store_var(chart)
		else:
			info.error = "WAV: " + wav.error
	info.bpm = info.midi_bpm if info.midi_bpm > 0.0 else info.wav_bpm
	return info


## opts: {interval: [min,max], quantize: bool, quantize_tol: float, bpm_mult: float}
static func load_song(song: Dictionary, source: int, opts: Dictionary, progress: Array) -> Dictionary:
	var r := {"ok": false, "error": "", "stream": null, "chart": {}}
	var chart := {}
	var offset_s: float = song.get("offset_ms", 0.0) / 1000.0

	if source == 0 or source == 1:   # chart from MIDI
		var midi := MidiParser.parse(FileAccess.get_file_as_bytes(song.mid))
		retime(midi, float(song.get("bpm", 0.0)))
		if not midi.ok:
			r.error = "MIDI: " + midi.error
			return r
		chart = ChartBuilder.from_midi(midi)
		if source == 0:
			r.stream = ChiptuneSynth.render(midi, (FileAccess.get_md5(song.mid) + str(song.get("bpm", 0.0))).md5_text(), progress)
			offset_s = 0.0
		else:
			var wav := WavLoader.load_wav(song.wav, 11025.0, progress, false)
			if not wav.ok:
				r.error = "WAV: " + wav.error
				return r
			r.stream = wav.stream
			chart.length = maxf(chart.length, wav.length)
			# borrow the loudness curve from the import analysis for structure detection
			var cp := CACHE.path_join(cache_key(song) + ".chart")
			if FileAccess.file_exists(cp):
				var cf := FileAccess.open(cp, FileAccess.READ)
				var cc = cf.get_var() if cf else null
				if cc is Dictionary and cc.has("energy"):
					chart.energy = cc.energy
					chart.energy_fps = cc.energy_fps
	else:                            # chart from WAV analysis (cached at import)
		var cpath := CACHE.path_join(cache_key(song) + ".chart")
		var cached = null
		if FileAccess.file_exists(cpath):
			var f := FileAccess.open(cpath, FileAccess.READ)
			cached = f.get_var() if f else null
		var wav := WavLoader.load_wav(song.wav, 11025.0, progress, cached == null)
		if not wav.ok:
			r.error = "WAV: " + wav.error
			return r
		r.stream = wav.stream
		if cached is Dictionary:
			chart = cached
		else:
			chart = AudioAnalyzer.analyze(wav.mono, wav.mono_rate, song.get("bpm", 0.0), progress)
			chart.length = wav.length
		offset_s = 0.0

	ChartBuilder.apply_bpm_mult(chart, float(opts.get("bpm_mult", 1.0)))
	if source == 2 and opts.get("quantize", true):
		ChartBuilder.quantize(chart, float(opts.get("quantize_tol", 0.045)))
	chart = ChartBuilder.finalize(chart, song.title, offset_s, opts.get("interval", [4.0, 7.5]), opts.get("phrases", {}))
	# structure -> intense bars, sections and the special-attack plan; then lock shots to the grid
	var st := Structure.analyze(chart)
	var dyn: Dictionary = opts.get("dynamics", {})
	var levels := ChartBuilder.bar_levels(st.intensity, dyn)
	chart.bar_levels = levels
	ChartBuilder.lock_to_grid(chart, float(opts.get("grid", 8)) / 4.0, levels, st.bpb, bool(opts.get("echoes", false)), dyn)
	chart.structure = st
	chart.specials = Structure.plan_specials(st, opts.get("specials", {}))
	r.chart = chart
	r.ok = true
	return r


## A tempo given by the player (menu, .json or file name) re-times the MIDI to that tempo,
## e.g. a MIDI exported without a tempo (defaults to 120) can be fixed to match its WAV.
static func retime(midi: Dictionary, bpm: float) -> void:
	if not midi.get("ok", false) or bpm <= 0.0 or absf(midi.bpm - bpm) / bpm < 0.003:
		return
	var f: float = midi.bpm / bpm
	for n in midi.notes:
		n.start *= f
		n.end *= f
	var b: PackedFloat32Array = midi.beats
	for i in b.size():
		b[i] *= f
	midi.beats = b
	midi.length *= f
	midi.bpm = bpm
