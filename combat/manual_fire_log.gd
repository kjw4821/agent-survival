extends RefCounted

const WEAPON_ID := "machine_gun"
const RANGE_PX := 240.0
const SCHEMA_VERSION := 1
const LOG_DIRECTORY := "user://manual_fire_logs"

var weapon_id := WEAPON_ID
var range_px := RANGE_PX
var run_id := Crypto.new().generate_random_bytes(16).hex_encode()
var samples: Array[Dictionary] = []
var target_choices: Array[Dictionary] = []
var _pending: Dictionary = {}
var _target_id := 0
var _last_shot_at := -1.0


func observe(
	stage: int, time: float, target_id: int, target_kind: String,
	distance_px: float, window_seconds: float
) -> void:
	if target_id != _target_id:
		discard_pending()
	if not _pending.is_empty() and time >= float(_pending["time_seconds"]) + window_seconds:
		_pending["fired"] = false
		samples.append(_pending)
		_pending = {}
	if _pending.is_empty():
		_target_id = target_id
		_pending = {
			"stage": stage,
			"time_seconds": time,
			"target_kind": target_kind,
			"distance_ratio": distance_px / range_px,
			"targets_in_range": 1,
			"first_shot": _last_shot_at < 0.0,
			"seconds_since_last_shot": null if _last_shot_at < 0.0 else time - _last_shot_at,
		}


func record_shot(time: float, direction: Vector2) -> void:
	_last_shot_at = time
	if _pending.is_empty():
		return
	_pending["fired"] = true
	_pending["aim_direction"] = [direction.x, direction.y]
	samples.append(_pending)
	_pending = {}


func discard_pending() -> void:
	_pending = {}
	_target_id = 0


func reset_shot_history() -> void:
	discard_pending()
	_last_shot_at = -1.0


func save(survived: bool, window_seconds: float) -> Error:
	if samples.is_empty() and target_choices.is_empty():
		return OK
	var directory := ProjectSettings.globalize_path(LOG_DIRECTORY)
	var error := DirAccess.make_dir_recursive_absolute(directory)
	if error != OK:
		return error
	var filename := run_id if weapon_id == WEAPON_ID else "%s_%s" % [run_id, weapon_id]
	var path := directory.path_join(filename + ".json")
	if FileAccess.file_exists(path):
		return OK
	var temporary_path := path + ".tmp"
	var file := FileAccess.open(temporary_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({
		"schema_version": SCHEMA_VERSION,
		"run_id": run_id,
		"weapon_id": weapon_id,
		"range_px": range_px,
		"window_seconds": window_seconds,
		"outcome": "cleared" if survived else "defeated",
		"samples": samples,
		"target_choice_schema_version": 1,
		"target_choices": target_choices,
	}, "\t"))
	file.flush()
	error = file.get_error()
	file.close()
	if error == OK:
		error = DirAccess.rename_absolute(temporary_path, path)
	if error != OK:
		DirAccess.remove_absolute(temporary_path)
	return error
