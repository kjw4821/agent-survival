extends Control

const Progress = preload("res://combat/skill_progress.gd")
const ICON_SHEET := preload("res://ui/skill_icons.svg")
const ICON_ORDER := ["root", "health", "heal", "damage", "reload", "ally", "budget",
	"regeneration", "rapid_fire", "veteran_ally", "adaptation", "weapon_maintenance", "review", "weapon_mastery",
	"revival", "cost_reduction"]
const BRANCHES := [
	["health", "heal", "regeneration", "adaptation", "revival"],
	["damage", "reload", "rapid_fire", "weapon_maintenance", "weapon_mastery"],
	["ally", "budget", "veteran_ally", "review", "cost_reduction"],
]
const COLORS := [Color("#ff666b"), Color("#39eac3"), Color("#bd91ff")]
const ROOT_OFFSET := Vector2(0, -150)
const COLUMN_SPACING := 200
const ROW_SPACING := 60
var centers := {}
var acquired: Array = []
var selected := "root"
@onready var graph: Control = $Center/Content/Branches
var buttons := {}
@onready var content := $Center/Content
@onready var buy: Button = $Center/Content/Buy


func _ready() -> void:
	Music.play_track(Music.Track.SKILLS)
	var title_label: Label = content.get_node("Title")
	var title_width := title_label.get_combined_minimum_size().x
	for button: Button in [buy, content.get_node("Back")]:
		button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		button.custom_minimum_size.x = title_width
	graph.draw.connect(_draw_paths)
	_add_node("root", "초기 코스트 +2", ROOT_OFFSET)
	for i in BRANCHES.size():
		var branch: Array = BRANCHES[i]
		for tier in branch.size():
			var id: String = branch[tier]
			_add_node(id, Progress.SKILLS[id][0], ROOT_OFFSET + Vector2((i - 1) * COLUMN_SPACING, (tier + 1) * ROW_SPACING))
	buy.pressed.connect(_purchase)
	content.get_node("Back").pressed.connect(func(): get_tree().change_scene_to_file("res://ui/main_menu.tscn"))
	_select(selected)


func _add_node(id: String, title: String, offset: Vector2) -> void:
	var button := Button.new()
	graph.add_child(button)
	button.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	button.offset_left = offset.x - 28
	button.offset_right = offset.x + 28
	button.offset_top = offset.y - 28
	button.offset_bottom = offset.y + 28
	var icon := AtlasTexture.new()
	icon.atlas = ICON_SHEET
	icon.region = Rect2(ICON_ORDER.find(id) * 40, 0, 40, 40)
	button.icon = icon
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.accessibility_name = title
	button.pressed.connect(_select.bind(id))
	buttons[id] = button
	centers[id] = offset


func _draw_paths() -> void:
	var origin := graph.size / 2
	var junction := origin + ROOT_OFFSET + Vector2.DOWN * ROW_SPACING / 2
	var neutral := Color("#647688")
	graph.draw_line(origin + ROOT_OFFSET, junction, neutral, 2, true)
	graph.draw_line(junction + Vector2.LEFT * COLUMN_SPACING, junction + Vector2.RIGHT * COLUMN_SPACING, neutral, 2, true)
	for i in BRANCHES.size():
		var start := junction + Vector2.RIGHT * (i - 1) * COLUMN_SPACING
		for id: String in BRANCHES[i]:
			var center: Vector2 = origin + centers[id]
			var tint: Color = COLORS[i] if id in acquired else neutral
			graph.draw_line(start, center, tint, 2, true)
			start = center



func _style_node(id: String, tint: Color, active: bool) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = tint.darkened(0.65) if active else Color("#132535")
	box.border_color = tint
	box.set_border_width_all(3 if id == selected else 1)
	box.set_corner_radius_all(16)
	var button: Button = buttons[id]
	button.add_theme_stylebox_override("normal", box)
	var hover := box.duplicate() as StyleBoxFlat
	hover.bg_color = box.bg_color.lightened(0.12)
	button.add_theme_stylebox_override("hover", hover)
	var pressed := box.duplicate() as StyleBoxFlat
	pressed.bg_color = box.bg_color.darkened(0.2)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = tint.lightened(0.35)
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(16)
	button.add_theme_stylebox_override("focus", focus)


func _select(id: String) -> void:
	selected = id
	var state := Progress.read()
	if state == null:
		content.get_node("Detail").text = "저장 데이터를 읽을 수 없습니다."
		buy.disabled = true
		return
	var skills := Progress.owned(state)
	var gold := int(state.get_value("profile", "gold"))
	content.get_node("Gold").text = "보유 골드   %d G" % gold
	acquired = skills
	_style_node("root", Color("#e2d8ae"), true)
	for i in BRANCHES.size():
		for key: String in BRANCHES[i]:
			var prerequisite: String = Progress.SKILLS[key][2]
			var available := prerequisite.is_empty() or prerequisite in skills
			_style_node(key, COLORS[i] if available else Color("#536475"), key in skills)
	graph.queue_redraw()
	if id == "root":
		content.get_node("Detail").text = "시작점 · 초기 편성 코스트 +2 (2 → 4)"
		buy.text = "기본 습득"
		buy.disabled = true
		return
	var info: Array = Progress.SKILLS[id]
	var locked: bool = info[2] != "" and info[2] not in skills
	var cost := Progress.skill_cost(id)
	content.get_node("Detail").text = info[1]
	buy.text = "습득 · %d G" % cost
	if id in skills:
		buy.text = "습득 완료"
	elif locked:
		buy.text = "선행 스킬 필요"
	elif gold < cost:
		buy.text += " · 골드 부족"
	buy.disabled = id in skills or locked or gold < cost


func _purchase() -> void:
	var error := Progress.purchase(selected)
	_select(selected)
	if error != OK:
		content.get_node("Detail").text = "스킬 구매를 저장하지 못했습니다."
