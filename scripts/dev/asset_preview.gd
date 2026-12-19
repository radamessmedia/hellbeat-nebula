@tool
extends Node2D
## ASSET PREVIEW: open scenes/asset_preview.tscn in the editor to see every replaceable asset at once.
## - every sprite slot (your PNG if present, otherwise the built-in art), with its size and anchor
## - bullets and lasers drawn by the real energy shaders, with the colours from theme.json
## - every colour in theme.json as a swatch, and the list of sound effects
## It redraws itself every second, so a PNG you re-save (or a colour you change in theme.json)
## shows up here right away. Works in the editor and when run (F6).

const ProceduralArt = preload("res://scripts/procedural_art.gd")
const CELL := Vector2(170, 150)
const COLS := 6
const KINDS := ["bullet_kick", "bullet_snare", "bullet_tom", "bullet_crash", "bullet_lead", "bullet_lead2", "bullet_harmony", "bullet_player", "bullet_power"]

var _font: Font
var _theme := {}
var _refresh := 0.0
var _fx_layer: Node2D
var _laser_layer: Node2D
var _white: Texture2D
var _fx_y := 0.0
var _tex := {}      # keep a reference to each texture, or Godot frees it before it's drawn


func _ready() -> void:
	_font = ThemeDB.fallback_font
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	_white = ImageTexture.create_from_image(img)
	_reload_theme()
	_build_fx_layers()
	set_process(true)


func _process(delta: float) -> void:
	_refresh += delta
	if _refresh > 1.0:
		_refresh = 0.0
		_reload_theme()
		_apply_shader_params()
	queue_redraw()
	if _fx_layer:
		_fx_layer.queue_redraw()
	if _laser_layer:
		_laser_layer.queue_redraw()


func _reload_theme() -> void:
	if FileAccess.file_exists("res://assets/theme.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://assets/theme.json"))
		if d is Dictionary:
			_theme = d


func _build_fx_layers() -> void:
	for c in get_children():
		c.queue_free()
	_laser_layer = Node2D.new()
	var lm := ShaderMaterial.new()
	lm.shader = load("res://assets/shaders/energy_laser.gdshader")
	_laser_layer.material = lm
	_laser_layer.draw.connect(_draw_lasers)
	add_child(_laser_layer)
	_fx_layer = Node2D.new()
	var bm := ShaderMaterial.new()
	bm.shader = load("res://assets/shaders/energy_bullet.gdshader")
	_fx_layer.material = bm
	_fx_layer.draw.connect(_draw_bullets)
	add_child(_fx_layer)
	_apply_shader_params()


func _apply_shader_params() -> void:
	if _fx_layer == null:
		return
	var ec: Dictionary = _theme.get("energy_colors", {})
	var img := Image.create(KINDS.size(), 3, false, Image.FORMAT_RGBA8)
	for k in KINDS.size():
		var cols: Array = ec.get(KINDS[k], ["#ffffff", "#ff80ff", "#8020ff"])
		for row in 3:
			img.set_pixel(k, row, Color.html(cols[mini(row, cols.size() - 1)]))
	var bm: ShaderMaterial = _fx_layer.material
	bm.set_shader_parameter("palette", ImageTexture.create_from_image(img))
	bm.set_shader_parameter("quad_scale", 8.0)
	var fx: Dictionary = _theme.get("energy_fx", {})
	for k in ["glow", "halo_falloff", "motes", "mote_brightness", "mote_size_px", "flicker", "wobble"]:
		if fx.has(k):
			bm.set_shader_parameter(k, float(fx[k]))
	var lm: ShaderMaterial = _laser_layer.material
	var lc: Dictionary = _theme.get("laser_colors", {})
	for k in lc:
		if not String(k).begins_with("_"):
			lm.set_shader_parameter(k, Color.html(lc[k]))


func _draw() -> void:
	var ink := Color(0.9, 0.92, 1.0)
	var dim := Color(0.6, 0.58, 0.8)
	draw_rect(Rect2(-20, -80, COLS * CELL.x + 40, 2400), Color(0.02, 0.01, 0.05))
	draw_string(_font, Vector2(0, -40), "HELLBEAT NEBULA - ASSET PREVIEW", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, ink)
	draw_string(_font, Vector2(0, -14), "Sprites live in assets/sprites/<slot>.png (green = your PNG, grey = built-in art). Colours/sizes: assets/theme.json. Sounds: assets/sfx.", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, dim)
	var i := 0
	for slot in ProceduralArt.PARTS:
		var info: Array = ProceduralArt.PARTS[slot]
		var size: Vector2 = info[0]
		var anchor: Vector2 = info[1]
		var cell := Vector2(i % COLS, i / COLS) * CELL
		var path := "res://assets/sprites/%s.png" % slot
		if not _tex.has(slot) or _refresh == 0.0:
			_tex[slot] = load(path) if ResourceLoader.exists(path) else null
		var tex: Texture2D = _tex[slot]
		draw_rect(Rect2(cell, CELL - Vector2(8, 8)), Color(0.08, 0.05, 0.14))
		draw_rect(Rect2(cell, CELL - Vector2(8, 8)), Color(0.3, 0.9, 0.5) if tex else Color(0.4, 0.4, 0.5), false, 1.5)
		var sc := minf(minf((CELL.x - 30) / size.x, 90.0 / size.y), 2.0)
		var centre := cell + Vector2((CELL.x - 8) * 0.5, 62) - (size * 0.5 - anchor) * sc
		draw_set_transform(centre, 0.0, Vector2(sc, sc))
		if tex:
			draw_texture_rect(tex, Rect2(-anchor, size), false)
		else:
			ProceduralArt.draw(self, slot)
		draw_set_transform(Vector2.ZERO)
		draw_string(_font, cell + Vector2(8, CELL.y - 30), slot, HORIZONTAL_ALIGNMENT_LEFT, CELL.x - 16, 13, ink)
		draw_string(_font, cell + Vector2(8, CELL.y - 14), "%dx%d  %s" % [size.x, size.y, "PNG" if tex else "built-in"], HORIZONTAL_ALIGNMENT_LEFT, CELL.x - 16, 11, dim)
		i += 1
	var y := (ceilf(float(i) / COLS)) * CELL.y + 30.0
	draw_string(_font, Vector2(0, y), "ENERGY SHADERS  (assets/shaders, colours: theme.json energy_colors / laser_colors, knobs: energy_fx)", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ink)
	_fx_y = y + 70.0
	for k in KINDS.size():
		draw_string(_font, Vector2(15 + k * 110, _fx_y + 70), KINDS[k].replace("bullet_", ""), HORIZONTAL_ALIGNMENT_CENTER, 80, 12, dim)
	y = _fx_y + 220.0
	draw_string(_font, Vector2(0, y), "THEME COLOURS  (assets/theme.json -> colors)", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ink)
	var colors: Dictionary = _theme.get("colors", {})
	var j := 0
	for key in colors:
		if String(key).begins_with("_"):
			continue
		var p := Vector2((j % 5) * 205, y + 20 + (j / 5) * 34)
		draw_rect(Rect2(p, Vector2(26, 22)), Color.html(colors[key]))
		draw_rect(Rect2(p, Vector2(26, 22)), Color(1, 1, 1, 0.3), false, 1.0)
		draw_string(_font, p + Vector2(34, 16), String(key), HORIZONTAL_ALIGNMENT_LEFT, 165, 12, ink)
		j += 1
	y += 40 + ceilf(j / 5.0) * 34 + 20
	draw_string(_font, Vector2(0, y), "SOUND EFFECTS  (assets/sfx - click one in the FileSystem dock to play it in the Inspector)", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ink)
	var muted: Array = _theme.get("sfx_muted", [])
	var names := []
	var da := DirAccess.open("res://assets/sfx")
	if da:
		for f in da.get_files():
			if f.get_extension() in ["wav", "ogg", "mp3"]:
				names.append(f.get_basename())
	names.sort()
	for k in names.size():
		var p := Vector2((k % 4) * 255, y + 28 + (k / 4) * 22)
		var m: bool = names[k] in muted
		draw_string(_font, p, names[k] + ("  (muted)" if m else ""), HORIZONTAL_ALIGNMENT_LEFT, 250, 13, dim if m else ink)


func _draw_bullets() -> void:
	var ec: Dictionary = _theme.get("energy_colors", {})
	for k in KINDS.size():
		var r := 16.0
		var sz := r * 8.0
		var c := Vector2(55 + k * 110, _fx_y)
		_fx_layer.draw_texture_rect(_white, Rect2(c - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), false,
			Color((k + 0.5) / 16.0, 0.13 * k, r / 32.0, 1.0))


func _draw_lasers() -> void:
	var y := _fx_y + 120.0
	_laser_layer.draw_texture_rect(_white, Rect2(0, y - 10, 480, 20), false, Color(0.0, 0.8, 0.2, 1.0))
	_laser_layer.draw_texture_rect(_white, Rect2(520, y - 32, 480, 64), false, Color(1.0, 0.32, 0.4, 1.0))
