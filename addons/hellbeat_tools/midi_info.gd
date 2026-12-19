@tool
extends Resource
## What the editor shows when you click a .mid file. Read-only summary:
## edit the music itself in your DAW and save over the file - Godot re-imports it.

@export var bpm := 0.0
@export var length_seconds := 0.0
@export var beats_per_bar := 4
@export var note_count := 0
@export var track_names := PackedStringArray()
@export_multiline var summary := ""
