extends Node2D

const ProjectileBody = preload("res://combat/projectile.gd")
const WeaponStats = preload("res://combat/weapon_stats.gd")
const PROJECTILE_SCENE := preload("res://combat/projectile.tscn")

@export var shot_interval := 0.12
@export var damage := 3
@export_range(1, 100, 1) var magazine_size := 30
@export_range(0.01, 10.0, 0.01) var reload_duration := 1.5
@export var ammo_ring_radius := 19.0

var sound_id := "machine_gun"
var ally_sound := false
var projectiles: Node2D
var cooldown := 0.0
var damage_multiplier := 1.0
var reload_time_reduction := 0.0
var reload_time_multiplier := 1.0
var shot_interval_multiplier := 1.0
var extra_rounds := 0
var extra_hits := 0
var stats: WeaponStats:
	set(value):
		stats = value
		rounds_remaining = _magazine_capacity()
		reload_remaining = 0.0
		queue_redraw()
var rounds_remaining := 0
var reload_remaining := 0.0


func _ready() -> void:
	rounds_remaining = _magazine_capacity()


func _physics_process(delta: float) -> void:
	cooldown = maxf(0.0, cooldown - delta)
	if reload_remaining > 0.0:
		reload_remaining = maxf(0.0, reload_remaining - delta)
		if is_zero_approx(reload_remaining):
			reload_remaining = 0.0
			rounds_remaining = _magazine_capacity()
			SoundEffects.play("reload_done", ally_sound)
		queue_redraw()


func can_fire() -> bool:
	return projectiles != null and cooldown <= 0.0 and reload_remaining <= 0.0 and rounds_remaining > 0


func start_reload() -> void:
	if reload_remaining > 0.0 or rounds_remaining >= _magazine_capacity():
		return
	reload_remaining = _reload_duration()
	SoundEffects.play("reload_start", ally_sound)
	queue_redraw()


func try_fire(direction: Vector2) -> bool:
	if not can_fire() or direction.is_zero_approx():
		return false
	var aim := direction.normalized()
	_spawn_projectile(aim)
	if stats != null and stats.spread_degrees > 0.0:
		var spread := deg_to_rad(stats.spread_degrees)
		_spawn_projectile(aim.rotated(-spread))
		_spawn_projectile(aim.rotated(spread))
	cooldown = (stats.shot_interval if stats != null else shot_interval) * shot_interval_multiplier
	rounds_remaining -= 1
	SoundEffects.play(sound_id, ally_sound)
	if rounds_remaining == 0:
		start_reload()
	queue_redraw()
	return true


func _magazine_capacity() -> int:
	return (stats.magazine_size if stats != null else magazine_size) + extra_rounds


func _reload_duration() -> float:
	var base_duration := stats.reload_duration if stats != null else reload_duration
	return maxf(0.01, (base_duration - reload_time_reduction) * reload_time_multiplier)


func _draw() -> void:
	var reloading := reload_remaining > 0.0
	var progress := 1.0 - reload_remaining / _reload_duration() if reloading else float(rounds_remaining) / _magazine_capacity()
	var start_angle := -PI / 2.0
	draw_arc(Vector2.ZERO, ammo_ring_radius, start_angle, start_angle + TAU, 48, Color("#263948"), 2.0, true)
	if progress > 0.0:
		var color := Color("#ffca73") if reloading else Color("#e9f8ff")
		draw_arc(Vector2.ZERO, ammo_ring_radius, start_angle, start_angle + TAU * progress, 48, color, 2.0, true)


func _spawn_projectile(direction: Vector2) -> void:
	var projectile := PROJECTILE_SCENE.instantiate() as ProjectileBody
	projectile.direction = direction
	projectile.damage = damage * damage_multiplier
	if stats != null:
		projectile.damage = stats.damage * damage_multiplier
		if stats.range_px > 0.0:
			projectile.lifetime = stats.range_px / projectile.speed
	projectile.remaining_hits = (stats.max_hits if stats != null else projectile.remaining_hits) + extra_hits
	projectile.position = projectiles.to_local(global_position)
	projectiles.add_child(projectile)
