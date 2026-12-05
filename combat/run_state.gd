extends RefCounted

const Progress = preload("res://combat/skill_progress.gd")
const ManualFireLog = preload("res://combat/manual_fire_log.gd")

enum PrimaryWeapon { MACHINE_GUN, PISTOL, SHOTGUN, SNIPER }

const ACT_COUNT := 3
const BOSS_STAGE := 5
const STARTING_COMPANION_BUDGET := 2 + 2 # 기본 예산 + 시작 노드
const STARTING_LEVEL_XP := 20
const LEVEL_XP_INCREASE := 10
const HEAL_FRACTION := 0.25
const STAT_BONUS := 0.05
const MAX_WEAPON_LEVEL := 6
const WEAPON_RELOAD_REDUCTION := 0.2
const WEAPON_DAMAGE_BONUS := 0.05
const WEAPON_INTERVAL_REDUCTION := 0.05

enum Reward { HEAL, ATTACK, MOVE_SPEED, WEAPON_LEVEL }

var skills := Progress.owned(Progress.read())
var earned_gold := 0
var gold_notice := ""
var act := 1
var stage := 1
var health := -1
var max_health := 0
var attack_multiplier := 1.0
var heal_cards_used := 0
var move_speed_multiplier := 1.0
var elapsed := 0.0
var kills := 0
var level := 1
var experience := 0
var primary_weapon := PrimaryWeapon.MACHINE_GUN
var weapon_levels: Dictionary = {}
var weapon_level: int:
	get:
		return level_for_weapon(primary_weapon)
	set(value):
		weapon_levels[primary_weapon] = value
var roster: Dictionary = {}
var slot_models: Array = []
var lineup: Array[String] = []
var run_id := Crypto.new().generate_random_bytes(16).hex_encode()
var manual_fire_logs: Dictionary = {}
var _last_logged_weapon := ""


func companion_budget() -> int:
	return STARTING_COMPANION_BUDGET + level - 1 + int("budget" in skills)


func heal_fraction() -> float:
	return 0.30 if "heal" in skills else HEAL_FRACTION


func experience_to_next_level() -> int:
	return STARTING_LEVEL_XP + (level - 1) * LEVEL_XP_INCREASE


func add_experience(amount: int) -> void:
	experience += amount
	while experience >= experience_to_next_level():
		experience -= experience_to_next_level()
		level += 1


func stage_number() -> int:
	return (act - 1) * BOSS_STAGE + stage


func advance_stage() -> void:
	manual_fire_logs.clear()
	_last_logged_weapon = ""
	if stage == BOSS_STAGE:
		act += 1
		stage = 1
	else:
		stage += 1


func level_for_weapon(weapon: PrimaryWeapon) -> int:
	return weapon_levels.get(weapon, 1)


func fire_log_for_weapon(weapon_id: String, range_px: float) -> ManualFireLog:
	if not manual_fire_logs.has(weapon_id):
		var log := ManualFireLog.new()
		log.run_id = run_id
		log.weapon_id = weapon_id
		log.range_px = range_px
		manual_fire_logs[weapon_id] = log
	var active_log: ManualFireLog = manual_fire_logs[weapon_id]
	if _last_logged_weapon != weapon_id:
		active_log.reset_shot_history()
		_last_logged_weapon = weapon_id
	return active_log


func can_upgrade_weapon() -> bool:
	return weapon_level < MAX_WEAPON_LEVEL and (
		primary_weapon == PrimaryWeapon.MACHINE_GUN or primary_weapon == PrimaryWeapon.PISTOL
	)


func weapon_reload_upgrades() -> int:
	return int(weapon_level >= 2) + int(weapon_level >= 5)


func weapon_offense_upgrades() -> int:
	return int(weapon_level >= 3) + int(weapon_level >= 6)


func draw_stage_rewards() -> Array[Reward]:
	var pool: Array[Reward] = [Reward.HEAL, Reward.ATTACK, Reward.MOVE_SPEED]
	if can_upgrade_weapon():
		pool.append(Reward.WEAPON_LEVEL)
	if stage == BOSS_STAGE - 1:
		pool.erase(Reward.HEAL)
		pool.shuffle()
		pool.resize(2)
		pool.append(Reward.HEAL)
		pool.shuffle()
	else:
		pool.shuffle()
		pool.resize(3)
	return pool


func apply_reward(reward: Reward) -> void:
	match reward:
		Reward.HEAL:
			heal_cards_used += 1
			health = mini(max_health, health + ceili(max_health * heal_fraction()))
		Reward.ATTACK:
			attack_multiplier += STAT_BONUS
		Reward.MOVE_SPEED:
			move_speed_multiplier += STAT_BONUS
		Reward.WEAPON_LEVEL:
			if can_upgrade_weapon():
				weapon_level += 1
