extends Node2D
## Helper for bake_assets.gd: draws one built-in art part.
const ProceduralArt = preload("res://scripts/procedural_art.gd")
var part := ""

func _draw() -> void:
	ProceduralArt.draw(self, part)
