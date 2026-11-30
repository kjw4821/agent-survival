extends CharacterBody2D

@export var speed := 740.0
@export var lifetime := 0.65

var direction := Vector2.RIGHT
var damage := 0.0
var remaining_hits := 1


func _physics_process(delta: float) -> void:
	var motion := direction * speed * minf(delta, lifetime)
	while not motion.is_zero_approx():
		var collision := move_and_collide(motion)
		if collision == null:
			break
		var target = collision.get_collider()
		target.take_damage(damage)
		remaining_hits -= 1
		if remaining_hits <= 0:
			queue_free()
			return
		add_collision_exception_with(target)
		motion = collision.get_remainder()
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()


func _draw() -> void:
	draw_line(-direction * 9.0, Vector2.ZERO, Color("#f6b660"), 3.0, true)
	draw_circle(Vector2.ZERO, 4.0, Color("#ffe4a3"), true, -1.0, true)
