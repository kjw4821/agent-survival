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
const ARENA_SIZE := Vector2(1600, 1000)
const BOSS_HEALTH_BY_ACT := [500, 1000, 2000]
const BOSS_SUPPORT_BY_ACT := [
	{"interval": 0.75, "batch": 2, "active_limit": 8, "total_limit": 50},
	{"interval": 0.5, "batch": 4, "active_limit": 20, "total_limit": -1},
	{"interval": 0.3, "batch": 4, "active_limit": 16, "total_limit": -1},
]
const BOSS_SPAWN_DELAY := 3.0
const BOSS_OFFSET := Vector2(0, -216)
const BOSS_FRAGMENT_COUNT := 4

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
@onready var summary: Label = $HUD/Result/Center/Panel/Content/Summary
@onready var back_to_briefing: Button = $HUD/Result/Center/Panel/Content/BackToBriefing

var field_camera: Camera2D
var elapsed := 0.0
var regeneration_elapsed := 0.0
var spawn_cooldown := 0.0
var spawned := 0
var kills := 0
var finished := false
var boss: EnemyBody
var boss_max_health := 0
var boss_support: Dictionary
var boss_has_split := false
var boss_fragments_remaining := 0
var boss_fragments: Array[EnemyBody] = []


func _ready() -> void:
	Music.play_track(Music.Track.BOSS if run.stage == RunState.BOSS_STAGE else Music.Track.COMBAT)
	_setup_field()
	_update_experience_hud()
	if run.health >= 0:
		player.max_health = run.max_health
		player.health = run.health
	elif "health" in run.skills:
		player.max_health += RunState.Progress.HEALTH_BONUS
		player.health = player.max_health
	player.speed *= run.move_speed_multiplier
	player.revival_available = "revival" in run.skills and not run.revival_used
	player.revived.connect(_on_player_revived)
	if "adaptation" in run.skills:
		player.incoming_damage_multiplier = 0.80
	var primary_weapon_id: String = PRIMARY_WEAPON_IDS.get(run.primary_weapon, "machine_gun")
	player.body_color = Lineup.UNIT_COLORS[primary_weapon_id]
	configure_primary_weapon(player.weapon, primary_weapon_id, run.weapon_level, run.skills, run.attack_multiplier)
	player.weapon.projectiles = $Projectiles
	manual_fire_log = run.fire_log_for_weapon(primary_weapon_id, Lineup.weapon_range(primary_weapon_id))
	player.manual_fire_opportunity.connect(_observe_manual_fire)
	player.manual_shot_fired.connect(_record_manual_shot)
	player.defeated.connect(_finish.bind(false))
	back_to_briefing.pressed.connect(_return_to_briefing)
	$PauseMenu.leave_requested.connect(_leave_run)
	_spawn_companions()
	if run.stage == RunState.BOSS_STAGE:
		boss_support = BOSS_SUPPORT_BY_ACT[run.act - 1]
		_spawn_boss_support()
		spawn_cooldown = boss_support.interval
	elif run.stage_number() == 1:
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


func _on_player_revived() -> void:
	run.revival_used = true
	regeneration_elapsed = 0.0
	_update_hud()


func _spawn_companions() -> void:
	if not Lineup.can_deploy(run.roster, run.lineup, run.companion_budget(), "cost_reduction" in run.skills):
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
		configure_companion_weapon(companion.weapon, weapon_id, synergies.get(weapon_id, {}), run.skills, run.attack_multiplier)
		if companion.weapon.stats != null and companion.weapon.stats.range_px > 0.0:
			companion.targeting_range = companion.weapon.stats.range_px
		companion.weapon.projectiles = $Projectiles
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
	if "regeneration" in run.skills:
		_update_regeneration(delta)
	if run.stage == RunState.BOSS_STAGE:
		elapsed += delta
		if not boss_has_split:
			if boss == null and (elapsed >= BOSS_SPAWN_DELAY or is_equal_approx(elapsed, BOSS_SPAWN_DELAY)):
				_spawn_boss()
			spawn_cooldown -= delta
			if spawn_cooldown <= 0.0 or is_zero_approx(spawn_cooldown):
				spawn_cooldown += boss_support.interval
				_spawn_boss_support()
		_update_hud()
		return
	elapsed = minf(elapsed + delta, stage_duration)
	_update_hud()
	if elapsed >= stage_duration:
		_finish(true)
		return
	spawn_cooldown -= delta
	if spawn_cooldown <= 0.0 and run.stage_number() == 1:
		_spawn_wave()
		spawn_cooldown += 3 * spawn_interval
	elif spawn_cooldown <= 0.0:
		_spawn_enemy()
		spawn_cooldown += spawn_interval


func _update_regeneration(delta: float) -> void:
	if player.health <= 0 or player.health >= player.max_health:
		regeneration_elapsed = 0.0
		return
	regeneration_elapsed += delta
	var recovery := floori(regeneration_elapsed + 0.000001)
	player.health = mini(player.max_health, player.health + recovery)
	regeneration_elapsed = maxf(0.0, regeneration_elapsed - recovery)


func _spawn_boss() -> void:
	var spawn_at := player.position + BOSS_OFFSET
	if spawn_at.y < 32.0:
		spawn_at = player.position - BOSS_OFFSET
	spawn_at.x = clampf(spawn_at.x, 32.0, ARENA_SIZE.x - 32.0)
	boss = _add_enemy(EnemyBody.Kind.BOSS, spawn_at)
	boss.style_boss(run.act, BOSS_FRAGMENT_COUNT if run.act == RunState.ACT_COUNT else 0)
	boss_max_health = BOSS_HEALTH_BY_ACT[run.act - 1]
	boss.max_health = float(boss_max_health)
	boss.health = boss.max_health


func _spawn_boss_support() -> void:
	var open_slots: int = boss_support.active_limit - (spawned - kills)
	var count := mini(boss_support.batch, open_slots)
	if boss_support.total_limit >= 0:
		count = mini(count, boss_support.total_limit - spawned)
	for index in range(count):
		var kind := EnemyBody.Kind.HEAVY if spawned % 3 == 2 else EnemyBody.Kind.RUNNER
		_add_enemy(kind, _spawn_position(spawned % 4))
		spawned += 1


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, ARENA_SIZE), Color("#101c28"))
	for x in range(0, int(ARENA_SIZE.x), 40):
		draw_line(Vector2(x, 0), Vector2(x, ARENA_SIZE.y), Color("#1c2b39"))
	for y in range(0, int(ARENA_SIZE.y), 40):
		draw_line(Vector2(0, y), Vector2(ARENA_SIZE.x, y), Color("#1c2b39"))
	draw_rect(Rect2(Vector2.ZERO, ARENA_SIZE).grow(-4), Color("#496672"), false, 6)


func _setup_field() -> void:
	player.position = ARENA_SIZE * 0.5
	player.move_bounds = Rect2(Vector2.ZERO, ARENA_SIZE).grow(-20)
	field_camera = Camera2D.new()
	field_camera.limit_left = 0
	field_camera.limit_top = 0
	field_camera.limit_right = int(ARENA_SIZE.x)
	field_camera.limit_bottom = int(ARENA_SIZE.y)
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
	var bounds := Rect2(Vector2.ZERO, ARENA_SIZE).grow(-26)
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
	if run.act == 1 and stage == 2 and order == 12:
		return EnemyBody.Kind.SPLITTER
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
	if kind == EnemyBody.Kind.BOSS:
		enemy.defeated.connect(_on_boss_defeated)
	elif kind == EnemyBody.Kind.BOSS_FRAGMENT:
		enemy.defeated.connect(_on_boss_fragment_defeated)
	else:
		enemy.defeated.connect(_count_kill)
		if kind == EnemyBody.Kind.SPLITTER:
			enemy.defeated.connect(_split_enemy.bind(enemy))
	enemy.add_to_group("enemies")
	enemies.add_child(enemy)
	return enemy


func _split_enemy(enemy: EnemyBody) -> void:
	if finished:
		return
	var margin := Vector2(30, 30)
	var center := enemy.position.clamp(margin, ARENA_SIZE - margin)
	for index in range(3):
		var offset := Vector2.UP.rotated(index * TAU / 3) * 18.0
		_add_enemy(EnemyBody.Kind.RUNNER, center + offset)


func _spawn_position(edge: int) -> Vector2:
	var center := field_camera.get_screen_center_position()
	var half_view := get_viewport_rect().size * 0.5
	var bounds := Rect2(Vector2.ZERO, ARENA_SIZE).grow(-28)
	var sides := [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]
	for attempt in range(4):
		var side: Vector2 = sides[(edge + attempt) % 4]
		var entry := center + side * (half_view + Vector2(32, 32))
		if bounds.has_point(entry):
			var tangent := side.orthogonal()
			var spread := absf(tangent.dot(half_view)) * 0.8
			return (entry + tangent * randf_range(-spread, spread)).clamp(bounds.position, bounds.end)
	# A viewport large enough to show the whole field has no off-screen edge.
	var fallback: Vector2 = center + sides[edge] * ARENA_SIZE
	return fallback.clamp(bounds.position, bounds.end)


func _count_kill() -> void:
	if finished:
		return
	kills += 1
	_award_experience(1)


func _on_boss_defeated() -> void:
	if finished:
		return
	if run.act == RunState.ACT_COUNT:
		boss_has_split = true
		boss_fragments_remaining = BOSS_FRAGMENT_COUNT
		_spawn_boss_fragments.call_deferred(boss.position)
		return
	_complete_boss_stage()


func _spawn_boss_fragments(origin: Vector2) -> void:
	if finished:
		return
	var margin := Vector2(64, 64)
	var center := origin.clamp(margin, ARENA_SIZE - margin)
	for index in range(BOSS_FRAGMENT_COUNT):
		var angle := TAU * (index + 0.5) / BOSS_FRAGMENT_COUNT
		var fragment := _add_enemy(EnemyBody.Kind.BOSS_FRAGMENT, center + Vector2.from_angle(angle) * 44.0)
		boss_fragments.append(fragment)


func _on_boss_fragment_defeated() -> void:
	if finished:
		return
	boss_fragments_remaining -= 1
	if boss_fragments_remaining == 0:
		_complete_boss_stage()


func _complete_boss_stage() -> void:
	kills += 1
	_award_experience(5)
	_finish(true)


func _award_experience(amount: int) -> void:
	var previous_level := run.level
	run.add_experience(amount)
	if run.level > previous_level:
		SoundEffects.play("level_up")
	_update_experience_hud()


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
		if boss_has_split:
			var health_slots := PackedStringArray()
			var max_health := EnemyBody.BOSS_FRAGMENT_MAX_HEALTH
			for index in range(BOSS_FRAGMENT_COUNT):
				var current_health := max_health
				if index < boss_fragments.size():
					var fragment := boss_fragments[index]
					current_health = maxi(0, ceili(fragment.health)) if is_instance_valid(fragment) else 0
				health_slots.append("%d/%d" % [current_health, max_health])
			timer_label.text = "분열체 체력  " + "  ".join(health_slots)
		elif boss == null:
			timer_label.text = "보스 등장까지 %d초" % ceili(BOSS_SPAWN_DELAY - elapsed)
		else:
			timer_label.text = "보스 체력 %d / %d" % [maxi(0, ceili(boss.health)), boss_max_health]
	else:
		timer_label.text = "남은 시간 %02d초" % maxi(0, ceili(stage_duration - elapsed))


func _leave_run() -> void:
	_finish(false, true)


func _finish(survived: bool, abandoned := false) -> void:
	if finished:
		return
	finished = true
	Music.stop()
	manual_fire_log.discard_pending()
	player.process_mode = Node.PROCESS_MODE_DISABLED
	enemies.process_mode = Node.PROCESS_MODE_DISABLED
	$Projectiles.process_mode = Node.PROCESS_MODE_DISABLED
	_update_hud()
	var gold := kills + (2 * run.stage_number() if survived else 0)
	var run_ended := not survived or (run.stage == RunState.BOSS_STAGE and run.act == RunState.ACT_COUNT)
	var gold_error := RunState.Progress.settle(run.run_id, run.stage_number(), gold, run_ended)
	if gold_error == OK:
		run.earned_gold += gold
		run.gold_notice = "+%d G" % gold
	else:
		run.gold_notice = "골드 정산 저장 실패"
		push_error("Gold settlement failed: %s" % error_string(gold_error))
	run.health = player.health
	run.max_health = player.max_health
	run.elapsed += elapsed
	run.kills += kills
	_learn_from_stage(survived)
	if not run_ended:
		SoundEffects.play("clear")
		if _open_rest():
			return
		result.show()
		summary.text = "다음 출전 준비 화면을 열지 못했습니다."
		back_to_briefing.grab_focus()
		return
	if not abandoned:
		Music.play_track(Music.Track.VICTORY if survived else Music.Track.DEFEAT)
	var title := "종료" if abandoned else ("승리" if survived else "패배")
	summary.text = "%s\n스테이지 : %d-%d\n레벨 : %d\n획득 골드 : %d G" % [
		title, run.act, run.stage, run.level, run.earned_gold]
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


static func configure_primary_weapon(weapon, weapon_id: String, level: int, skills, attack: float) -> void:
	weapon.sound_id = weapon_id
	weapon.shot_interval_multiplier = 1.0
	if "rapid_fire" in skills:
		weapon.shot_interval_multiplier *= 0.90
	weapon.reload_time_multiplier = RunState.Progress.PRIMARY_RELOAD_TIME_MULTIPLIER if "reload" in skills else 1.0
	weapon.damage_multiplier = attack * (RunState.Progress.PRIMARY_DAMAGE_MULTIPLIER if "damage" in skills else 1.0)
	weapon.reload_time_reduction = 0.0
	weapon.extra_rounds = 0
	weapon.extra_hits = 0
	weapon.pellet_count = 3
	for index in mini(level, RunState.MAX_WEAPON_LEVEL):
		var upgrade: Dictionary = RunState.WEAPON_UPGRADES[weapon_id][index]
		weapon.reload_time_reduction += upgrade.get("reload", 0.0)
		weapon.shot_interval_multiplier *= upgrade.get("interval", 1.0)
		weapon.damage_multiplier *= upgrade.get("damage", 1.0)
		weapon.extra_rounds += upgrade.get("rounds", 0)
		weapon.extra_hits += upgrade.get("hits", 0)
		weapon.pellet_count = upgrade.get("pellets", weapon.pellet_count)
	var final_upgrade: Dictionary = RunState.WEAPON_UPGRADES[weapon_id][RunState.MAX_WEAPON_LEVEL - 1] if level >= RunState.MAX_WEAPON_LEVEL else {}
	weapon.ricochet = final_upgrade.get("ricochet", false)
	weapon.accelerated_fire = final_upgrade.get("accelerated_fire", false)
	weapon.double_fire = final_upgrade.get("double_fire", false)
	weapon.penetration_bonus = final_upgrade.get("penetration_bonus", 0.0)
	weapon.stats = Lineup.WEAPONS[weapon_id]["stats"]


static func configure_companion_weapon(weapon, weapon_id: String, synergy: Dictionary, skills, attack: float) -> void:
	weapon.reload_time_multiplier = synergy.get("reload_time_multiplier", 1.0)
	weapon.shot_interval_multiplier = synergy.get("shot_interval_multiplier", 1.0)
	if "veteran_ally" in skills:
		weapon.shot_interval_multiplier *= 0.95
	weapon.extra_rounds = synergy.get("extra_rounds", 0)
	weapon.extra_hits = synergy.get("extra_hits", 0)
	weapon.ally_sound = true
	weapon.sound_id = weapon_id
	weapon.stats = Lineup.WEAPONS[weapon_id]["stats"]
	weapon.damage_multiplier = attack * (1.05 if "ally" in skills else 1.0)
