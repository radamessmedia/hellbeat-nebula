@tool
extends EditorPlugin
## Registers the .mid importer so MIDI songs appear in the FileSystem dock.

var _midi_importer: EditorImportPlugin


func _enter_tree() -> void:
	_midi_importer = preload("res://addons/hellbeat_tools/midi_import.gd").new()
	add_import_plugin(_midi_importer)


func _exit_tree() -> void:
	remove_import_plugin(_midi_importer)
	_midi_importer = null
