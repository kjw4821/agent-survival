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
const MAX_WEAPON_LEVEL := 5
const STARTING_WEAPON_LEVEL := 0
const STANDARD_WEAPON_UPGRADES := [
	{"reload": 0.2, "text": "재장전 시간 −0.2초"},
	{"interval": 0.95, "damage": 1.05, "text": "탄환 피해 +5% · 발사 간격 −5%"},
]
const WEAPON_UPGRADES := {
	"pistol": [
		STANDARD_WEAPON_UPGRADES[0],
		STANDARD_WEAPON_UPGRADES[1],
		STANDARD_WEAPON_UPGRADES[0],
		STANDARD_WEAPON_UPGRADES[1],
		{"damage": 1.1, "hits": 1, "ricochet": true, "text": "도탄 · 피해 +10% · 관통력 +1"},
	],
	"machine_gun": [
		STANDARD_WEAPON_UPGRADES[0],
		STANDARD_WEAPON_UPGRADES[1],
		STANDARD_WEAPON_UPGRADES[0],
		STANDARD_WEAPON_UPGRADES[1],
		{"accelerated_fire": true, "text": "가속 연사\n11번째 발부터 발사 간격 −15%"},
	],
	"shotgun": [
		STANDARD_WEAPON_UPGRADES[1],
		STANDARD_WEAPON_UPGRADES[0],
		{"rounds": 2, "reload": 0.2, "text": "탄창 +2 · 재장전 시간 −0.2초"},
		{"pellets": 4, "text": "동시 발사 탄환 3개 → 4개"},
		{"double_fire": true, "text": "이중 발사 · 2회 연속 발사\n발사마다 탄약 1발 소모"},
	],
	"sniper": [
		{"interval": 0.9, "damage": 1.1, "text": "탄환 피해 +10% · 발사 간격 −10%"},
		STANDARD_WEAPON_UPGRADES[0],
		{"hits": 2, "damage": 1.05, "text": "관통력 +2 · 탄환 피해 +5%"},
		{"reload": 0.2, "interval": 0.95, "text": "재장전 시간 −0.2초 · 발사 간격 −5%"},
		{"hits": 1, "penetration_bonus": 0.2, "text": "관통 증폭 · 관통력 +1\n관통마다 피해 +20%p"},
	],
}

enum Reward { HEAL, ATTACK, MOVE_SPEED, WEAPON_LEVEL }

var skills := Progress.owned(Progress.read())
var earned_gold := 0
var gold_notice := ""
var act := 1
var stage := 1
var health := -1
var revival_used := false
var max_health := 0
var attack_multiplier := 1.0
var heal_cards_used := 0
var move_speed_multiplier := 1.0
var elapsed := 0.0
var kills := 0
var level := 1
var experience := 0
var experience_bonus_remainder := 0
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
	return Progress.UPGRADED_HEAL_FRACTION if "heal" in skills else HEAL_FRACTION


func experience_to_next_level() -> int:
	return STARTING_LEVEL_XP + (level - 1) * LEVEL_XP_INCREASE


func add_experience(amount: int) -> void:
	if "review" in skills:
		experience_bonus_remainder += amount
		amount += floori(experience_bonus_remainder / 5.0)
		experience_bonus_remainder %= 5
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
	return weapon_levels.get(weapon, starting_weapon_level(skills))


static func starting_weapon_level(active_skills: Array) -> int:
	if "weapon_mastery" in active_skills:
		return 2
	return STARTING_WEAPON_LEVEL + int("weapon_maintenance" in active_skills)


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
	return weapon_level < MAX_WEAPON_LEVEL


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
