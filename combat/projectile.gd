extends CharacterBody2D

@export var speed := 740.0
@export var lifetime := 0.65

var direction := Vector2.RIGHT
var damage := 0.0
var remaining_hits := 1
var ricochet := false
var penetration_bonus := 0.0
var hits_landed := 0
var bounce_target


func _physics_process(delta: float) -> void:
	if ricochet and hits_landed > 0:
		_move_to_bounce_target(delta)
		return
	var motion := direction * speed * minf(delta, lifetime)
	while not motion.is_zero_approx():
		var collision := move_and_collide(motion)
		if collision == null:
			break
		var target = collision.get_collider()
		target.take_damage(damage * (1.0 + penetration_bonus * hits_landed))
		hits_landed += 1
		remaining_hits -= 1
		if remaining_hits <= 0:
			queue_free()
			return
		if ricochet:
			bounce_target = _nearest_other_enemy(target)
			if bounce_target == null:
				queue_free()
			return
		add_collision_exception_with(target)
		motion = collision.get_remainder()
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()


func _nearest_other_enemy(first_target: Node2D) -> Node2D:
	var nearest: Node2D
	var nearest_distance := INF
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy == first_target or enemy.health <= 0.0 or enemy.is_queued_for_deletion():
			continue
		var distance := first_target.global_position.distance_squared_to(enemy.global_position)
		if distance < nearest_distance:
			nearest = enemy
			nearest_distance = distance
	return nearest


func _move_to_bounce_target(delta: float) -> void:
	if not is_instance_valid(bounce_target) or bounce_target.health <= 0.0 or bounce_target.is_queued_for_deletion():
		queue_free()
		return
	var offset: Vector2 = bounce_target.global_position - global_position
	var step := speed * delta
	if offset.length_squared() <= step * step:
		bounce_target.take_damage(damage)
		queue_free()
		return
	direction = offset.normalized()
	global_position += direction * step
	queue_redraw()


func _draw() -> void:
	draw_line(-direction * 9.0, Vector2.ZERO, Color("#f6b660"), 3.0, true)
	draw_circle(Vector2.ZERO, 4.0, Color("#ffe4a3"), true, -1.0, true)
