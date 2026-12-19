@tool
extends Node2D
## Starry background. Scroll speed follows the song's BPM and stars surge on every beat.
## Assets: sprites/star.png (optional), sprites/background.png (optional, drawn behind the stars),
## colors.background / colors.stars and sizes.star_count in theme.json.

@export var area := Rect2(0, 0, 1280, 720)
@export var count := -1         # -1 = theme.json star_count

var bpm := 120.0
var beat := -1.0                # song position in beats; <0 = idle drift (menus)
var _pos := PackedVector2Array()
var _depth := PackedFloat32Array()
var _tw := PackedFloat32Array()
var _time := 0.0
var _bg: Texture2D


func _ready() -> void:
	if count < 0:
		count = int(Assets.size("star_count"))
	var bg_path := "res://assets/sprites/background.png"
	if ResourceLoader.exists(bg_path):
		_bg = load(bg_path)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in count:
		_pos.append(Vector2(rng.randf_range(area.position.x, area.end.x), rng.randf_range(area.position.y, area.end.y)))
		_depth.append(pow(rng.randf(), 2.2))
		_tw.append(rng.randf() * TAU)


func surge() -> float:
	if beat < 0.0:
		return 0.0
	var f := beat - floorf(beat)
	var bar := int(floorf(beat)) % 4 == 0
	return pow(1.0 - f, 2.5) * (1.0 if bar else 0.55)


func _process(delta: float) -> void:
	_time += delta
	var sg := surge()
	var base := 40.0 * (bpm / 120.0) + sg * 170.0
	for i in _pos.size():
		var p := _pos[i]
		p.y += base * (0.15 + _depth[i] * 1.6) * delta
		if p.y > area.end.y:
			p.y = area.position.y - 2.0
			p.x = randf_range(area.position.x, area.end.x)
		_pos[i] = p
	queue_redraw()


func _draw() -> void:
	draw_rect(area, Assets.color("background"))
	if _bg:
		draw_texture_rect(_bg, area, false)
	var sc := Assets.color("stars")
	var star := Assets.tex("star")
	var sg := surge()
	for i in _pos.size():
		var d := _depth[i]
		var tw := 0.75 + 0.25 * sin(_time * (1.5 + d * 3.0) + _tw[i])
		var a := (0.25 + d * 0.75) * tw
		var r := 0.6 + d * 1.5
		var col := Color(sc, a)
		if d > 0.7 and sg > 0.05:
			draw_line(_pos[i], _pos[i] - Vector2(0, sg * 14.0 * d), Color(col, a * 0.6), r)
		if star:
			draw_texture_rect(star, Rect2(_pos[i] - Vector2(r, r) * 1.6, Vector2(r, r) * 3.2), false, col)
		else:
			draw_circle(_pos[i], r, col)
