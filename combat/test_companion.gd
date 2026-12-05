extends Node2D

const EnemyBody = preload("res://combat/enemy.gd")
const Weapon = preload("res://combat/weapon.gd")
const Lineup = preload("res://combat/companion_lineup.gd")
const ManualFireModel = preload("res://combat/manual_fire_model.gd")
const TargetChoiceModel = preload("res://combat/target_choice_model.gd")
const MAX_MODEL_WAIT := 1.0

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
var body_color: Color = Lineup.UNIT_COLORS["machine_gun"]
var fire_model: ManualFireModel
var target_model: TargetChoiceModel
var _nearest_enemy: EnemyBody
var _targets_in_range := 0
var _combat_time := 0.0
var _last_shot_at := -1.0
var _next_decision_at := 0.0
var _decision_target_id := 0
var _waiting_since := -1.0


func _ready() -> void:
	orbit_angle = deg_to_rad(start_angle_degrees)
	position = Vector2.from_angle(orbit_angle) * orbit_radius


func _physics_process(delta: float) -> void:
	_combat_time += delta
	orbit_angle = fposmod(orbit_angle + TAU * delta / orbit_period, TAU)
	position = Vector2.from_angle(orbit_angle) * orbit_radius

	target_scan_remaining -= delta
	if target_scan_remaining <= 0.0:
		target = _find_target()
		target_scan_remaining = target_scan_interval

	if not is_instance_valid(target) or target.health <= 0:
		_decision_target_id = 0
		_waiting_since = -1.0
		return

	var direction := target.global_position - weapon.global_position
	if direction.length_squared() > targeting_range * targeting_range or direction.is_zero_approx():
		_decision_target_id = 0
		_waiting_since = -1.0
		return

	aim = to_local(target.global_position).normalized()
	queue_redraw()
	if not weapon.can_fire():
		return
	if fire_model != null and not _model_allows_fire(direction.length()):
		return
	if weapon.try_fire(direction):
		_last_shot_at = _combat_time
		_decision_target_id = 0
		_waiting_since = -1.0


func _model_allows_fire(distance: float) -> bool:
	if fire_model.always_fire:
		return true
	if _waiting_since < 0.0:
		_waiting_since = _combat_time
	if _combat_time - _waiting_since >= MAX_MODEL_WAIT:
		return true
	if _decision_target_id == target.get_instance_id() and _combat_time < _next_decision_at:
		return false
	_decision_target_id = target.get_instance_id()
	_next_decision_at = _combat_time + fire_model.window_seconds
	var seconds_since_shot := -1.0 if _last_shot_at < 0.0 else _combat_time - _last_shot_at
	var reference := target
	if fire_model.uses_group_features and is_instance_valid(_nearest_enemy) and _nearest_enemy.health > 0.0:
		var nearest_distance := weapon.global_position.distance_to(_nearest_enemy.global_position)
		if nearest_distance < distance:
			reference = _nearest_enemy
			distance = nearest_distance
	return fire_model.should_fire(
		distance / targeting_range, seconds_since_shot, EnemyBody.Kind.keys()[reference.kind], _targets_in_range
	)


func _find_target() -> EnemyBody:
	var closest: EnemyBody
	_nearest_enemy = null
	_targets_in_range = 0
	if not is_instance_valid(enemies):
		return closest
	var range_squared := targeting_range * targeting_range
	var closest_distance_squared := INF
	var nearest_distance_squared := INF
	var best_score := -INF
	for child in enemies.get_children():
		var enemy := child as EnemyBody
		if enemy == null or enemy.health <= 0:
			continue
		var distance_squared := weapon.global_position.distance_squared_to(enemy.global_position)
		if distance_squared > range_squared or is_zero_approx(distance_squared):
			continue
		_targets_in_range += 1
		if distance_squared < nearest_distance_squared:
			_nearest_enemy = enemy
			nearest_distance_squared = distance_squared
		var score := 0.0
		if target_model != null:
			score = target_model.score(
				sqrt(distance_squared) / targeting_range, enemy.health / enemy.max_health, enemy.kind
			)
		if score > best_score or (score == best_score and distance_squared <= closest_distance_squared):
			closest = enemy
			closest_distance_squared = distance_squared
			best_score = score
	return closest


func _draw() -> void:
	draw_line(Vector2.ZERO, aim * 19.0, Color("#ffe1a4"), 4.0, true)
	draw_circle(Vector2.ZERO, 11.0, body_color, true, -1.0, true)
	draw_circle(Vector2.ZERO, 5.0, Color("#624422"), true, -1.0, true)
