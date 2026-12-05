extends RefCounted

const START_GOLD := 50
const PATH := "user://skill_progress.cfg"
# 이름, 효과, 가격, 선행 스킬
const SKILLS := {
	"health": ["기초 체력", "최대 체력 +5", 30, ""],
	"heal": ["응급 처치", "회복 카드 효과 25% → 30%", 75, "health"],
	"damage": ["화력 훈련", "주무기 피해 +5%", 30, ""],
	"reload": ["재장전 훈련", "주무기 재장전 시간 5% 감소", 75, "damage"],
	"ally": ["합동 훈련", "동료 무기 피해 +5%", 30, ""],
	"budget": ["편성 확장", "시작 편성 예산 4 → 5", 75, "ally"],
}

static func read() -> ConfigFile:
	var state := ConfigFile.new()
	if not FileAccess.file_exists(PATH):
		state.set_value("profile", "gold", START_GOLD)
		return state
	if state.load(PATH) != OK or not state.has_section_key("profile", "gold"):
		return null
	return state


static func save(state: ConfigFile) -> Error:
	var error := state.save(PATH + ".tmp")
	if error == OK:
		error = DirAccess.rename_absolute(ProjectSettings.globalize_path(PATH + ".tmp"), ProjectSettings.globalize_path(PATH))
	return error


static func owned(state: ConfigFile) -> Array:
	return state.get_value("profile", "skills", []) if state != null else []


static func skills_unlocked(state: ConfigFile) -> bool:
	return state != null and bool(state.get_value("profile", "skills_unlocked", false))


static func purchase(id: String) -> Error:
	var state := read()
	if not skills_unlocked(state) or not SKILLS.has(id):
		return FAILED
	var skills := owned(state)
	var info: Array = SKILLS[id]
	var gold := int(state.get_value("profile", "gold"))
	if id in skills or gold < int(info[2]) or (info[3] != "" and info[3] not in skills):
		return ERR_UNAVAILABLE
	skills.append(id)
	state.set_value("profile", "skills", skills)
	state.set_value("profile", "gold", gold - int(info[2]))
	return save(state)


static func settle(run_id: String, stage: int, amount: int, run_ended: bool = false) -> Error:
	var state := read()
	if state == null:
		return FAILED
	if state.has_section_key("settled", run_id) and int(state.get_value("settled", run_id)) >= stage:
		if run_ended and not skills_unlocked(state):
			state.set_value("profile", "skills_unlocked", true)
			return save(state)
		return OK
	state.set_value("settled", run_id, stage)
	state.set_value("profile", "gold", int(state.get_value("profile", "gold")) + amount)
	if run_ended:
		state.set_value("profile", "skills_unlocked", true)
	return save(state)
