extends Control

const Learning = preload("res://combat/companion_learning.gd")
const Lineup = preload("res://combat/companion_lineup.gd")

var weapons := []
var angle := 0.0
var aim_angle := -PI / 6


func _ready() -> void:
	weapons = Learning.unlocked_roster().values()


func _process(delta: float) -> void:
	angle = fposmod(angle + TAU * delta / 12.0, TAU)
	var to_pointer := get_local_mouse_position() - size * 0.5
	if to_pointer.length_squared() > 1.0:
		aim_angle = lerp_angle(aim_angle, to_pointer.angle(), 1.0 - exp(-18.0 * delta))
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.32
	draw_arc(center, radius, 0, TAU, 128, Color("#375962"), 1.5, true)
	var aim := Vector2.from_angle(aim_angle)
	draw_line(center, center + aim * 48, Color("#d8fff9"), 9, true)
	draw_circle(center, 29, Lineup.UNIT_COLORS.machine_gun, true, -1, true)
	draw_circle(center, 28, Color.WHITE, false, 3, true)
	draw_circle(center, 10, Color("#284a59"), true, -1, true)
	for i in weapons.size():
		var facing := Vector2.from_angle(angle + TAU * i / weapons.size())
		var pos := center + facing * radius
		draw_line(pos, pos + facing * 28, Color("#ffe1a4"), 6, true)
		draw_circle(pos, 16, Lineup.UNIT_COLORS[weapons[i]], true, -1, true)
		draw_circle(pos, 7, Color("#624422"), true, -1, true)
