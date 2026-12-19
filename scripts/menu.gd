extends Control
## Song select menu (built in code). Title/subtitle/colours/fonts come from assets/theme.json
## and assets/fonts; menu sounds from assets/sfx (ui_move, ui_select).

const Starfield = preload("res://scripts/starfield.gd")

var song_list: ItemList
var info: Label
var bpm_label: Label
var status: Label
var source_opt: OptionButton
var diff_opt: OptionButton
var offset_spin: SpinBox
var play_btn: Button
var half_btn: Button
var double_btn: Button
var bpm_spin: SpinBox
var file_dialog: FileDialog
var _source_ids: Array = []
var _sf: Node2D
var _t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_sf = Starfield.new()
	_sf.area = Rect2(0, 0, 1280, 720)
	_sf.count = int(Assets.size("star_count") * 1.3)
	add_child(_sf)
	theme = _make_theme()

	var title := Label.new()
	title.text = Assets.theme_cfg.title
	title.position = Vector2(0, 26)
	title.size = Vector2(1280, 70)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if Assets.title_font:
		title.add_theme_font_override("font", Assets.title_font)
		title.add_theme_font_size_override("font_size", 44)
	else:
		title.add_theme_font_size_override("font_size", 56)
	title.add_theme_color_override("font_color", Assets.color("title"))
	title.add_theme_color_override("font_outline_color", Assets.color("title_outline"))
	title.add_theme_constant_override("outline_size", 14)
	add_child(title)
	var sub := Label.new()
	sub.text = Assets.theme_cfg.subtitle
	sub.position = Vector2(0, 100)
	sub.size = Vector2(1280, 30)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", Assets.color("subtitle"))
	add_child(sub)

	# --- song list
	var left := _panel(Rect2(70, 140, 560, 538))
	var lv := VBoxContainer.new()
	left.add_child(lv)
	lv.add_child(_caption("SELECT SONG"))
	song_list = ItemList.new()
	song_list.custom_minimum_size = Vector2(520, 360)
	song_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	song_list.item_selected.connect(_on_song_selected)
	song_list.item_activated.connect(func(_i): _play())
	lv.add_child(song_list)
	status = Label.new()
	status.add_theme_font_size_override("font_size", 13)
	status.add_theme_color_override("font_color", Assets.color("text_dim"))
	lv.add_child(status)
	var hb := HBoxContainer.new()
	lv.add_child(hb)
	var import_btn := Button.new()
	import_btn.text = "Import songs…"
	import_btn.pressed.connect(_open_import)
	hb.add_child(import_btn)
	var rescan := Button.new()
	rescan.text = "Rescan"
	rescan.pressed.connect(_refresh)
	hb.add_child(rescan)
	var open := Button.new()
	open.text = "Open folder"
	open.pressed.connect(Global.open_user_songs_folder)
	hb.add_child(open)

	# --- options
	var right := _panel(Rect2(660, 140, 550, 538))
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 7)
	right.add_child(rv)
	info = Label.new()
	info.custom_minimum_size = Vector2(500, 52)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(info)
	var bh := HBoxContainer.new()
	bpm_label = Label.new()
	bpm_label.custom_minimum_size = Vector2(300, 0)
	bpm_label.add_theme_color_override("font_color", Assets.color("accent"))
	bh.add_child(bpm_label)
	half_btn = Button.new()
	half_btn.text = "½ BPM"
	half_btn.tooltip_text = "Detected tempo is double the real one"
	half_btn.pressed.connect(func(): _change_mult(0.5))
	bh.add_child(half_btn)
	double_btn = Button.new()
	double_btn.text = "2× BPM"
	double_btn.tooltip_text = "Detected tempo is half the real one"
	double_btn.pressed.connect(func(): _change_mult(2.0))
	bh.add_child(double_btn)
	rv.add_child(bh)
	# exact tempo, for songs the detector gets wrong (also: put "128bpm" at the end of the file name)
	var th := HBoxContainer.new()
	th.add_child(_caption("Tempo  "))
	bpm_spin = SpinBox.new()
	bpm_spin.min_value = 40.0
	bpm_spin.max_value = 300.0
	bpm_spin.step = 0.1
	bpm_spin.suffix = "BPM"
	bpm_spin.custom_minimum_size = Vector2(130, 0)
	th.add_child(bpm_spin)
	var set_btn := Button.new()
	set_btn.text = "Set"
	set_btn.tooltip_text = "Use exactly this tempo (re-analyses the song)"
	set_btn.pressed.connect(func(): _set_bpm(bpm_spin.value))
	th.add_child(set_btn)
	var auto_btn := Button.new()
	auto_btn.text = "Auto"
	auto_btn.tooltip_text = "Back to the detected / file tempo"
	auto_btn.pressed.connect(func(): _set_bpm(0.0))
	th.add_child(auto_btn)
	rv.add_child(th)
	rv.add_child(_caption("Chart / audio source"))
	source_opt = OptionButton.new()
	source_opt.item_selected.connect(func(i): Global.selected_source = _source_ids[i])
	rv.add_child(source_opt)
	rv.add_child(_caption("Difficulty  (harder = faster shots, fewer power-ups)"))
	diff_opt = OptionButton.new()
	for d in Global.DIFFICULTY_NAMES:
		diff_opt.add_item(d)
	diff_opt.select(Global.difficulty)
	diff_opt.item_selected.connect(func(i): Global.difficulty = i)
	rv.add_child(diff_opt)
	var oh := HBoxContainer.new()
	oh.add_child(_caption("Audio offset (ms)  "))
	offset_spin = SpinBox.new()
	offset_spin.min_value = -300
	offset_spin.max_value = 300
	offset_spin.step = 5
	offset_spin.value = Global.audio_offset_ms
	offset_spin.value_changed.connect(func(v): Global.audio_offset_ms = int(v))
	oh.add_child(offset_spin)
	rv.add_child(oh)
	play_btn = Button.new()
	play_btn.text = "PLAY"
	play_btn.custom_minimum_size = Vector2(0, 50)
	if Assets.title_font:
		play_btn.add_theme_font_override("font", Assets.title_font)
		play_btn.add_theme_font_size_override("font_size", 22)
	else:
		play_btn.add_theme_font_size_override("font_size", 28)
	play_btn.pressed.connect(_play)
	rv.add_child(play_btn)
	rv.add_child(_caption("Mixer"))
	rv.add_child(Assets.make_mixer())
	var help := Label.new()
	help.text = "Move: arrows / stick   ·   Fire: Space on the beat   ·   Focus: Shift   ·   Lanes: A S D F   ·   Pause: Esc      Imported songs: " + ProjectSettings.globalize_path(Global.USER_DIR)
	help.position = Vector2(70, 688)
	help.size = Vector2(1140, 24)
	help.clip_text = true
	help.add_theme_font_size_override("font_size", 12)
	help.add_theme_color_override("font_color", Assets.color("text_dim"))
	add_child(help)

	file_dialog = FileDialog.new()
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.use_native_dialog = true
	file_dialog.title = "Import songs (.mid / .wav / .json)"
	file_dialog.filters = PackedStringArray(["*.mid, *.midi, *.wav, *.json ; Songs"])
	file_dialog.files_selected.connect(_on_files_imported)
	add_child(file_dialog)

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
		var bpm_txt := ("%d BPM" % int(round(b))) if b > 0.0 else ("analysing…" if Global.is_analyzing(s) else "—")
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
		parts.append("MIDI %.1f" % (float(inf.midi_bpm) * m))
	if float(inf.get("wav_bpm", 0.0)) > 0.0:
		parts.append("WAV %.1f" % (float(inf.wav_bpm) * m))
	var length: float = inf.get("length", 0.0)
	if float(s.get("bpm", 0.0)) > 0.0:
		parts = ["%.1f %s" % [float(s.bpm) * m, s.bpm_source]]
	bpm_label.text = "BPM  %s   ·   %d:%02d%s" % [" / ".join(parts), int(length) / 60, int(length) % 60, ("   (×%s)" % str(m)) if m != 1.0 else ""]
	var eb := Global.effective_bpm(s)
	if eb > 0.0:
		bpm_spin.set_value_no_signal(eb)
	if inf.get("error", "") != "":
		bpm_label.text += "\n" + inf.error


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


func _open_import() -> void:
	file_dialog.popup_centered_ratio(0.7)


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


func _panel(r: Rect2) -> PanelContainer:
	var p := PanelContainer.new()
	p.position = r.position
	p.custom_minimum_size = r.size
	p.size = r.size
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(Assets.color("panel_bg"), 0.86)
	sb.border_color = Assets.color("panel_border")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(18)
	p.add_theme_stylebox_override("panel", sb)
	add_child(p)
	return p


func _caption(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", Assets.color("text_dim"))
	l.add_theme_font_size_override("font_size", 14)
	return l


func _make_theme() -> Theme:
	var th := Theme.new()
	th.default_font = Assets.ui_font
	th.default_font_size = 17
	th.set_color("font_color", "Label", Assets.color("text"))
	var acc := Assets.color("accent")
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(acc.darkened(0.75), 0.95)
	normal.border_color = acc
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(4)
	normal.set_content_margin_all(8)
	var hover := normal.duplicate()
	hover.bg_color = acc.darkened(0.55)
	var focus := normal.duplicate()
	focus.bg_color = Color(0, 0, 0, 0)
	focus.border_color = Assets.color("title")
	focus.set_border_width_all(2)
	for cls in ["Button", "OptionButton"]:
		th.set_stylebox("normal", cls, normal)
		th.set_stylebox("hover", cls, hover)
		th.set_stylebox("pressed", cls, hover)
		th.set_stylebox("focus", cls, focus)
	var list_bg := StyleBoxFlat.new()
	list_bg.bg_color = Color(0.02, 0.0, 0.05, 0.7)
	list_bg.set_content_margin_all(6)
	th.set_stylebox("panel", "ItemList", list_bg)
	var sel := StyleBoxFlat.new()
	sel.bg_color = Color(acc.darkened(0.3), 0.8)
	th.set_stylebox("selected", "ItemList", sel)
	th.set_stylebox("selected_focus", "ItemList", sel)
	th.set_constant("v_separation", "ItemList", 10)
	return th
