extends Control

const RunState = preload("res://combat/run_state.gd")
const Lineup = preload("res://combat/companion_lineup.gd")
const Arena = preload("res://combat/arena.gd")
const ARENA_SCENE := preload("res://combat/arena.tscn")
const TILE_SIZE := Vector2(152, 88)

@onready var selected_row: HBoxContainer = $Center/Content/Selected
@onready var reserve_row: HBoxContainer = $Center/Content/Reserve
@onready var budget_label: Label = $Center/Content/Budget
@onready var reserve_heading: Label = $Center/Content/ReserveHeading
@onready var preview: Control = $Center/Content/Preview
@onready var debug_toggle: CheckButton = $Center/Content/DebugRoster
@onready var primary_weapon: OptionButton = $Center/Content/PrimaryWeapon

var run: RunState
var reward_selected := false
var roster := {}
var selected: Array[String] = []
var tiles: Dictionary = {}
var move_animation: Tween
var moving_button: Button


func _ready() -> void:
	debug_toggle.visible = OS.is_debug_build() and run == null
	debug_toggle.toggled.connect(_set_test_roster)
	preview.draw.connect(_draw_preview)
	if run == null:
		$Center/Content/Loadout.text = "주무기"
		primary_weapon.add_item("기관총", RunState.PrimaryWeapon.MACHINE_GUN)
		primary_weapon.add_item("권총", RunState.PrimaryWeapon.PISTOL)
		primary_weapon.add_item("샷건", RunState.PrimaryWeapon.SHOTGUN)
		primary_weapon.add_item("저격총", RunState.PrimaryWeapon.SNIPER)
		_refresh_lineup()
		$Center/Content/Deploy.grab_focus()
		return

	primary_weapon.hide()
	roster = run.roster.duplicate()
	selected = run.lineup.duplicate()
	_build_tiles()
	$Center/Content/Title.text = "휴식 · 동료 편성"
	$Center/Content/Back.hide()
	var deploy: Button = $Center/Content/Deploy
	if run.stage + 1 == RunState.BOSS_STAGE:
		deploy.text = "%d막 보스전 출전" % RunState.ACT
	else:
		deploy.text = "%d막 %d스테이지 출전" % [RunState.ACT, run.stage + 1]
	deploy.size_flags_horizontal = Control.SIZE_SHRINK_END
	deploy.custom_minimum_size.x = 200.0
	$Center.hide()
	$Rest.show()
	$Rest/Content/Heading.text = "%d막 %d스테이지 클리어" % [RunState.ACT, run.stage]
	var heal: Button = $Rest/Content/Cards/Heal
	heal.text = "체력 회복\n최대 체력의 %d%% 회복" % roundi(RunState.HEAL_FRACTION * 100)
	var attack: Button = $Rest/Content/Cards/Attack
	attack.text = "범용 공격력 +%d%%\n플레이어 및 동료 공격력 증가" % roundi(RunState.STAT_BONUS * 100)
	var move_speed: Button = $Rest/Content/Cards/MoveSpeed
	move_speed.text = "이동속도 +%d%%\n플레이어 이동속도 증가" % roundi(RunState.STAT_BONUS * 100)
	heal.pressed.connect(_choose_reward.bind(RunState.Reward.HEAL, "체력 회복"))
	attack.pressed.connect(_choose_reward.bind(RunState.Reward.ATTACK, "범용 공격력 증가"))
	move_speed.pressed.connect(_choose_reward.bind(RunState.Reward.MOVE_SPEED, "이동속도 증가"))
	heal.grab_focus()


func _choose_reward(reward: RunState.Reward, reward_name: String) -> void:
	if run == null or reward_selected:
		return
	reward_selected = true
	run.apply_reward(reward)
	$Center/Content/Loadout.text = "%s 선택 · 체력 %d / %d" % [reward_name, run.health, run.max_health]
	$Rest.hide()
	$Center.show()
	$Center/Content/Deploy.grab_focus()


func _set_test_roster(enabled: bool) -> void:
	if run != null:
		return
	_stop_move()
	for tile: Control in tiles.values():
		tile.get_parent().remove_child(tile)
		tile.queue_free()
	tiles.clear()
	selected.clear()
	roster = Lineup.DEBUG_ROSTER if enabled else {}
	_build_tiles()


func _build_tiles() -> void:

	for companion_id: String in roster:
		var tile := Control.new()
		tile.custom_minimum_size = TILE_SIZE
		var button := Button.new()
		button.size = TILE_SIZE

		button.pressed.connect(_toggle_companion.bind(companion_id))
		button.draw.connect(_draw_weapon_icon.bind(button))
		tile.add_child(button)
		reserve_row.add_child(tile)
		tiles[companion_id] = tile
	for companion_id in selected:
		tiles[companion_id].reparent(selected_row, false)
	_refresh_lineup()


func _toggle_companion(companion_id: String) -> void:
	var candidate := selected.duplicate()
	var removing := candidate.has(companion_id)
	if removing:
		candidate.erase(companion_id)
	else:
		candidate.append(companion_id)
	if not Lineup.can_deploy(roster, candidate):
		return
	_stop_move()
	var tile: Control = tiles[companion_id]
	var button: Button = tile.get_child(0)
	var start := button.global_position
	tile.reparent(reserve_row if removing else selected_row, false)
	selected = candidate
	_refresh_lineup()
	button.grab_focus()
	moving_button = button
	await get_tree().process_frame
	if moving_button != button:
		return
	button.global_position = start
	move_animation = create_tween()
	move_animation.tween_property(button, "position", Vector2.ZERO, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _stop_move() -> void:
	if move_animation != null and move_animation.is_valid():
		move_animation.kill()
	if is_instance_valid(moving_button):
		moving_button.position = Vector2.ZERO
	moving_button = null


func _refresh_lineup() -> void:
	var costs := Lineup.cost_breakdown(roster, selected)
	var used := Lineup.total_cost(costs)
	budget_label.text = "출전 동료   %d / %d 코스트" % [used, Lineup.BUDGET]
	if selected.is_empty():
		budget_label.text += "   ·   단독 출전"
	reserve_heading.text = "대기 동료"
	if reserve_row.get_child_count() == 0:
		reserve_heading.text += "   ·   편성 가능한 동료 없음"
	for companion_id: String in roster:
		var tile: Control = tiles[companion_id]
		var button: Button = tile.get_child(0)
		var slot := selected.find(companion_id)
		var cost := 0
		var shortfall := 0
		if slot >= 0:
			cost = costs[slot]
		else:
			var candidate := selected.duplicate()
			candidate.append(companion_id)
			var candidate_costs := Lineup.cost_breakdown(roster, candidate)
			cost = candidate_costs.back()
			shortfall = maxi(used + cost - Lineup.BUDGET, 0)
		var name: String = Lineup.WEAPONS[roster[companion_id]]["name"]
		var habit := "성향 미측정" if shortfall == 0 else "성향 미측정 · %d 부족" % shortfall
		var heading := "%d 코스트" % cost
		if slot >= 0:
			heading = "%d번 슬롯 · %s" % [slot + 1, heading]
		button.text = "%s\n\n%s · %s\n%s" % [heading, name, companion_id.get_slice("-", 1), habit]
		button.disabled = shortfall > 0
		button.modulate.a = 0.55 if button.disabled else 1.0
	preview.queue_redraw()


func _draw_weapon_icon(button: Button) -> void:
	var center := Vector2(button.size.x / 2.0, 38.0)
	var ink := Color("#f4bf68")
	button.draw_rect(Rect2(center + Vector2(-12, -4), Vector2(21, 7)), ink)
	button.draw_rect(Rect2(center + Vector2(9, -3), Vector2(9, 3)), ink)
	button.draw_line(center + Vector2(-5, 2), center + Vector2(-8, 8), ink, 4.0)
	button.draw_rect(Rect2(center + Vector2(0, 1), Vector2(6, 6)), ink)


func _draw_preview() -> void:
	var center := preview.size / 2.0
	var radius := 39.0
	preview.draw_arc(center, radius, 0.0, TAU, 48, Color("#526579"), 1.0, true)
	preview.draw_circle(center, 9.0, Color("#82d6ed"), true, -1.0, true)
	var font := get_theme_default_font()
	for index in selected.size():
		var angle := deg_to_rad(Lineup.slot_angle_degrees(index, selected.size()))
		var point := center + Vector2.from_angle(angle) * radius
		preview.draw_circle(point, 10.0, Color("#f4bf68"), true, -1.0, true)
		preview.draw_string(font, point + Vector2(-4, 5), str(index + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("#101c28"))


func _deploy() -> void:
	if run != null and not reward_selected:
		return
	if not Lineup.can_deploy(roster, selected):
		return
	var arena := ARENA_SCENE.instantiate() as Arena
	if run != null:
		arena.run = run
	var error := get_tree().change_scene_to_node(arena)
	if error != OK:
		arena.free()
		push_error("Could not open the arena: %s" % error_string(error))
		return
	arena.run.roster = roster.duplicate()
	arena.run.lineup = selected.duplicate()
	if run == null:
		arena.run.primary_weapon = primary_weapon.get_selected_id() as RunState.PrimaryWeapon
	else:
		arena.run.stage += 1


func _back_to_menu() -> void:
	get_tree().change_scene_to_file("res://ui/main_menu.tscn")
