@tool
extends Node2D
## The ship. Arrow keys / left stick to move, hold Space/Shift to focus (slow + show hitbox).
## Sprites: ship.png, ship_flame.png. Numbers come from assets/gameplay.json "player".

var bounds := Rect2(16, 300, 828, 400)
var speed_mult := 1.0
var focused := false
var invuln := 0.0
var alive := true
var beat := 0.0
var hitbox := 4.0
var _t := 0.0


func _ready() -> void:
	hitbox = float(Assets.gp("player", "hitbox_radius", 4.0))


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		beat = Time.get_ticks_msec() / 1000.0 * 2.2
		queue_redraw()
		return
	_t += delta
	invuln = maxf(0.0, invuln - delta)
	if alive:
		var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
		focused = Input.is_action_pressed("focus")
		var base: float = Assets.gp("player", "speed", 300.0)
		var fm: float = Assets.gp("player", "focus_multiplier", 0.42)
		position += dir * base * speed_mult * (fm if focused else 1.0) * delta
		position.x = clampf(position.x, bounds.position.x, bounds.end.x)
		position.y = clampf(position.y, bounds.position.y, bounds.end.y)
	queue_redraw()


func _draw() -> void:
	if not alive:
		return
	if invuln > 0.0 and int(_t * 20.0) % 2 == 0:
		return
	var s := Assets.size("ship_scale")
	# flame pulses on 8th notes
	var f8 := beat * 2.0 - floorf(beat * 2.0)
	var flame := 0.7 + 0.45 * (1.0 - f8) + randf() * 0.1
	draw_set_transform(Vector2(0, 9) * s, 0.0, Vector2(s, s * flame))
	Assets.draw_slot(self, "ship_flame")
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(s, s))
	Assets.draw_slot(self, "ship")
	draw_set_transform(Vector2.ZERO)
	if focused:
		draw_arc(Vector2.ZERO, 22.0, 0, TAU, 32, Color(0.6, 1, 1, 0.35), 1.5)
		draw_circle(Vector2.ZERO, hitbox + 1.5, Color(1, 1, 1))
		draw_circle(Vector2.ZERO, hitbox, Color(1.0, 0.2, 0.4))
