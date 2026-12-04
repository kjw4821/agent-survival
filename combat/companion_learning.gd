extends RefCounted

const Log = preload("res://combat/manual_fire_log.gd")
const FireModel = preload("res://combat/manual_fire_model.gd")
const TargetModel = preload("res://combat/target_choice_model.gd")
const Lineup = preload("res://combat/companion_lineup.gd")
const MODEL_DIR := "user://companion_models"
const REQUIRED_RUNS := 2
const TARGET_ROWS_PER_RUN := 10
const MAX_ROWS_PER_RUN := 256
const TRAINING_STEPS := 80


static func companion_id(weapon_id: String) -> String:
	return "learned-" + weapon_id


static func _path(weapon_id: String, model_type: String) -> String:
	return MODEL_DIR.path_join("%s_%s.json" % [weapon_id, model_type])


static func fire_model(weapon_id: String) -> FireModel:
	var model := FireModel.new()
	return model if model.load_model(_path(weapon_id, "fire"), Lineup.weapon_range(weapon_id), weapon_id) else null


static func target_model(weapon_id: String) -> TargetModel:
	var model := TargetModel.new()
	return model if model.load_model(_path(weapon_id, "target"), Lineup.weapon_range(weapon_id), weapon_id) else null


static func unlocked_roster() -> Dictionary:
	var roster := {}
	for weapon_id: String in Lineup.WEAPONS:
		if fire_model(weapon_id) != null:
			roster[companion_id(weapon_id)] = weapon_id
	return roster


static func _read_runs() -> Dictionary:
	var runs := {}
	var directory := DirAccess.open(Log.LOG_DIRECTORY)
	if directory == null:
		return runs
	for filename in directory.get_files():
		if filename.get_extension() != "json":
			continue
		var file := FileAccess.open(Log.LOG_DIRECTORY.path_join(filename), FileAccess.READ)
		if file == null:
			continue
		var data: Variant = JSON.parse_string(file.get_as_text())
		if not data is Dictionary or data.get("schema_version") != Log.SCHEMA_VERSION:
			continue
		var weapon_id: Variant = data.get("weapon_id")
		var run_id: Variant = data.get("run_id")
		if not Lineup.WEAPONS.has(weapon_id) or not run_id is String or run_id.is_empty():
			continue
		var key := "%s/%s" % [weapon_id, run_id]
		if data.get("range_px") != Lineup.weapon_range(weapon_id) or runs.has(key):
			continue
		runs[key] = data
	return runs


static func progress() -> Dictionary:
	var counts := {}
	for data: Dictionary in _read_runs().values():
		if _used_weapon(data, _fire_rows(data)):
			var weapon_id: String = data.weapon_id
			counts[weapon_id] = int(counts.get(weapon_id, 0)) + 1
	return counts


static func locked_label(weapon_id: String, counts: Dictionary) -> String:
	var name: String = Lineup.WEAPONS[weapon_id]["name"]
	var count: int = counts.get(weapon_id, 0)
	if count >= REQUIRED_RUNS:
		return "%s\n%d회 사용 · 학습 대기" % [name, count]
	return "%s %d회 사용 시 해금\n%d / %d회" % [name, REQUIRED_RUNS, count, REQUIRED_RUNS]


static func learn(weapon_id: String, window_seconds: float) -> String:
	var name: String = Lineup.WEAPONS[weapon_id]["name"]
	var messages := PackedStringArray()
	var needs_fire := fire_model(weapon_id) == null
	var needs_target := target_model(weapon_id) == null
	if not needs_fire and not needs_target:
		return ""
	var fire_runs: Array[Dictionary] = []
	var target_runs: Array[Dictionary] = []
	var count := 0
	for data: Dictionary in _read_runs().values():
		if data.weapon_id != weapon_id:
			continue
		if needs_fire:
			var fire_rows := _fire_rows(data)
			if _used_weapon(data, fire_rows):
				count += 1
			var window: Variant = data.get("window_seconds")
			if _number(window) and is_equal_approx(float(window), window_seconds):
				# Each partition needs both outcomes.
				var fired := 0
				for row: Array in fire_rows:
					fired += int(row[1])
				if fired > 0 and fired < fire_rows.size():
					fire_runs.append({"id": data.run_id, "rows": fire_rows})
		if needs_target:
			var target_rows := _target_rows(data)
			if target_rows.size() >= TARGET_ROWS_PER_RUN:
				target_runs.append({"id": data.run_id, "rows": target_rows})
	if needs_fire:
		if fire_runs.size() >= REQUIRED_RUNS:
			var fire_payload := _fit_fire(fire_runs[0], fire_runs[1], window_seconds)
			fire_payload["weapon_id"] = weapon_id
			fire_payload["range_px"] = Lineup.weapon_range(weapon_id)
			if _save(_path(weapon_id, "fire"), fire_payload) == OK:
				messages.append("%s 동료 해금" % name)
			else:
				messages.append("%s 발사 모델 저장 실패" % name)
		elif count >= REQUIRED_RUNS:
			messages.append("%s 학습 대기 · 발사와 대기가 모두 기록된 호환 회차 %d개 필요" % [name, REQUIRED_RUNS])
		else:
			messages.append("%s 동료 해금 진행 · %d / %d회" % [name, count, REQUIRED_RUNS])
	if needs_target and target_runs.size() >= REQUIRED_RUNS:
		var target_payload := _fit_target(target_runs[0], target_runs[1])
		target_payload["weapon_id"] = weapon_id
		target_payload["range_px"] = Lineup.weapon_range(weapon_id)
		if _save(_path(weapon_id, "target"), target_payload) == OK:
			messages.append("%s 표적 선택 학습 완료" % name)
		else:
			messages.append("%s 표적 모델 저장 실패" % name)
	return "\n".join(messages)


static func _used_weapon(data: Dictionary, fire_rows: Array) -> bool:
	for row: Array in fire_rows:
		if row[1] == 1:
			return true
	return not _target_rows(data).is_empty()


static func _fire_rows(data: Dictionary) -> Array:
	var rows := []
	var samples: Variant = data.get("samples")
	if not samples is Array:
		return rows
	var step := maxi(1, ceili(float(samples.size()) / MAX_ROWS_PER_RUN))
	# Keep up to the cap for each outcome so rare waits survive sampling.
	var counts := [0, 0]
	var seen := [0, 0]
	for sample: Variant in samples:
		if not sample is Dictionary or not sample.get("fired") is bool:
			continue
		var kind := FireModel.TARGET_KINDS.find(sample.get("target_kind"))
		var distance: Variant = sample.get("distance_ratio")
		var first: Variant = sample.get("first_shot")
		var seconds: Variant = sample.get("seconds_since_last_shot")
		if kind < 0 or not _number(distance) or distance < 0.0 or distance > 1.0 or not first is bool:
			continue
		if not first and (not _number(seconds) or seconds < 0.0):
			continue
		var label := int(sample.fired)
		seen[label] += 1
		if counts[label] >= MAX_ROWS_PER_RUN or (seen[label] - 1) % step != 0:
			continue
		var features := [float(distance), 0.0 if first else float(seconds), float(first)]
		for index in FireModel.TARGET_KINDS.size():
			features.append(float(index == kind))
		rows.append([features, label])
		counts[label] += 1
	return rows


static func _fit_fire(training: Dictionary, validation: Dictionary, window_seconds: float) -> Dictionary:
	var width := FireModel.FEATURES.size()
	var mean := _zeros(width)
	var scale := _zeros(width)
	var weights := _zeros(width)
	var intercept := 0.0
	var rows: Array = training.rows
	for row: Array in rows:
		for index in width:
			mean[index] += float(row[0][index]) / rows.size()
	for row: Array in rows:
		for index in width:
			scale[index] += pow(float(row[0][index]) - mean[index], 2.0) / rows.size()
	for index in width:
		scale[index] = sqrt(scale[index]) if scale[index] > 0.000001 else 1.0
	for row: Array in rows:
		for index in width:
			row[0][index] = (float(row[0][index]) - mean[index]) / scale[index]
	for iteration in TRAINING_STEPS:
		var gradient := _zeros(width)
		var bias_gradient := 0.0
		for row: Array in rows:
			var score := intercept + _dot(row[0], weights)
			var residual := 1.0 / (1.0 + exp(-score)) - float(row[1])
			bias_gradient += residual
			for index in width:
				gradient[index] += residual * float(row[0][index])
		for index in width:
			weights[index] -= 0.3 * (gradient[index] / rows.size() + 0.01 * weights[index])
		intercept -= 0.3 * bias_gradient / rows.size()
	var correct := 0
	for row: Array in validation.rows:
		var score := intercept
		for index in width:
			score += weights[index] * (float(row[0][index]) - mean[index]) / scale[index]
		correct += int(int(score >= 0.0) == row[1])
	return {
		"model_schema_version": 1, "log_schema_version": Log.SCHEMA_VERSION,
		"feature_schema_version": 1, "feature_order": FireModel.FEATURES,
		"window_seconds": window_seconds, "threshold": 0.5,
		"mean": mean, "scale": scale, "weights": weights, "intercept": intercept,
		"training_run_ids": [training.id], "validation_run_ids": [validation.id],
		"validation_correct": correct, "validation_total": validation.rows.size(),
	}


static func _target_rows(data: Dictionary) -> Array:
	var rows := []
	var choices: Variant = data.get("target_choices")
	if data.get("target_choice_schema_version") != 1 or not choices is Array:
		return rows
	var step := maxi(1, ceili(float(choices.size()) / MAX_ROWS_PER_RUN))
	for index in range(0, choices.size(), step):
		var choice: Variant = choices[index]
		if not choice is Dictionary or not choice.get("candidates") is Array:
			continue
		var chosen: Variant = choice.get("chosen_index", choice.get("selected_index"))
		if not _number(chosen) or int(chosen) != chosen or chosen < 0 or chosen >= choice.candidates.size():
			continue
		var candidates := []
		for entry: Variant in choice.candidates:
			if not entry is Dictionary or not _number(entry.get("distance_ratio")) or not _number(entry.get("health_ratio")):
				break
			var kind := FireModel.TARGET_KINDS.find(entry.get("target_kind"))
			if kind < 0:
				break
			var features := [float(entry.distance_ratio), float(entry.health_ratio)]
			for type in FireModel.TARGET_KINDS.size():
				features.append(float(type == kind))
			candidates.append(features)
		if candidates.size() >= 2 and candidates.size() == choice.candidates.size():
			rows.append([candidates, int(chosen)])
	return rows


static func _fit_target(training: Dictionary, validation: Dictionary) -> Dictionary:
	var width := TargetModel.FEATURES.size()
	var weights := _zeros(width)
	var rows: Array = training.rows
	for iteration in TRAINING_STEPS:
		var gradient := _zeros(width)
		for row: Array in rows:
			var candidates: Array = row[0]
			var probabilities := []
			var total := 0.0
			for candidate: Array in candidates:
				var likelihood := exp(clampf(_dot(candidate, weights), -40.0, 40.0))
				probabilities.append(likelihood)
				total += likelihood
			for index in candidates.size():
				var residual := float(probabilities[index]) / total - float(index == row[1])
				for feature in width:
					gradient[feature] += residual * float(candidates[index][feature])
		for feature in width:
			weights[feature] -= 0.3 * (gradient[feature] / rows.size() + 0.01 * weights[feature])
	var correct := 0
	for row: Array in validation.rows:
		var best := 0
		var candidates: Array = row[0]
		var best_score := -INF
		for index in candidates.size():
			var score := _dot(candidates[index], weights)
			if score > best_score or (score == best_score and candidates[index][0] < candidates[best][0]):
				best = index
				best_score = score
		correct += int(best == row[1])
	return {
		"schema_version": 1, "features": TargetModel.FEATURES, "weights": weights,
		"training_run_ids": [training.id], "validation_run_ids": [validation.id],
		"validation_correct": correct, "validation_total": validation.rows.size(),
	}


static func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))


static func _zeros(width: int) -> Array[float]:
	var values: Array[float] = []
	values.resize(width)
	values.fill(0.0)
	return values


static func _dot(features: Array, weights: Array[float]) -> float:
	var score := 0.0
	for index in weights.size():
		score += float(features[index]) * weights[index]
	return score


static func _save(path: String, data: Dictionary) -> Error:
	var directory := ProjectSettings.globalize_path(MODEL_DIR)
	var error := DirAccess.make_dir_recursive_absolute(directory)
	if error != OK:
		return error
	var destination := ProjectSettings.globalize_path(path)
	var temporary := destination + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data))
	file.flush()
	error = file.get_error()
	file.close()
	if error == OK:
		error = DirAccess.rename_absolute(temporary, destination)
	if error != OK:
		DirAccess.remove_absolute(temporary)
	return error
