extends RefCounted

const START_GOLD := 50
const PATH := "user://skill_progress.cfg"
const HEALTH_BONUS := 10
const UPGRADED_HEAL_FRACTION := 0.40
const FIRST_TIER_COST := 50
const PRIMARY_DAMAGE_MULTIPLIER := 1.10
const PRIMARY_RELOAD_TIME_MULTIPLIER := 0.90
# 이름, 효과, 선행 스킬
const SKILLS := {
	"health": ["기초 체력", "최대 체력 +10", ""],
	"heal": ["응급 처치", "회복 카드 효과 25% → 40%", "health"],
	"regeneration": ["자연 치유", "1초당 체력 1 회복", "heal"],
	"adaptation": ["적응", "받는 피해 20% 감소", "regeneration"],
	"revival": ["회생", "치명 피해 시 체력 20으로 부활 · 회차당 1회", "adaptation"],
	"damage": ["화력 훈련", "주무기 피해 +10%", ""],
	"reload": ["재장전 훈련", "재장전 시간 10% 감소", "damage"],
	"rapid_fire": ["연사 훈련", "주무기 발사 간격 10% 감소", "reload"],
	"weapon_maintenance": ["무기 손질", "주무기 Lv.1로 시작", "rapid_fire"],
	"weapon_mastery": ["무기 숙련", "주무기 Lv.2로 시작", "weapon_maintenance"],
	"ally": ["합동 훈련", "동료 무기 피해 +5%", ""],
	"budget": ["편성 확장", "초기 편성 코스트 +1", "ally"],
	"veteran_ally": ["숙련 동료", "동료 발사 간격 5% 감소", "budget"],
	"review": ["복습", "경험치 획득량 20% 증가", "veteran_ally"],
	"cost_reduction": ["비용 감소", "동료 한 기당 편성 코스트 −1", "review"],
}


static func skill_cost(id: String) -> int:
	var prerequisite: String = SKILLS[id][2]
	if prerequisite.is_empty():
		return FIRST_TIER_COST
	return 2 * skill_cost(prerequisite)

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
	var cost := skill_cost(id)
	var gold := int(state.get_value("profile", "gold"))
	if id in skills or gold < cost or (info[2] != "" and info[2] not in skills):
		return ERR_UNAVAILABLE
	skills.append(id)
	state.set_value("profile", "skills", skills)
	state.set_value("profile", "gold", gold - cost)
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
