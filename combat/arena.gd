extends Node2D

const RunState = preload("res://combat/run_state.gd")
const ManualFireLog = preload("res://combat/manual_fire_log.gd")
const ManualFireModel = preload("res://combat/manual_fire_model.gd")
const TargetChoiceModel = preload("res://combat/target_choice_model.gd")
const Learning = preload("res://combat/companion_learning.gd")
const Lineup = preload("res://combat/companion_lineup.gd")
const PlayerBody = preload("res://combat/player.gd")
const EnemyBody = preload("res://combat/enemy.gd")
const TestCompanion = preload("res://combat/test_companion.gd")
const ENEMY_SCENE := preload("res://combat/enemy.tscn")
const TEST_COMPANION_SCENE := preload("res://combat/test_companion.tscn")
const DEBUG_MODEL_COMPANION_ID := "test-2"
const DEBUG_MODEL_PATH := "res://data_models/machine_gun_fire_20261202.json"
const DEBUG_TARGET_MODEL_PATH := "res://data_models/machine_gun_target_choice.json"
const PRIMARY_WEAPON_IDS := {
	RunState.PrimaryWeapon.MACHINE_GUN: "machine_gun",
	RunState.PrimaryWeapon.PISTOL: "pistol",
	RunState.PrimaryWeapon.SHOTGUN: "shotgun",
	RunState.PrimaryWeapon.SNIPER: "sniper",
}
const ARENA_SIZE := Vector2(960, 600)
const BOSS_SPAWN := Vector2(480, 84)

@export var stage_duration := 30.0
@export var spawn_interval := 0.85
@export_range(0.01, 1.0, 0.01) var manual_fire_window := 0.1

var run := RunState.new()
var manual_fire_log: ManualFireLog

@onready var player: PlayerBody = $Player
@onready var enemies: Node2D = $Enemies
@onready var stage_label: Label = $HUD/Stage
@onready var timer_label: Label = $HUD/Timer
@onready var kills_label: Label = $HUD/Kills
@onready var health_bar: ProgressBar = $HUD/Health
@onready var level_label: Label = $HUD/Experience/Level
@onready var experience_bar: ProgressBar = $HUD/Experience/Progress
@onready var result: ColorRect = $HUD/Result
@onready var summary: Label = $HUD/Result/Content/Summary
@onready var back_to_briefing: Button = $HUD/Result/Content/BackToBriefing

var field_camera: Camera2D
var arena_size := ARENA_SIZE
var elapsed := 0.0
var spawn_cooldown := 0.0
var spawned := 0
var kills := 0
var finished := false
var boss: EnemyBody
var boss_max_health := 0


func _ready() -> void:
	if run.act == 1 and run.stage == 1:
		_setup_field()
	_update_experience_hud()
	if run.health >= 0:
		player.max_health = run.max_health
		player.health = run.health
	player.speed *= run.move_speed_multiplier
	var primary_weapon_id: String = PRIMARY_WEAPON_IDS.get(run.primary_weapon, "machine_gun")
	player.weapon.stats = Lineup.WEAPONS[primary_weapon_id]["stats"]
	player.body_color = Lineup.UNIT_COLORS[primary_weapon_id]
	var offense_upgrades := run.weapon_offense_upgrades()
	player.weapon.reload_time_reduction = RunState.WEAPON_RELOAD_REDUCTION * run.weapon_reload_upgrades()
	player.weapon.shot_interval_multiplier = pow(1.0 - RunState.WEAPON_INTERVAL_REDUCTION, offense_upgrades)
	player.weapon.damage_multiplier = run.attack_multiplier
	player.weapon.damage_multiplier *= pow(1.0 + RunState.WEAPON_DAMAGE_BONUS, offense_upgrades)
	player.weapon.projectiles = $Projectiles
	manual_fire_log = run.fire_log_for_weapon(primary_weapon_id, Lineup.weapon_range(primary_weapon_id))
	player.manual_fire_opportunity.connect(_observe_manual_fire)
	player.manual_shot_fired.connect(_record_manual_shot)
	player.defeated.connect(_finish.bind(false))
	back_to_briefing.pressed.connect(_return_to_briefing)
	_spawn_companions()
	if run.stage == RunState.BOSS_STAGE:
		boss = _add_enemy(EnemyBody.Kind.BOSS, BOSS_SPAWN)
		boss_max_health = ceili(boss.health)
		boss.defeated.connect(_on_boss_defeated)
	elif field_camera != null:
		_spawn_wave()
		spawn_cooldown = 3 * spawn_interval
	else:
		_spawn_enemy()
		_spawn_enemy()
		spawn_cooldown = spawn_interval
	_update_hud()


func _observe_manual_fire() -> void:
	var log := manual_fire_log
	if not player.weapon.can_fire():
		log.discard_pending()
		return
	var target: EnemyBody
	var distance_squared := INF
	var targets_in_range := 0
	for child in enemies.get_children():
		var enemy := child as EnemyBody
		if enemy == null or enemy.health <= 0.0:
			continue
		var candidate_distance := player.weapon.global_position.distance_squared_to(enemy.global_position)
		if candidate_distance > log.range_px * log.range_px:
			continue
		targets_in_range += 1
		if candidate_distance < distance_squared:
			target = enemy
			distance_squared = candidate_distance
	if target == null:
		log.discard_pending()
		return
	log.observe(
		run.stage_number(), run.elapsed + elapsed, EnemyBody.Kind.keys()[target.kind],
		sqrt(distance_squared), targets_in_range, manual_fire_window
	)


func _record_manual_shot(direction: Vector2) -> void:
	var time := run.elapsed + elapsed
	manual_fire_log.record_shot(time, direction)
	var origin := player.weapon.global_position
	var shot_range := manual_fire_log.range_px
	var candidates: Array[Dictionary] = []
	var chosen := -1
	var first_hit := INF
	var second_hit := INF
	for child in enemies.get_children():
		var enemy := child as EnemyBody
		if enemy == null or enemy.health <= 0.0:
			continue
		var offset := enemy.global_position - origin
		var distance := offset.length()
		if distance > shot_range:
			continue
		candidates.append({
			"distance_ratio": distance / shot_range,
			"health_ratio": enemy.health / enemy.max_health,
			"target_kind": EnemyBody.Kind.keys()[enemy.kind],
		})
		var forward := offset.dot(direction)
		var lateral := offset.cross(direction)
		var intersection := enemy.radius * enemy.radius - lateral * lateral
		if intersection < 0.0:
			continue
		var half_width := sqrt(intersection)
		if forward + half_width < 0.0:
			continue
		var entry := maxf(0.0, forward - half_width)
		if entry < first_hit:
			second_hit = first_hit
			first_hit = entry
			chosen = candidates.size() - 1
		elif entry < second_hit:
			second_hit = entry
	if candidates.size() >= 2 and chosen >= 0 and second_hit - first_hit > 1.0:
		manual_fire_log.target_choices.append({
			"stage": run.stage_number(), "time_seconds": time,
			"chosen_index": chosen, "candidates": candidates,
		})


func _spawn_companions() -> void:
	if not Lineup.can_deploy(run.roster, run.lineup, run.companion_budget()):
		push_error("Invalid companion lineup")
		return
	var synergies := Lineup.active_synergies(run.roster, run.lineup)
	for slot in run.lineup.size():
		var weapon_id: String = run.roster[run.lineup[slot]]
		var companion := TEST_COMPANION_SCENE.instantiate() as TestCompanion
		companion.start_angle_degrees = Lineup.slot_angle_degrees(slot, run.lineup.size())
		companion.body_color = Lineup.UNIT_COLORS[weapon_id]
		companion.enemies = enemies
		player.add_child(companion)
		var synergy: Dictionary = synergies.get(weapon_id, {})
		companion.weapon.reload_time_multiplier = synergy.get("reload_time_multiplier", 1.0)
		companion.weapon.shot_interval_multiplier = synergy.get("shot_interval_multiplier", 1.0)
		companion.weapon.extra_rounds = synergy.get("extra_rounds", 0)
		companion.weapon.extra_hits = synergy.get("extra_hits", 0)
		companion.weapon.stats = Lineup.WEAPONS[weapon_id]["stats"]
		if companion.weapon.stats != null and companion.weapon.stats.range_px > 0.0:
			companion.targeting_range = companion.weapon.stats.range_px
		companion.weapon.projectiles = $Projectiles
		companion.weapon.damage_multiplier = run.attack_multiplier
		if run.lineup[slot] == Learning.companion_id(weapon_id):
			var snapshot: Dictionary = run.slot_models[slot] if slot < run.slot_models.size() else {}
			var fire := ManualFireModel.new()
			if fire.load_payload(snapshot.get("fire"), companion.targeting_range, weapon_id):
				companion.fire_model = fire
			var target := TargetChoiceModel.new()
			if target.load_payload(snapshot.get("target"), companion.targeting_range, weapon_id):
				companion.target_model = target
			if companion.fire_model == null:
				push_warning("Learned companion fire model unavailable: " + weapon_id)
		elif OS.is_debug_build() and run.lineup[slot] == DEBUG_MODEL_COMPANION_ID and weapon_id == ManualFireLog.WEAPON_ID:
			var model := ManualFireModel.new()
			if model.load_model(DEBUG_MODEL_PATH, companion.targeting_range):
				companion.fire_model = model
			else:
				push_warning("Unable to load the test companion fire model: " + DEBUG_MODEL_PATH)
			if FileAccess.file_exists(DEBUG_TARGET_MODEL_PATH):
				var target_model := TargetChoiceModel.new()
				if target_model.load_model(DEBUG_TARGET_MODEL_PATH, companion.targeting_range):
					companion.target_model = target_model
				else:
					push_warning("Unable to load the test companion target model: " + DEBUG_TARGET_MODEL_PATH)


func _physics_process(delta: float) -> void:
	if finished:
		return
	if run.stage == RunState.BOSS_STAGE:
		elapsed += delta
		_update_hud()
		return
	elapsed = minf(elapsed + delta, stage_duration)
	_update_hud()
	if elapsed >= stage_duration:
		_finish(true)
		return
	spawn_cooldown -= delta
	if spawn_cooldown <= 0.0 and field_camera != null:
		_spawn_wave()
		spawn_cooldown += 3 * spawn_interval
	elif spawn_cooldown <= 0.0:
		_spawn_enemy()
		spawn_cooldown += spawn_interval


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, arena_size), Color("#101c28"))
	for x in range(0, int(arena_size.x), 40):
		draw_line(Vector2(x, 0), Vector2(x, arena_size.y), Color("#1c2b39"))
	for y in range(0, int(arena_size.y), 40):
		draw_line(Vector2(0, y), Vector2(arena_size.x, y), Color("#1c2b39"))
	if field_camera != null:
		draw_rect(Rect2(Vector2.ZERO, arena_size).grow(-4), Color("#496672"), false, 6)


func _setup_field() -> void:
	arena_size = Vector2(1600, 1000)
	player.position = arena_size * 0.5
	player.move_bounds = Rect2(Vector2.ZERO, arena_size).grow(-20)
	field_camera = Camera2D.new()
	field_camera.limit_left = 0
	field_camera.limit_top = 0
	field_camera.limit_right = int(arena_size.x)
	field_camera.limit_bottom = int(arena_size.y)
	field_camera.drag_horizontal_enabled = true
	field_camera.drag_vertical_enabled = true
	player.add_child(field_camera)
	field_camera.force_update_scroll()


func _spawn_wave() -> void:
	var heading := player.velocity.normalized()
	if heading.is_zero_approx():
		heading = player.aim
	var center := field_camera.get_screen_center_position()
	var half_view := get_viewport_rect().size * 0.5
	var bounds := Rect2(Vector2.ZERO, arena_size).grow(-26)
	var edge := -heading
	var best := -INF
	for side: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var entry := center + side * (half_view + Vector2(32, 32))
		var score := -side.dot(heading)
		if bounds.has_point(entry) and score > best:
			best = score
			edge = side
	var entry_center := center + edge * (half_view + Vector2(32, 32))
	for offset: float in [-28.0, 28.0]:
		var point := entry_center + edge.orthogonal() * offset
		_add_enemy(EnemyBody.Kind.RUNNER, point.clamp(bounds.position, bounds.end))
	for angle: float in [0.0, PI / 2, -PI / 2, PI]:
		var point := player.position + heading.rotated(angle) * 260.0
		if bounds.has_point(point):
			_add_enemy(EnemyBody.Kind.HEAVY, point)
			break
	spawned += 3


func _spawn_enemy() -> void:
	_add_enemy(_enemy_kind(run.stage, spawned + 1), _spawn_position(spawned % 4))
	spawned += 1


func _enemy_kind(stage: int, order: int) -> EnemyBody.Kind:
	if stage >= 4 and order % 10 == 0:
		return EnemyBody.Kind.GUARD
	var charger_orders: Array[int] = []
	if stage == 4 and run.act > 1:
		charger_orders = [8, 16, 24, 32]
	elif stage == 4:
		charger_orders = [8, 24]
	elif stage == 3:
		charger_orders = [8]
	if order in charger_orders:
		return EnemyBody.Kind.CHARGER
	return EnemyBody.Kind.HEAVY if (order - 1) % 3 == 0 else EnemyBody.Kind.RUNNER


func _add_enemy(kind: EnemyBody.Kind, spawn_at: Vector2) -> EnemyBody:
	var enemy := ENEMY_SCENE.instantiate() as EnemyBody
	enemy.configure(kind, player)
	enemy.position = spawn_at
	enemy.defeated.connect(_count_kill)
	enemies.add_child(enemy)
	return enemy


func _spawn_position(edge: int) -> Vector2:
	match edge:
		0: return Vector2(randf_range(28.0, ARENA_SIZE.x - 28.0), 70.0)
		1: return Vector2(ARENA_SIZE.x - 24.0, randf_range(70.0, ARENA_SIZE.y - 64.0))
		2: return Vector2(randf_range(28.0, ARENA_SIZE.x - 28.0), ARENA_SIZE.y - 64.0)
		_: return Vector2(24.0, randf_range(70.0, ARENA_SIZE.y - 64.0))


func _count_kill() -> void:
	if finished:
		return
	kills += 1
	run.add_experience(1)
	_update_experience_hud()


func _on_boss_defeated() -> void:
	if finished:
		return
	kills += 1
	run.add_experience(5)
	_update_experience_hud()
	_finish(true)


func _update_experience_hud() -> void:
	level_label.text = "Lv. %d" % run.level
	experience_bar.max_value = run.experience_to_next_level()
	experience_bar.value = run.experience


func _update_hud() -> void:
	stage_label.text = "%d-%d" % [run.act, run.stage]
	health_bar.max_value = player.max_health
	health_bar.value = player.health
	kills_label.text = "처치 %d" % (run.kills + kills)
	if run.stage == RunState.BOSS_STAGE:
		timer_label.text = "보스 체력 %d / %d" % [maxi(0, ceili(boss.health)), boss_max_health]
	else:
		timer_label.text = "남은 시간 %02d초" % maxi(0, ceili(stage_duration - elapsed))


func _finish(survived: bool) -> void:
	if finished:
		return
	finished = true
	manual_fire_log.discard_pending()
	player.process_mode = Node.PROCESS_MODE_DISABLED
	enemies.process_mode = Node.PROCESS_MODE_DISABLED
	$Projectiles.process_mode = Node.PROCESS_MODE_DISABLED
	_update_hud()
	run.health = player.health
	run.max_health = player.max_health
	run.elapsed += elapsed
	run.kills += kills
	var learning_messages := _learn_from_stage(survived)
	if survived and (run.stage < RunState.BOSS_STAGE or run.act < RunState.ACT_COUNT):
		if _open_rest():
			return
		result.show()
		summary.text = "다음 출전 준비 화면을 열지 못했습니다."
		back_to_briefing.grab_focus()
		return
	if survived:
		summary.text = "전 막 클리어\n%d-%d · %.1f초 생존 · %d기 처치" % [run.act, run.stage, run.elapsed, run.kills]
	else:
		summary.text = "패배\n최종 : %d-%d" % [run.act, run.stage]
	if not learning_messages.is_empty():
		summary.text += "\n" + "\n".join(learning_messages)
	result.show()
	back_to_briefing.grab_focus()


func _learn_from_stage(survived: bool) -> PackedStringArray:
	var messages := PackedStringArray()
	var saved_weapons := PackedStringArray()
	for log: ManualFireLog in run.manual_fire_logs.values():
		if log.samples.is_empty() and log.target_choices.is_empty():
			continue
		var log_error := log.save(survived, manual_fire_window, run.act, run.stage_number())
		if log_error == OK:
			saved_weapons.append(log.weapon_id)
		else:
			push_warning("Could not save %s manual fire log: %s" % [log.weapon_id, error_string(log_error)])
			messages.append("%s 수동 발사 기록 저장 실패" % Lineup.WEAPONS[log.weapon_id]["name"])
	for weapon_id in saved_weapons:
		var learning_result := Learning.learn(weapon_id, manual_fire_window, "%s/stage%d" % [run.run_id, run.stage_number()])
		if not learning_result.is_empty():
			messages.append(learning_result)
	return messages


func _open_rest() -> bool:
	var scene := load("res://ui/briefing.tscn") as PackedScene
	var rest = scene.instantiate()
	rest.run = run
	var error := get_tree().change_scene_to_node(rest)
	if error != OK:
		rest.free()
		push_error("Could not open the rest screen: %s" % error_string(error))
	return error == OK


func _return_to_briefing() -> void:
	get_tree().change_scene_to_file("res://ui/briefing.tscn")
