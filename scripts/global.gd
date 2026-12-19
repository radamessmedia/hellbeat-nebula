extends Node
## Autoload "Global": song discovery + import/BPM analysis queue, selected options, input map.

const SongLoader = preload("res://scripts/song_loader.gd")

signal song_analyzed(song_index: int)
signal analysis_queue_changed(remaining: int)

enum Source { MIDI_SYNTH, WAV_WITH_MIDI, WAV_ANALYSIS }
enum Difficulty { EASY, NORMAL, HARD }

const SOURCE_NAMES := {
	Source.MIDI_SYNTH: "MIDI  (chart + built-in chiptune synth)",
	Source.WAV_WITH_MIDI: "WAV audio + matching MIDI chart",
	Source.WAV_ANALYSIS: "WAV  (chart from audio analysis)",
}
const DIFFICULTY_NAMES := ["Easy", "Normal", "Hard"]

const BUILTIN_DIR := "res://songs"
const USER_DIR := "user://songs"
const INDEX_PATH := "user://cache/song_index.json"
const IMPORT_EXTS := ["mid", "midi", "wav", "json"]

var songs: Array = []
var selected_song: Dictionary = {}
var selected_source: int = Source.WAV_WITH_MIDI
var difficulty: int = Difficulty.NORMAL
var audio_offset_ms: int = 0
var last_song_index: int = 0
## Dev/test hook: godot --path . -- autotest <song_idx> <source> <seconds> [shot.png] [difficulty]
var autotest: Array = []

# BPM analysis cache: cache_key -> {bpm, midi_bpm, wav_bpm, length, error}
# plus "mult:<song id>" -> 0.5 / 1 / 2 (user's half/double-time correction)
var _index := {}
var _queue: Array = []          # songs waiting for analysis
var _worker: Thread
var _worker_song: Dictionary = {}
var _worker_result := {}
var analysis_progress := [0.0]


func _ready() -> void:
	_setup_input()
	DirAccess.make_dir_recursive_absolute(USER_DIR)
	DirAccess.make_dir_recursive_absolute("user://cache")
	var readme := USER_DIR.path_join("PUT_SONGS_HERE.txt")
	if not FileAccess.file_exists(readme):
		var f := FileAccess.open(readme, FileAccess.WRITE)
		if f:
			f.store_string("Drop .mid and/or .wav files here (same base name pairs them), or use Import in the menu.\n" +
				"Example: my_song.mid + my_song.wav  ->  WAV audio charted by the MIDI.\n" +
				"Optional my_song.json: {\"title\": \"My Song\", \"offset_ms\": 0, \"bpm\": 0}\n")
	_load_index()
	scan_songs()
	var args := OS.get_cmdline_user_args()
	if args.size() >= 2 and args[0] == "menushot":
		await get_tree().create_timer(float(args[2]) if args.size() > 2 else 1.5).timeout
		get_viewport().get_texture().get_image().save_png(args[1])
		get_tree().quit()
	if args.size() >= 4 and args[0] == "autotest":
		autotest = args.slice(1)
		selected_song = songs[int(args[1])]
		selected_source = int(args[2])
		last_song_index = int(args[1])
		if args.size() >= 6:
			difficulty = int(args[5])
		get_tree().change_scene_to_file.call_deferred("res://scenes/game.tscn")


func song_dirs() -> Array:
	var dirs := [BUILTIN_DIR, USER_DIR]
	if not OS.has_feature("editor"):
		dirs.append(OS.get_executable_path().get_base_dir().path_join("songs"))
	return dirs


## Rescans folders and queues BPM analysis for every song that isn't analysed yet.
func scan_songs() -> void:
	songs.clear()
	for d in song_dirs():
		_scan_dir(d, 0)
	songs.sort_custom(func(a, b): return a.sort_key < b.sort_key)
	for s in songs:
		_resolve_bpm(s)
		s.key = SongLoader.cache_key(s)
		if not _index.has(s.key) and not _is_queued(s):
			_queue.append(s)
	analysis_queue_changed.emit(_queue.size())


## Copies files picked in the Import dialog into the user songs folder, then rescans
## (which analyses the new songs' BPM). Returns how many files were imported.
func import_files(paths: PackedStringArray) -> int:
	var n := 0
	for p in paths:
		var ext := p.get_extension().to_lower()
		if not ext in IMPORT_EXTS:
			continue
		var dest := USER_DIR.path_join(p.get_file())
		if DirAccess.copy_absolute(p, ProjectSettings.globalize_path(dest)) == OK:
			n += 1
	scan_songs()
	return n


## Tempo set by hand wins, then the song's .json, then a "128bpm" tag in the file name.
## Any of these replaces tempo detection (and re-times a MIDI chart to that tempo).
func _resolve_bpm(s: Dictionary) -> void:
	var manual := float(_index.get("bpm:" + _song_id(s), 0.0))
	if manual > 0.0:
		s.bpm = manual; s.bpm_source = "set by you"
	elif s.json_bpm > 0.0:
		s.bpm = s.json_bpm; s.bpm_source = "from .json"
	elif s.tag_bpm > 0.0:
		s.bpm = s.tag_bpm; s.bpm_source = "from file name"
	else:
		s.bpm = 0.0; s.bpm_source = ""


## Reads a tempo tag at the end of a file name: "song_128bpm", "song 128 BPM", "song (92.5bpm)".
## Returns [name without the tag, bpm or 0].
static func bpm_tag(base: String) -> Array:
	var rx := RegEx.create_from_string("(?i)[\\s_\\-]*[\\(\\[]?\\s*(\\d{2,3}(?:\\.\\d+)?)\\s*bpm\\s*[\\)\\]]?$")
	var m := rx.search(base)
	if m == null:
		return [base, 0.0]
	var bpm := float(m.get_string(1))
	if bpm < 40.0 or bpm > 300.0:
		return [base, 0.0]
	return [base.substr(0, m.get_start()), bpm]


## Manual tempo from the menu (0 = back to automatic). Re-queues the song's analysis.
func set_bpm_override(song: Dictionary, bpm: float) -> void:
	var id := "bpm:" + _song_id(song)
	if bpm > 0.0:
		_index[id] = bpm
	else:
		_index.erase(id)
	_index.erase("mult:" + _song_id(song))   # an exact tempo replaces the half/double fix
	_save_index()
	scan_songs()


func song_info(song: Dictionary) -> Dictionary:
	return _index.get(song.get("key", ""), {})


func is_analyzing(song: Dictionary) -> bool:
	return _is_queued(song) or (_worker_song.get("key", "") == song.get("key", "-") and not _worker_song.is_empty())


func queue_size() -> int:
	return _queue.size() + (0 if _worker_song.is_empty() else 1)


## Half/double-time correction chosen in the menu (saved per song).
func bpm_mult(song: Dictionary) -> float:
	return float(_index.get("mult:" + _song_id(song), 1.0))


func set_bpm_mult(song: Dictionary, m: float) -> void:
	_index["mult:" + _song_id(song)] = clampf(m, 0.5, 2.0)
	_save_index()


func effective_bpm(song: Dictionary) -> float:
	if float(song.get("bpm", 0.0)) > 0.0:
		return float(song.bpm) * bpm_mult(song)
	var info := song_info(song)
	return float(info.get("bpm", 0.0)) * bpm_mult(song)


static func fmt_bpm(b: float) -> String:
	return Assets.fmt_bpm(b)


func available_sources(song: Dictionary) -> Array:
	var out := []
	if song.get("mid", "") != "":
		out.append(Source.MIDI_SYNTH)
	if song.get("wav", "") != "" and song.get("mid", "") != "":
		out.append(Source.WAV_WITH_MIDI)
	if song.get("wav", "") != "":
		out.append(Source.WAV_ANALYSIS)
	return out


func open_user_songs_folder() -> void:
	OS.shell_open(ProjectSettings.globalize_path(USER_DIR))


# ------------------------------------------------------------- analysis worker
func _process(_delta: float) -> void:
	if _worker and _worker.is_started() and not _worker.is_alive():
		_worker.wait_to_finish()
		_index[_worker_song.key] = _worker_result
		_save_index()
		var idx := -1
		for i in songs.size():
			if songs[i].key == _worker_song.key:
				idx = i
		_worker_song = {}
		song_analyzed.emit(idx)
		analysis_queue_changed.emit(queue_size())
	if _worker_song.is_empty() and not _queue.is_empty():
		_worker_song = _queue.pop_front()
		analysis_progress[0] = 0.0
		_worker = Thread.new()
		_worker.start(_analyze_job.bind(_worker_song.duplicate()))


func _analyze_job(song: Dictionary) -> void:
	_worker_result = SongLoader.analyze_song(song, analysis_progress)


func _exit_tree() -> void:
	if _worker and _worker.is_started():
		_worker.wait_to_finish()


func _is_queued(song: Dictionary) -> bool:
	for q in _queue:
		if q.key == song.get("key", ""):
			return true
	return false


func _song_id(song: Dictionary) -> String:
	return song.get("mid", "") + "|" + song.get("wav", "")


func _load_index() -> void:
	if FileAccess.file_exists(INDEX_PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(INDEX_PATH))
		if d is Dictionary:
			_index = d


func _save_index() -> void:
	var f := FileAccess.open(INDEX_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_index, "  "))


# ------------------------------------------------------------- scanning
func _scan_dir(dir_path: String, depth: int) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	var groups := {}
	da.list_dir_begin()
	var name := da.get_next()
	while name != "":
		if da.current_is_dir():
			if depth < 2 and not name.begins_with("."):
				_scan_dir(dir_path.path_join(name), depth + 1)
		else:
			var ext := name.get_extension().to_lower()
			if ext in IMPORT_EXTS:
				# "boss_theme_128bpm.wav" -> group "boss_theme", tempo 128
				var tag := bpm_tag(name.get_basename())
				var base: String = tag[0]
				if not groups.has(base):
					groups[base] = {}
				groups[base][ext if ext != "midi" else "mid"] = dir_path.path_join(name)
				if tag[1] > 0.0:
					groups[base]["tag_bpm"] = tag[1]
		name = da.get_next()
	da.list_dir_end()
	for base in groups:
		var g: Dictionary = groups[base]
		if g.has("mid") or g.has("wav"):
			songs.append(_make_song(base, g, dir_path))


func _make_song(base: String, files: Dictionary, dir_path: String) -> Dictionary:
	var meta := {}
	if files.has("json"):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(files.json))
		if parsed is Dictionary:
			meta = parsed
	var title: String = meta.get("title", "")
	if title == "":
		var rx := RegEx.create_from_string("^[0-9]+[ _-]*")
		title = rx.sub(base, "").replace("_", " ").replace("-", " ").capitalize()
	var where := "built-in" if dir_path.begins_with("res://") else ("imported" if dir_path.begins_with("user://") else "game folder")
	return {
		"title": title, "base": base,
		"mid": files.get("mid", ""), "wav": files.get("wav", ""),
		"offset_ms": float(meta.get("offset_ms", 0.0)),
		"bpm": 0.0, "bpm_source": "",
		"json_bpm": float(meta.get("bpm", 0.0)), "tag_bpm": float(files.get("tag_bpm", 0.0)),
		"where": where,
		"sort_key": ("0" if where == "built-in" else "1") + base.to_lower(),
		"key": "",
	}


# ------------------------------------------------------------- input
func _setup_input() -> void:
	var map := {
		"move_left": [KEY_LEFT, JOY_AXIS_LEFT_X, -1.0, JOY_BUTTON_DPAD_LEFT],
		"move_right": [KEY_RIGHT, JOY_AXIS_LEFT_X, 1.0, JOY_BUTTON_DPAD_RIGHT],
		"move_up": [KEY_UP, JOY_AXIS_LEFT_Y, -1.0, JOY_BUTTON_DPAD_UP],
		"move_down": [KEY_DOWN, JOY_AXIS_LEFT_Y, 1.0, JOY_BUTTON_DPAD_DOWN],
	}
	for action in map:
		_ensure_action(action)
		var k := InputEventKey.new()
		k.physical_keycode = map[action][0]
		InputMap.action_add_event(action, k)
		var j := InputEventJoypadMotion.new()
		j.axis = map[action][1]
		j.axis_value = map[action][2]
		InputMap.action_add_event(action, j)
		var b := InputEventJoypadButton.new()
		b.button_index = map[action][3]
		InputMap.action_add_event(action, b)
	var lanes := [[KEY_A, JOY_BUTTON_X], [KEY_S, JOY_BUTTON_A], [KEY_D, JOY_BUTTON_B], [KEY_F, JOY_BUTTON_Y]]
	for i in 4:
		var action := "lane_%d" % i
		_ensure_action(action)
		var k := InputEventKey.new()
		k.physical_keycode = lanes[i][0]
		InputMap.action_add_event(action, k)
		var b := InputEventJoypadButton.new()
		b.button_index = lanes[i][1]
		InputMap.action_add_event(action, b)
	_ensure_action("focus")
	var fk := InputEventKey.new()
	fk.physical_keycode = KEY_SHIFT
	InputMap.action_add_event("focus", fk)
	_ensure_action("fire")
	var sk := InputEventKey.new()
	sk.physical_keycode = KEY_SPACE
	InputMap.action_add_event("fire", sk)
	var lb := InputEventJoypadButton.new()
	lb.button_index = JOY_BUTTON_LEFT_SHOULDER
	InputMap.action_add_event("fire", lb)
	var rt := InputEventJoypadMotion.new()
	rt.axis = JOY_AXIS_TRIGGER_RIGHT
	rt.axis_value = 1.0
	InputMap.action_add_event("fire", rt)
	var fb := InputEventJoypadButton.new()
	fb.button_index = JOY_BUTTON_RIGHT_SHOULDER
	InputMap.action_add_event("focus", fb)
	_ensure_action("pause")
	var pk := InputEventKey.new()
	pk.physical_keycode = KEY_ESCAPE
	InputMap.action_add_event("pause", pk)
	var pb := InputEventJoypadButton.new()
	pb.button_index = JOY_BUTTON_START
	InputMap.action_add_event("pause", pb)


func _ensure_action(action: String) -> void:
	if InputMap.has_action(action):
		InputMap.action_erase_events(action)
	else:
		InputMap.add_action(action, 0.25)
