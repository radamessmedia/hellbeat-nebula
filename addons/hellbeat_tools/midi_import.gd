@tool
extends EditorImportPlugin
## Imports .mid/.midi files as a MidiInfo summary so they are listed (and inspectable) in Godot.
## The game itself still reads the original .mid file at runtime.

const MidiParser = preload("res://scripts/midi_parser.gd")
const MidiInfo = preload("res://addons/hellbeat_tools/midi_info.gd")


func _get_importer_name() -> String:
	return "hellbeat.midi"


func _get_visible_name() -> String:
	return "MIDI song (Hellbeat)"


func _get_recognized_extensions() -> PackedStringArray:
	return PackedStringArray(["mid", "midi"])


func _get_save_extension() -> String:
	return "res"


func _get_resource_type() -> String:
	return "Resource"


func _get_preset_count() -> int:
	return 1


func _get_preset_name(_preset_index: int) -> String:
	return "Default"


func _get_import_options(_path: String, _preset_index: int) -> Array[Dictionary]:
	return []


func _get_option_visibility(_path: String, _option_name: StringName, _options: Dictionary) -> bool:
	return true


func _get_priority() -> float:
	return 1.0


func _get_import_order() -> int:
	return 0


func _import(source_file: String, save_path: String, _options: Dictionary, _platform_variants: Array[String], _gen_files: Array[String]) -> Error:
	var midi := MidiParser.parse(FileAccess.get_file_as_bytes(source_file))
	var info := MidiInfo.new()
	if midi.ok:
		info.bpm = snappedf(midi.bpm, 0.01)
		info.length_seconds = snappedf(midi.length, 0.01)
		info.beats_per_bar = midi.beats_per_bar
		info.note_count = midi.notes.size()
		info.track_names = PackedStringArray(midi.track_names)
		var per_track := {}
		for n in midi.notes:
			per_track[n.track] = int(per_track.get(n.track, 0)) + 1
		var lines := ["%.1f BPM  ·  %d:%02d  ·  %d notes" % [midi.bpm, int(midi.length) / 60, int(midi.length) % 60, midi.notes.size()]]
		for t in midi.track_names.size():
			var nm: String = midi.track_names[t] if midi.track_names[t] != "" else "(unnamed)"
			lines.append("track %d  %s  -  %d notes" % [t, nm, int(per_track.get(t, 0))])
		info.summary = "\n".join(lines)
	else:
		info.summary = "Could not read: " + str(midi.error)
	return ResourceSaver.save(info, "%s.%s" % [save_path, _get_save_extension()])
