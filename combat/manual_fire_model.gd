extends RefCounted

const TARGET_KINDS := ["RUNNER", "HEAVY", "CHARGER", "GUARD", "BOSS"]
const FEATURES := [
	"distance_ratio", "seconds_since_last_shot", "first_shot",
	"target_runner", "target_heavy", "target_charger", "target_guard", "target_boss",
]

var window_seconds: float
var threshold: float
var _mean: Array
var _scale: Array
var _weights: Array
var _intercept: float


func load_model(path: String, expected_range: float, weapon_id := "machine_gun") -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var payload: Variant = JSON.parse_string(file.get_as_text())
	if not payload is Dictionary:
		return false
	if (
		payload.get("model_schema_version") != 1 or payload.get("log_schema_version") != 1
		or payload.get("feature_schema_version") != 1 or payload.get("weapon_id") != weapon_id
		or payload.get("range_px") != expected_range or payload.get("feature_order") != FEATURES
	):
		return false
	for key in ["mean", "scale", "weights"]:
		var values: Variant = payload.get(key)
		if not values is Array or values.size() != FEATURES.size():
			return false
		for value in values:
			if not _is_number(value) or (key == "scale" and value <= 0.0):
				return false
	for key in ["window_seconds", "threshold", "intercept"]:
		if not _is_number(payload.get(key)):
			return false
	if payload.window_seconds <= 0.0 or payload.window_seconds > 1.0:
		return false
	if payload.threshold <= 0.0 or payload.threshold >= 1.0:
		return false
	window_seconds = payload.window_seconds
	threshold = payload.threshold
	_mean = payload.mean
	_scale = payload.scale
	_weights = payload.weights
	_intercept = payload.intercept
	return true


func should_fire(distance_ratio: float, seconds_since_shot: float, kind: String) -> bool:
	var first_shot := seconds_since_shot < 0.0
	var features := [distance_ratio, maxf(seconds_since_shot, 0.0), float(first_shot)]
	for target_kind in TARGET_KINDS:
		features.append(float(target_kind == kind))
	return fire_probability(features) >= threshold


func fire_probability(features: Array) -> float:
	var score := _intercept
	for index in FEATURES.size():
		score += (float(features[index]) - float(_mean[index])) / float(_scale[index]) * float(_weights[index])
	return 1.0 / (1.0 + exp(-score))


func _is_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))
