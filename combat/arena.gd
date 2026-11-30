extends Node2D

const RunState = preload("res://combat/run_state.gd")
const Lineup = preload("res://combat/companion_lineup.gd")
const PlayerBody = preload("res://combat/player.gd")
const EnemyBody = preload("res://combat/enemy.gd")
const TestCompanion = preload("res://combat/test_companion.gd")
const ENEMY_SCENE := preload("res://combat/enemy.tscn")
const TEST_COMPANION_SCENE := preload("res://combat/test_companion.tscn")
const PRIMARY_WEAPON_STATS := {
	RunState.PrimaryWeapon.PISTOL: preload("res://combat/pistol.tres"),
	RunState.PrimaryWeapon.SHOTGUN: preload("res://combat/shotgun.tres"),
	RunState.PrimaryWeapon.SNIPER: preload("res://combat/sniper.tres"),
}
const ARENA_SIZE := Vector2(960, 600)
const BOSS_SPAWN := Vector2(480, 84)

@export var stage_duration := 30.0
@export var spawn_interval := 0.85

var run := RunState.new()

@onready var player: PlayerBody = $Player
@onready var enemies: Node2D = $Enemies
@onready var status: Label = $HUD/Status
@onready var result: ColorRect = $HUD/Result
@onready var summary: Label = $HUD/Result/Content/Summary
@onready var back_to_briefing: Button = $HUD/Result/Content/BackToBriefing

var elapsed := 0.0
var spawn_cooldown := 0.0
var spawned := 0
var kills := 0
var finished := false
var boss: EnemyBody
var boss_max_health := 0


func _ready() -> void:
	if run.health >= 0:
		player.max_health = run.max_health
		player.health = run.health
	player.speed *= run.move_speed_multiplier
	player.weapon.stats = PRIMARY_WEAPON_STATS.get(run.primary_weapon)
	player.weapon.damage_multiplier = run.attack_multiplier
	player.weapon.projectiles = $Projectiles
	player.defeated.connect(_finish.bind(false))
	back_to_briefing.pressed.connect(_return_to_briefing)
	_spawn_companions()
	if run.stage == RunState.BOSS_STAGE:
		boss = _add_enemy(EnemyBody.Kind.BOSS, BOSS_SPAWN)
		boss_max_health = ceili(boss.health)
		boss.defeated.connect(_finish.bind(true))
	else:
		_spawn_enemy()
		_spawn_enemy()
		spawn_cooldown = spawn_interval
	_update_hud()


func _spawn_companions() -> void:
	if not Lineup.can_deploy(run.roster, run.lineup):
		push_error("Invalid companion lineup")
		return
	for slot in run.lineup.size():
		var companion := TEST_COMPANION_SCENE.instantiate() as TestCompanion
		companion.start_angle_degrees = Lineup.slot_angle_degrees(slot, run.lineup.size())
		companion.enemies = enemies
		player.add_child(companion)
		companion.weapon.projectiles = $Projectiles
		companion.weapon.damage_multiplier = run.attack_multiplier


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
	if spawn_cooldown <= 0.0:
		_spawn_enemy()
		spawn_cooldown += spawn_interval


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, ARENA_SIZE), Color("#101c28"))
	for x in range(0, int(ARENA_SIZE.x), 40):
		draw_line(Vector2(x, 0), Vector2(x, ARENA_SIZE.y), Color("#1c2b39"))
	for y in range(0, int(ARENA_SIZE.y), 40):
		draw_line(Vector2(0, y), Vector2(ARENA_SIZE.x, y), Color("#1c2b39"))


func _spawn_enemy() -> void:
	_add_enemy(_enemy_kind(run.stage, spawned + 1), _spawn_position(spawned % 4))
	spawned += 1


func _enemy_kind(stage: int, order: int) -> EnemyBody.Kind:
	if stage >= 4 and order % 10 == 0:
		return EnemyBody.Kind.GUARD
	var charger_orders: Array[int] = []
	if stage >= 7:
		charger_orders = [8, 16, 24, 32]
	elif stage >= 4:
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
	kills += 1


func _update_hud() -> void:
	if run.stage == RunState.BOSS_STAGE:
		status.text = "%d막 보스전     HP %d / %d     보스 체력 %d / %d     처치 %d" % [
			RunState.ACT, player.health, player.max_health,
			maxi(0, ceili(boss.health)), boss_max_health, run.kills + kills
		]
		return
	status.text = "%d막 %d스테이지     HP %d / %d     남은 시간 %02d초     처치 %d" % [
		RunState.ACT, run.stage, player.health, player.max_health,
		ceili(stage_duration - elapsed), run.kills + kills
	]


func _finish(survived: bool) -> void:
	if finished:
		return
	finished = true
	player.process_mode = Node.PROCESS_MODE_DISABLED
	enemies.process_mode = Node.PROCESS_MODE_DISABLED
	$Projectiles.process_mode = Node.PROCESS_MODE_DISABLED
	_update_hud()
	run.health = player.health
	run.max_health = player.max_health
	run.elapsed += elapsed
	run.kills += kills
	if survived and run.stage < RunState.BOSS_STAGE and _open_rest():
		return
	var outcome := "%d막 클리어" % RunState.ACT if survived else "패배"
	summary.text = "%s\n%d막 %d스테이지 · %.1f초 생존 · %d기 처치" % [
		outcome, RunState.ACT, run.stage, run.elapsed, run.kills
	]
	result.show()
	back_to_briefing.grab_focus()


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
