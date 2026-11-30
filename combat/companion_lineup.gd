extends RefCounted

const BUDGET := 5
const WEAPONS := {
	"machine_gun": {"name": "기관총", "cost": 2},
}
const DEBUG_ROSTER := {
	"test-1": "machine_gun",
	"test-2": "machine_gun",
	"test-3": "machine_gun",
}


static func cost_breakdown(roster: Dictionary, lineup: Array[String]) -> Array[int]:
	var costs: Array[int] = []
	var same_weapon := {}
	var included := {}
	for companion_id in lineup:
		var weapon_id: String = roster.get(companion_id, "")
		if included.has(companion_id) or not WEAPONS.has(weapon_id):
			return []
		var duplicate_count: int = same_weapon.get(weapon_id, 0)
		costs.append(int(WEAPONS[weapon_id]["cost"]) + duplicate_count)
		same_weapon[weapon_id] = duplicate_count + 1
		included[companion_id] = true
	return costs


static func total_cost(costs: Array[int]) -> int:
	var total := 0
	for cost in costs:
		total += cost
	return total


static func can_deploy(roster: Dictionary, lineup: Array[String]) -> bool:
	var costs := cost_breakdown(roster, lineup)
	return costs.size() == lineup.size() and total_cost(costs) <= BUDGET


static func slot_angle_degrees(index: int, count: int) -> float:
	return 360.0 * index / maxi(count, 1)
