extends Node2D

const ProjectileBody = preload("res://combat/projectile.gd")
const WeaponStats = preload("res://combat/weapon_stats.gd")
const PROJECTILE_SCENE := preload("res://combat/projectile.tscn")

@export var shot_interval := 0.12
@export var damage := 3

var projectiles: Node2D
var cooldown := 0.0
var damage_multiplier := 1.0
var stats: WeaponStats


func _physics_process(delta: float) -> void:
	cooldown = maxf(0.0, cooldown - delta)


func try_fire(direction: Vector2) -> void:
	if projectiles == null or cooldown > 0.0 or direction.is_zero_approx():
		return
	var aim := direction.normalized()
	_spawn_projectile(aim)
	if stats != null and stats.spread_degrees > 0.0:
		var spread := deg_to_rad(stats.spread_degrees)
		_spawn_projectile(aim.rotated(-spread))
		_spawn_projectile(aim.rotated(spread))
	cooldown = stats.shot_interval if stats != null else shot_interval


func _spawn_projectile(direction: Vector2) -> void:
	var projectile := PROJECTILE_SCENE.instantiate() as ProjectileBody
	projectile.direction = direction
	projectile.damage = damage * damage_multiplier
	if stats != null:
		projectile.damage = stats.damage * damage_multiplier
		projectile.remaining_hits = stats.max_hits
		if stats.range_px > 0.0:
			projectile.lifetime = stats.range_px / projectile.speed
	projectile.position = projectiles.to_local(global_position)
	projectiles.add_child(projectile)
