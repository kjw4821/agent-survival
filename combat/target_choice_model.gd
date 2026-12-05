extends RefCounted

const FEATURES := ["distance_ratio", "health_ratio", "RUNNER", "HEAVY", "CHARGER", "GUARD", "BOSS"]

var weights := PackedFloat64Array()


func load_model(path: String, targeting_range: float, weapon_id := "machine_gun") -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	return load_payload(JSON.parse_string(file.get_as_text()), targeting_range, weapon_id)


func load_payload(data: Variant, targeting_range: float, weapon_id: String) -> bool:
	if not data is Dictionary:
		return false
	if data.get("schema_version") != 1 or data.get("weapon_id") != weapon_id:
		return false
	if data.get("range_px") != targeting_range or data.get("features") != FEATURES:
		return false
	var values: Variant = data.get("weights")
	if not values is Array or values.size() != FEATURES.size():
		return false
	for value: Variant in values:
		if (not value is float and not value is int) or not is_finite(float(value)):
			return false
	weights = PackedFloat64Array(values)
	return true


func score(distance_ratio: float, health_ratio: float, kind: int) -> float:
	var result := weights[0] * distance_ratio + weights[1] * health_ratio
	# Older models have no type-specific weight for newly added enemies.
	if kind >= 0 and 2 + kind < weights.size():
		result += weights[2 + kind]
	return result
