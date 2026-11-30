extends RefCounted

enum PrimaryWeapon { MACHINE_GUN, PISTOL, SHOTGUN, SNIPER }

const ACT := 1
const BOSS_STAGE := 10
const HEAL_FRACTION := 0.25
const STAT_BONUS := 0.05

enum Reward { HEAL, ATTACK, MOVE_SPEED }

var stage := 1
var health := -1
var max_health := 0
var attack_multiplier := 1.0
var move_speed_multiplier := 1.0
var elapsed := 0.0
var kills := 0
var primary_weapon := PrimaryWeapon.MACHINE_GUN
var roster: Dictionary = {}
var lineup: Array[String] = []


func apply_reward(reward: Reward) -> void:
	match reward:
		Reward.HEAL:
			health = mini(max_health, health + ceili(max_health * HEAL_FRACTION))
		Reward.ATTACK:
			attack_multiplier += STAT_BONUS
		Reward.MOVE_SPEED:
			move_speed_multiplier += STAT_BONUS
