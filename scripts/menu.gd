extends Control
## Song select menu. The layout lives in scenes/menu.tscn (edit it in Godot's 2D view);
## its look comes from assets/ui_theme.tres (open it in Godot's Theme editor).
## This script only fills in the song data and reacts to the controls.

@onready var song_list: ItemList = %SongList
@onready var status: Label = %Status
@onready var info: Label = %Info
@onready var bpm_label: Label = %BpmLabel
@onready var bpm_spin: SpinBox = %BpmSpin
@onready var source_opt: OptionButton = %SourceOption
@onready var diff_opt: OptionButton = %DifficultyOption
@onready var offset_spin: SpinBox = %OffsetSpin
@onready var play_btn: Button = %PlayButton
@onready var file_dialog: FileDialog = %FileDialog
@onready var footer: Label = %Footer
@onready var _sf: Node2D = $Starfield

var _source_ids: Array = []
var _t := 0.0


func _ready() -> void:
	if Assets.ui_font != ThemeDB.fallback_font and theme:
		theme = theme.duplicate()
		theme.default_font = Assets.ui_font
	%ImportButton.pressed.connect(func(): file_dialog.popup_centered_ratio(0.7))
	%RescanButton.pressed.connect(_refresh)
	%FolderButton.pressed.connect(Global.open_user_songs_folder)
	%HalfButton.pressed.connect(func(): _change_mult(0.5))
	%DoubleButton.pressed.connect(func(): _change_mult(2.0))
	%SetBpmButton.pressed.connect(func(): _set_bpm(bpm_spin.value))
	%AutoBpmButton.pressed.connect(func(): _set_bpm(0.0))
	song_list.item_selected.connect(_on_song_selected)
	song_list.item_activated.connect(func(_i): _play())
	source_opt.item_selected.connect(func(i): Global.selected_source = _source_ids[i])
	diff_opt.select(Global.difficulty)
	diff_opt.item_selected.connect(func(i): Global.difficulty = i)
	offset_spin.value = Global.audio_offset_ms
	offset_spin.value_changed.connect(func(v): Global.audio_offset_ms = int(v))
	play_btn.pressed.connect(_play)
	%Mixer.add_child(Assets.make_mixer())
	footer.text += "      Imported songs: " + ProjectSettings.globalize_path(Global.USER_DIR)
	file_dialog.files_selected.connect(_on_files_imported)
	Global.song_analyzed.connect(_on_song_analyzed)
	Global.analysis_queue_changed.connect(func(_n): _update_status())
	_wire_sounds(self)
	_refresh()


func _process(delta: float) -> void:
	_t += delta
	# menu stars pulse at the selected song's tempo
	var bpm := Global.effective_bpm(Global.selected_song) if not Global.selected_song.is_empty() else 0.0
	if bpm > 0.0:
		_sf.bpm = bpm
		_sf.beat = _t * bpm / 60.0
	else:
		_sf.beat = -1.0
	if Global.queue_size() > 0:
		_update_status()


func _refresh() -> void:
	Global.scan_songs()
	_fill_list()
	if Global.songs.is_empty():
		info.text = "No songs found. Use Import songs… or put .mid / .wav files in:\n" + ProjectSettings.globalize_path(Global.USER_DIR)
		play_btn.disabled = true
		return
	play_btn.disabled = false
	var idx := clampi(Global.last_song_index, 0, Global.songs.size() - 1)
	song_list.select(idx)
	_on_song_selected(idx)
	song_list.grab_focus()


func _fill_list() -> void:
	var keep := song_list.get_selected_items()
	song_list.clear()
	for s in Global.songs:
		var tags := []
		if s.mid != "":
			tags.append("MIDI")
		if s.wav != "":
			tags.append("WAV")
		var b := Global.effective_bpm(s)
		var bpm_txt := (Global.fmt_bpm(b) + " BPM") if b > 0.0 else ("analysing…" if Global.is_analyzing(s) else "—")
		song_list.add_item("%s    [%s]   %s   · %s" % [s.title, "+".join(tags), bpm_txt, s.where])
	if keep.size() > 0 and keep[0] < song_list.item_count:
		song_list.select(keep[0])
	_update_status()


func _update_status() -> void:
	var n := Global.queue_size()
	if n > 0:
		status.text = "Analysing BPM… %d song(s) left  (%d%%)" % [n, int(Global.analysis_progress[0] * 100.0)]
	else:
		status.text = "%d songs · all analysed" % Global.songs.size()


func _on_song_analyzed(idx: int) -> void:
	_fill_list()
	if idx >= 0 and idx == Global.last_song_index:
		_on_song_selected(idx)


func _on_song_selected(i: int) -> void:
	var s: Dictionary = Global.songs[i]
	Global.selected_song = s
	Global.last_song_index = i
	var files := []
	if s.mid != "":
		files.append(s.mid.get_file())
	if s.wav != "":
		files.append(s.wav.get_file())
	info.text = "%s\n%s   (%s)" % [s.title, "  +  ".join(files), s.where]
	_update_bpm_label()
	_source_ids = Global.available_sources(s)
	source_opt.clear()
	for id in _source_ids:
		source_opt.add_item(Global.SOURCE_NAMES[id])
	var keep := _source_ids.find(Global.selected_source)
	if keep < 0:
		keep = 0
		Global.selected_source = _source_ids[0]
	source_opt.select(keep)


func _update_bpm_label() -> void:
	var s := Global.selected_song
	var inf := Global.song_info(s)
	var m := Global.bpm_mult(s)
	if inf.is_empty():
		bpm_label.text = "BPM: analysing…"
		return
	var parts := []
	if float(inf.get("midi_bpm", 0.0)) > 0.0:
		parts.append("MIDI " + Global.fmt_bpm(float(inf.midi_bpm) * m))
	if float(inf.get("wav_bpm", 0.0)) > 0.0:
		parts.append("WAV " + Global.fmt_bpm(float(inf.wav_bpm) * m))
	if float(s.get("bpm", 0.0)) > 0.0:
		parts = ["%s %s" % [Global.fmt_bpm(float(s.bpm) * m), s.bpm_source]]
	var length: float = inf.get("length", 0.0)
	bpm_label.text = "BPM  %s   ·   %d:%02d%s" % [" / ".join(parts), int(length) / 60, int(length) % 60, ("   (×%s)" % str(m)) if m != 1.0 else ""]
	if inf.get("error", "") != "":
		bpm_label.text += "\n" + inf.error
	var eb := Global.effective_bpm(s)
	if eb > 0.0:
		bpm_spin.set_value_no_signal(eb)


func _change_mult(f: float) -> void:
	var s := Global.selected_song
	if s.is_empty():
		return
	Global.set_bpm_mult(s, Global.bpm_mult(s) * f)
	_update_bpm_label()
	_fill_list()


func _set_bpm(v: float) -> void:
	var s := Global.selected_song
	if s.is_empty():
		return
	var idx := Global.last_song_index
	Global.set_bpm_override(s, v)
	_fill_list()
	idx = clampi(idx, 0, Global.songs.size() - 1)
	song_list.select(idx)
	_on_song_selected(idx)


func _on_files_imported(paths: PackedStringArray) -> void:
	var n := Global.import_files(paths)
	_fill_list()
	status.text = "Imported %d file(s) — analysing BPM…" % n


func _play() -> void:
	if Global.selected_song.is_empty():
		return
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func _wire_sounds(node: Node) -> void:
	for c in node.get_children():
		if c is BaseButton:
			c.pressed.connect(func(): Assets.play("ui_select"))
			c.focus_entered.connect(func(): Assets.play("ui_move", -6.0))
		_wire_sounds(c)
	if node == self:
		song_list.item_selected.connect(func(_i): Assets.play("ui_move", -6.0))
