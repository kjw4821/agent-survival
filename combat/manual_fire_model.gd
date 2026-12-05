extends RefCounted

const TARGET_KINDS := ["RUNNER", "HEAVY", "CHARGER", "GUARD", "BOSS"]
const FEATURES := [
	"distance_ratio", "seconds_since_last_shot", "first_shot",
	"target_runner", "target_heavy", "target_charger", "target_guard", "target_boss",
]

const GROUP_FEATURES := [
	"distance_ratio", "seconds_since_last_shot", "first_shot",
	"target_runner", "target_heavy", "target_charger", "target_guard", "target_boss",
	"targets_in_range",
]

var uses_group_features := false
var always_fire := false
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
	return load_payload(JSON.parse_string(file.get_as_text()), expected_range, weapon_id)


func load_payload(payload: Variant, expected_range: float, weapon_id: String) -> bool:
	if not payload is Dictionary:
		return false
	if (
		payload.get("model_schema_version") != 1 or payload.get("log_schema_version") != 1
		or payload.get("weapon_id") != weapon_id or payload.get("range_px") != expected_range
	):
		return false
	var version: Variant = payload.get("feature_schema_version")
	if version != 1 and version != 2:
		return false
	var feature_order := GROUP_FEATURES if version == 2 else FEATURES
	if payload.get("feature_order") != feature_order:
		return false
	for key in ["mean", "scale", "weights"]:
		var values: Variant = payload.get(key)
		if not values is Array or values.size() != feature_order.size():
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
	uses_group_features = version == 2
	always_fire = uses_group_features and payload.get("always_fire") == true
	window_seconds = payload.window_seconds
	threshold = payload.threshold
	_mean = payload.mean
	_scale = payload.scale
	_weights = payload.weights
	_intercept = payload.intercept
	return true


func should_fire(distance_ratio: float, seconds_since_shot: float, kind: String, targets_in_range := 1) -> bool:
	if always_fire:
		return true
	var first_shot := seconds_since_shot < 0.0
	var features := [distance_ratio, maxf(seconds_since_shot, 0.0), float(first_shot)]
	for target_kind in TARGET_KINDS:
		features.append(float(target_kind == kind))
	if uses_group_features:
		features.append(float(targets_in_range))
	return fire_probability(features) >= threshold


func fire_probability(features: Array) -> float:
	if always_fire:
		return 1.0
	var score := _intercept
	for index in _weights.size():
		score += (float(features[index]) - float(_mean[index])) / float(_scale[index]) * float(_weights[index])
	return 1.0 / (1.0 + exp(-score))


func _is_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))
