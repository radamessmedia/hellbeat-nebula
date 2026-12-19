extends SceneTree
## Writes the built-in vector art to assets/sprites/*.png so it can be edited.
## Needs a real renderer (not --headless):
##   godot --path . --script res://scripts/dev/bake_assets.gd            (only missing files)
##   godot --path . --script res://scripts/dev/bake_assets.gd -- --force (overwrite all)
## Rendered at 2x for crisp edits; the game stretches any size to the slot.

const ProceduralArt = preload("res://scripts/procedural_art.gd")
const Canvas = preload("res://scripts/dev/bake_canvas.gd")
const SCALE := 2

func _initialize() -> void:
	_bake.call_deferred()

func _bake() -> void:
	var force := "--force" in OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute("res://assets/sprites")
	var n := 0
	for slot in ProceduralArt.PARTS:
		var out := "res://assets/sprites/%s.png" % slot
		if FileAccess.file_exists(out) and not force:
			continue
		var info: Array = ProceduralArt.PARTS[slot]
		var vp := SubViewport.new()
		vp.size = Vector2i(info[0] * SCALE)
		vp.transparent_bg = true
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		var c := Canvas.new()
		c.part = slot
		c.position = info[1] * SCALE
		c.scale = Vector2(SCALE, SCALE)
		vp.add_child(c)
		root.add_child(vp)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		img.save_png(ProjectSettings.globalize_path(out))
		vp.queue_free()
		n += 1
		print("baked ", out, " ", img.get_size())
	print("done, %d files" % n)
	quit()
