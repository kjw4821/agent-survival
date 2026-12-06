extends RefCounted

const DUPLICATE_THRESHOLD := 2
const DUPLICATE_SYNERGIES := {
	"pistol": {"reload_time_multiplier": 0.80, "description": "재장전 시간 −20%"},
	"machine_gun": {"shot_interval_multiplier": 0.90, "description": "발사 간격 −10%"},
	"shotgun": {"extra_hits": 1, "extra_rounds": 1, "description": "관통력 +1 · 탄창 +1"},
	"sniper": {"shot_interval_multiplier": 0.95, "extra_hits": 1, "description": "발사 간격 −5% · 관통력 +1"},
}
const WEAPONS := {
	"machine_gun": {"name": "기관총", "cost": 2, "stats": null},
	"pistol": {"name": "권총", "cost": 1, "stats": preload("res://combat/pistol.tres")},
	"shotgun": {"name": "샷건", "cost": 2, "stats": preload("res://combat/shotgun.tres")},
	"sniper": {"name": "저격총", "cost": 2, "stats": preload("res://combat/sniper.tres")},
}
const UNIT_COLORS := {
	"pistol": Color("#78caff"),
	"machine_gun": Color("#55d9ba"),
	"shotgun": Color("#ffa45e"),
	"sniper": Color("#c6a2ff"),
}
const DEBUG_ROSTER := {
	"test-1": "machine_gun",
	"test-2": "machine_gun",
	"test-3": "machine_gun",
	"test-4": "pistol",
	"test-5": "shotgun",
	"test-6": "sniper",
	"test-7": "pistol",
	"test-8": "pistol",
	"test-9": "shotgun",
	"test-10": "shotgun",
	"test-11": "sniper",
	"test-12": "sniper",
}
const DEBUG_HABITS := {
	"test-1": "근거리 경향",
	"test-2": "균형형",
	"test-3": "원거리 경향",
	"test-4": "근거리 경향",
	"test-5": "근거리 경향",
	"test-6": "근거리 경향",
	"test-7": "균형형",
	"test-8": "원거리 경향",
	"test-9": "균형형",
	"test-10": "원거리 경향",
	"test-11": "균형형",
	"test-12": "원거리 경향",
}


static func weapon_range(weapon_id: String) -> float:
	var stats: Resource = WEAPONS[weapon_id]["stats"]
	return stats.range_px if stats != null and stats.range_px > 0.0 else 240.0


static func cost_breakdown(roster: Dictionary, lineup: Array[String], reduced_cost := false) -> Array[int]:
	var costs: Array[int] = []
	var same_weapon := {}
	for companion_id in lineup:
		var weapon_id: String = roster.get(companion_id, "")
		if not WEAPONS.has(weapon_id):
			return []
		var duplicate_count: int = same_weapon.get(weapon_id, 0)
		costs.append(maxi(0, int(WEAPONS[weapon_id]["cost"]) + duplicate_count - int(reduced_cost)))
		same_weapon[weapon_id] = duplicate_count + 1
	return costs


static func total_cost(costs: Array[int]) -> int:
	var total := 0
	for cost in costs:
		total += cost
	return total


static func can_deploy(roster: Dictionary, lineup: Array[String], budget: int, reduced_cost := false) -> bool:
	var costs := cost_breakdown(roster, lineup, reduced_cost)
	return costs.size() == lineup.size() and total_cost(costs) <= budget


static func weapon_counts(roster: Dictionary, lineup: Array[String]) -> Dictionary:
	var counts := {}
	for companion_id in lineup:
		var weapon_id: String = roster.get(companion_id, "")
		counts[weapon_id] = int(counts.get(weapon_id, 0)) + 1
	return counts


static func active_synergies(roster: Dictionary, lineup: Array[String]) -> Dictionary:
	var counts := weapon_counts(roster, lineup)
	var active := {}
	for weapon_id in DUPLICATE_SYNERGIES:
		if counts.get(weapon_id, 0) >= DUPLICATE_THRESHOLD:
			active[weapon_id] = DUPLICATE_SYNERGIES[weapon_id]
	return active


static func slot_angle_degrees(index: int, count: int) -> float:
	return 360.0 * index / maxi(count, 1)
