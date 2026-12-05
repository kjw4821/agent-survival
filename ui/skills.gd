extends Control

const Progress = preload("res://combat/skill_progress.gd")
const BRANCHES := [["생존", "health", "heal"], ["주무기", "damage", "reload"], ["동료 지휘", "ally", "budget"]]
const COLORS := [Color("#69dab2"), Color("#f5b867"), Color("#7bc2fb")]
const DIRECTIONS := [Vector2(-1, 0.42), Vector2(0, -0.48), Vector2(1, 0.42)]
var centers := {}
var acquired: Array = []
var selected := "root"
@onready var graph: Control = $Center/Content/Branches
var buttons := {}
@onready var content := $Center/Content
@onready var buy: Button = $Center/Content/Buy


func _ready() -> void:
	graph.draw.connect(_draw_paths)
	_add_node("root", "초기 코스트 +2", Vector2.ZERO)
	for i in BRANCHES.size():
		var branch: Array = BRANCHES[i]
		for tier in [1, 2]:
			var id: String = branch[tier]
			_add_node(id, Progress.SKILLS[id][0], DIRECTIONS[i] * 135 * tier)
		var heading := Label.new()
		heading.text = branch[0]
		heading.modulate = COLORS[i]
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		graph.add_child(heading)
		heading.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		heading.offset_left = DIRECTIONS[i].x * 270 - 60
		heading.offset_top = DIRECTIONS[i].y * 270 + (26 if i != 1 else -32)
		heading.size = Vector2(120, 24)
	buy.pressed.connect(_purchase)
	content.get_node("Back").pressed.connect(func(): get_tree().change_scene_to_file("res://ui/main_menu.tscn"))
	_select(selected)


func _add_node(id: String, title: String, offset: Vector2) -> void:
	var button := Button.new()
	graph.add_child(button)
	button.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	button.offset_left = offset.x - 65
	button.offset_right = offset.x + 65
	button.offset_top = offset.y - 20
	button.offset_bottom = offset.y + 20
	button.text = title
	button.pressed.connect(_select.bind(id))
	buttons[id] = button
	centers[id] = offset


func _draw_paths() -> void:
	var origin := graph.size / 2
	for i in BRANCHES.size():
		var start := origin
		for id: String in BRANCHES[i].slice(1):
			var end: Vector2 = origin + centers[id]
			var tint: Color = COLORS[i] if id in acquired else Color("#415466")
			graph.draw_line(start, end, tint, 3, true)
			start = end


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
		for key: String in BRANCHES[i].slice(1):
			var prerequisite: String = Progress.SKILLS[key][3]
			var available := prerequisite.is_empty() or prerequisite in skills
			_style_node(key, COLORS[i] if available else Color("#536475"), key in skills)
	graph.queue_redraw()
	if id == "root":
		content.get_node("Detail").text = "시작점 · 초기 편성 코스트 +2 (2 → 4)"
		buy.text = "기본 습득"
		buy.disabled = true
		return
	var info: Array = Progress.SKILLS[id]
	var locked: bool = info[3] != "" and info[3] not in skills
	content.get_node("Detail").text = "%s · %s" % [info[0], info[1]]
	buy.text = "습득 · %d G" % info[2]
	if id in skills:
		buy.text = "습득 완료"
	elif locked:
		buy.text = "%s 습득 필요" % Progress.SKILLS[info[3]][0]
	elif gold < int(info[2]):
		buy.text += " · 골드 부족"
	buy.disabled = id in skills or locked or gold < int(info[2])


func _purchase() -> void:
	var error := Progress.purchase(selected)
	_select(selected)
	if error != OK:
		content.get_node("Detail").text = "스킬 구매를 저장하지 못했습니다."
