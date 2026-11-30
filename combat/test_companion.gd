extends Node2D

const EnemyBody = preload("res://combat/enemy.gd")
const Weapon = preload("res://combat/weapon.gd")

@export_range(1.0, 200.0) var orbit_radius := 64.0
@export_range(0.1, 60.0) var orbit_period := 12.0
@export_range(0.0, 360.0) var start_angle_degrees := 0.0
@export_range(1.0, 480.0) var targeting_range := 240.0
@export_range(0.01, 1.0) var target_scan_interval := 0.1

@onready var weapon: Weapon = $Weapon

var orbit_angle := 0.0
var enemies: Node2D
var target: EnemyBody
var target_scan_remaining := 0.0
var aim := Vector2.RIGHT


func _ready() -> void:
	orbit_angle = deg_to_rad(start_angle_degrees)
	position = Vector2.from_angle(orbit_angle) * orbit_radius


func _physics_process(delta: float) -> void:
	orbit_angle = fposmod(orbit_angle + TAU * delta / orbit_period, TAU)
	position = Vector2.from_angle(orbit_angle) * orbit_radius

	target_scan_remaining -= delta
	if target_scan_remaining <= 0.0:
		target = _find_target()
		target_scan_remaining = target_scan_interval

	if not is_instance_valid(target) or target.health <= 0:
		return

	var direction := target.global_position - weapon.global_position
	if direction.length_squared() > targeting_range * targeting_range or direction.is_zero_approx():
		return

	aim = to_local(target.global_position).normalized()
	queue_redraw()
	weapon.try_fire(direction)


func _find_target() -> EnemyBody:
	var closest: EnemyBody
	if not is_instance_valid(enemies):
		return closest
	var closest_distance_squared := targeting_range * targeting_range
	for child in enemies.get_children():
		var enemy := child as EnemyBody
		if enemy == null or enemy.health <= 0:
			continue
		var distance_squared := weapon.global_position.distance_squared_to(enemy.global_position)
		if distance_squared <= closest_distance_squared:
			closest = enemy
			closest_distance_squared = distance_squared
	return closest


func _draw() -> void:
	draw_line(Vector2.ZERO, aim * 19.0, Color("#ffe1a4"), 4.0, true)
	draw_circle(Vector2.ZERO, 11.0, Color("#f4bf68"), true, -1.0, true)
	draw_circle(Vector2.ZERO, 5.0, Color("#624422"), true, -1.0, true)
