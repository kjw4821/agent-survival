extends RefCounted

const Log = preload("res://combat/manual_fire_log.gd")
const FireModel = preload("res://combat/manual_fire_model.gd")
const TargetModel = preload("res://combat/target_choice_model.gd")
const Lineup = preload("res://combat/companion_lineup.gd")
const MODEL_DIR := "user://companion_models"
const MAX_TRAINING_BLOCKS := 6
const MIN_FIRE_ROWS := 10
const MIN_WAIT_ROWS := 5
const TARGET_ROWS_PER_BLOCK := 10
const MAX_ROWS_PER_BLOCK := 256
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
		if not model_pool(weapon_id).is_empty():
			roster[companion_id(weapon_id)] = weapon_id
	return roster


static func read_data(path: String) -> Dictionary:
	if FileAccess.file_exists(path):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary:
			return data
	return {}


static func model_pool(weapon_id: String) -> Array:
	var stored := read_data(_path(weapon_id, "pool"))
	if stored.get("version") == 1 and stored.get("models") is Array:
		return stored.models
	if fire_model(weapon_id) == null:
		return []
	return [{"id": "legacy", "fire": read_data(_path(weapon_id, "fire")),
		"target": read_data(_path(weapon_id, "target"))}]


static func save_slots(slots: Array) -> void:
	if _save(MODEL_DIR.path_join("lineup.json"), {"version": 1, "slots": slots}) != OK:
		push_warning("Could not save companion lineup")


static func _read_blocks() -> Array[Dictionary]:
	var blocks: Array[Dictionary] = []
	var keys := {}
	for path in [Log.LOG_DIRECTORY, Log.ACT_LOG_DIRECTORY, Log.STAGE_LOG_DIRECTORY]:
		var directory := DirAccess.open(path)
		if directory == null:
			continue
		for filename in directory.get_files():
			if filename.get_extension() != "json":
				continue
			var file := FileAccess.open(path.path_join(filename), FileAccess.READ)
			if file == null:
				continue
			var data: Variant = JSON.parse_string(file.get_as_text())
			if not data is Dictionary or data.get("schema_version") != Log.SCHEMA_VERSION:
				continue
			var weapon_id: Variant = data.get("weapon_id")
			var run_id: Variant = data.get("run_id")
			if not Lineup.WEAPONS.has(weapon_id) or not run_id is String or run_id.is_empty():
				continue
			var block_id: String = run_id
			var saved_at := 0.0
			if path == Log.STAGE_LOG_DIRECTORY:
				block_id = "%s/stage%d" % [run_id, int(data.stage_number)]
				saved_at = float(data.saved_at)
			elif path == Log.ACT_LOG_DIRECTORY:
				var act: Variant = data.get("act")
				if not _number(act) or act != int(act) or act < 1 or act > 3:
					continue
				block_id = "%s/act%d" % [run_id, int(act)]
				if _number(data.get("saved_at")):
					saved_at = float(data.saved_at)
			var key := "%s/%s" % [weapon_id, block_id]
			if data.get("range_px") != Lineup.weapon_range(weapon_id) or keys.has(key):
				continue
			keys[key] = true
			data["block_id"] = block_id
			data["sort_time"] = saved_at
			blocks.append(data)
	blocks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.sort_time == b.sort_time:
			return a.block_id < b.block_id
		return a.sort_time < b.sort_time
	)
	return blocks


static func progress() -> Dictionary:
	var counts := {}
	for data: Dictionary in _read_blocks():
		if _count_fires(_fire_rows(data)) > 0 or not _target_rows(data).is_empty():
			var weapon_id: String = data.weapon_id
			counts[weapon_id] = int(counts.get(weapon_id, 0)) + 1
	return counts


static func locked_label(weapon_id: String, counts: Dictionary) -> String:
	var name: String = Lineup.WEAPONS[weapon_id]["name"]
	var count: int = counts.get(weapon_id, 0)
	return "%s · 학습 준비 중\n유효 기록 %d개" % [name, count]


static func learn(weapon_id: String, window_seconds: float, block_id: String) -> String:
	var name: String = Lineup.WEAPONS[weapon_id]["name"]
	var messages := PackedStringArray()
	var fire_blocks: Array[Dictionary] = []
	var target_blocks: Array[Dictionary] = []
	for data: Dictionary in _read_blocks():
		if data.weapon_id != weapon_id:
			continue
		var window: Variant = data.get("window_seconds")
		if _number(window) and is_equal_approx(float(window), window_seconds):
			var fire_rows := _fire_rows(data)
			if not fire_rows.is_empty():
				fire_blocks.append({"id": data.block_id, "rows": fire_rows})
		var target_rows := _target_rows(data)
		if target_rows.size() >= TARGET_ROWS_PER_BLOCK:
			target_blocks.append({"id": data.block_id, "rows": target_rows})

	var pool := model_pool(weapon_id)
	if not pool.is_empty() and pool.back().get("id") == block_id:
		return ""
	var previous: Dictionary = {} if pool.is_empty() else pool.back()
	var snapshot := previous.duplicate(true)
	var updated := false
	var recent_fire := fire_blocks.slice(maxi(0, fire_blocks.size() - MAX_TRAINING_BLOCKS))
	if not recent_fire.is_empty() and recent_fire.back().id == block_id:
		var payload := _train_fire(recent_fire, window_seconds, true)
		if not payload.is_empty():
			payload["weapon_id"] = weapon_id
			payload["range_px"] = Lineup.weapon_range(weapon_id)
			snapshot["fire"] = payload
			updated = true
	if target_blocks.size() >= 2 and target_blocks.back().id == block_id and snapshot.has("fire"):
		var recent := target_blocks.slice(maxi(0, target_blocks.size() - MAX_TRAINING_BLOCKS))
		var payload := _fit_target(_combine_blocks(recent, recent.size() - 1), recent.back())
		payload["weapon_id"] = weapon_id
		payload["range_px"] = Lineup.weapon_range(weapon_id)
		snapshot["target"] = payload
		updated = true
	if updated:
		snapshot["id"] = block_id
		pool.append(snapshot)
		if pool.size() > 5:
			pool.pop_front()
		if _save(_path(weapon_id, "pool"), {"version": 1, "models": pool}) != OK:
			push_warning("Could not save companion pool: " + weapon_id)
		elif previous.is_empty():
			messages.append("%s 동료 사용 가능" % name)
	return "\n".join(messages)


static func _combine_blocks(blocks: Array[Dictionary], held_out: int) -> Dictionary:
	var rows := []
	var ids := []
	for index in blocks.size():
		if index == held_out:
			continue
		rows.append_array(blocks[index].rows)
		ids.append(blocks[index].id)
	return {"rows": rows, "ids": ids}


static func _count_fires(rows: Array) -> int:
	var count := 0
	for row: Array in rows:
		count += int(row[1])
	return count


static func _train_fire(blocks: Array[Dictionary], window_seconds: float, allow_constant: bool) -> Dictionary:
	var combined := _combine_blocks(blocks, -1)
	var fired := _count_fires(combined.rows)
	if allow_constant and fired >= MIN_FIRE_ROWS and fired == combined.rows.size():
		var width := FireModel.GROUP_FEATURES.size()
		var scale := _zeros(width)
		scale.fill(1.0)
		return {
			"model_schema_version": 1, "log_schema_version": Log.SCHEMA_VERSION,
			"feature_schema_version": 2, "feature_order": FireModel.GROUP_FEATURES,
			"window_seconds": window_seconds, "threshold": 0.5, "always_fire": true,
			"mean": _zeros(width), "scale": scale, "weights": _zeros(width), "intercept": 0.0,
			"training_block_ids": combined.ids, "validation_block_ids": [],
		}
	for index in range(blocks.size() - 1, -1, -1):
		var training := _combine_blocks(blocks, index)
		var training_fires := _count_fires(training.rows)
		if training_fires >= MIN_FIRE_ROWS and training.rows.size() - training_fires >= MIN_WAIT_ROWS:
			return _fit_fire(training, blocks[index], window_seconds)
	return {}


static func _fire_rows(data: Dictionary) -> Array:
	var rows := []
	var samples: Variant = data.get("samples")
	if not samples is Array:
		return rows
	var outcomes := [[], []]
	for sample: Variant in samples:
		if not sample is Dictionary or not sample.get("fired") is bool:
			continue
		var kind := FireModel.TARGET_KINDS.find(sample.get("target_kind"))
		var distance: Variant = sample.get("distance_ratio")
		var first: Variant = sample.get("first_shot")
		var seconds: Variant = sample.get("seconds_since_last_shot")
		var targets: Variant = sample.get("targets_in_range", 1)
		if kind < 0 or not _number(distance) or distance < 0.0 or distance > 1.0 or not first is bool:
			continue
		if not _number(targets) or targets < 1 or targets != int(targets):
			continue
		if not first and (not _number(seconds) or seconds < 0.0):
			continue
		var label := int(sample.fired)
		var features := [float(distance), 0.0 if first else float(seconds), float(first)]
		for index in FireModel.TARGET_KINDS.size():
			features.append(float(index == kind))
		features.append(float(targets))
		outcomes[label].append([features, label])
	# Preserve rare waits when downsampling long blocks.
	for outcome: Array in outcomes:
		var step := maxi(1, ceili(float(outcome.size()) / MAX_ROWS_PER_BLOCK))
		for index in range(0, outcome.size(), step):
			rows.append(outcome[index])
	return rows


static func _fit_fire(training: Dictionary, validation: Dictionary, window_seconds: float) -> Dictionary:
	var width := FireModel.GROUP_FEATURES.size()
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
		"feature_schema_version": 2, "feature_order": FireModel.GROUP_FEATURES,
		"window_seconds": window_seconds, "threshold": 0.5,
		"mean": mean, "scale": scale, "weights": weights, "intercept": intercept,
		"training_block_ids": training.ids, "validation_block_ids": [validation.id],
		"validation_correct": correct, "validation_total": validation.rows.size(),
	}


static func _target_rows(data: Dictionary) -> Array:
	var rows := []
	var choices: Variant = data.get("target_choices")
	if data.get("target_choice_schema_version") != 1 or not choices is Array:
		return rows
	var step := maxi(1, ceili(float(choices.size()) / MAX_ROWS_PER_BLOCK))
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
		"training_block_ids": training.ids, "validation_block_ids": [validation.id],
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
