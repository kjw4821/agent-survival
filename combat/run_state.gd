extends RefCounted

const ManualFireLog = preload("res://combat/manual_fire_log.gd")

enum PrimaryWeapon { MACHINE_GUN, PISTOL, SHOTGUN, SNIPER }

const ACT_COUNT := 3
const BOSS_STAGE := 5
const HEAL_FRACTION := 0.25
const STAT_BONUS := 0.05
const MAX_WEAPON_LEVEL := 6
const WEAPON_RELOAD_REDUCTION := 0.2
const WEAPON_DAMAGE_BONUS := 0.05
const WEAPON_INTERVAL_REDUCTION := 0.05

enum Reward { HEAL, ATTACK, MOVE_SPEED, WEAPON_LEVEL }

var act := 1
var stage := 1
var health := -1
var max_health := 0
var attack_multiplier := 1.0
var move_speed_multiplier := 1.0
var elapsed := 0.0
var kills := 0
var primary_weapon := PrimaryWeapon.MACHINE_GUN
var weapon_levels: Dictionary = {}
var weapon_level: int:
	get:
		return level_for_weapon(primary_weapon)
	set(value):
		weapon_levels[primary_weapon] = value
var roster: Dictionary = {}
var lineup: Array[String] = []
var run_id := Crypto.new().generate_random_bytes(16).hex_encode()
var manual_fire_logs: Dictionary = {}
var _last_logged_weapon := ""


func stage_number() -> int:
	return (act - 1) * BOSS_STAGE + stage


func advance_stage() -> void:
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
			health = mini(max_health, health + ceili(max_health * HEAL_FRACTION))
		Reward.ATTACK:
			attack_multiplier += STAT_BONUS
		Reward.MOVE_SPEED:
			move_speed_multiplier += STAT_BONUS
		Reward.WEAPON_LEVEL:
			if can_upgrade_weapon():
				weapon_level += 1
