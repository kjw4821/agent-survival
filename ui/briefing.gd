extends Control

const Learning = preload("res://combat/companion_learning.gd")
const RunState = preload("res://combat/run_state.gd")
const Lineup = preload("res://combat/companion_lineup.gd")
const Weapon = preload("res://combat/weapon.gd")
const Arena = preload("res://combat/arena.gd")
const ARENA_SCENE := preload("res://combat/arena.tscn")
const TILE_SIZE := Vector2(174, 40)
const RESERVE_WEAPON_ORDER := ["pistol", "machine_gun", "shotgun", "sniper"]
@onready var selected_row: HBoxContainer = $Center/Content/Selected
@onready var reserve_row: HBoxContainer = $Center/Content/Reserve
@onready var budget_label: Label = $Center/Content/Budget
@onready var synergy_weapons: VBoxContainer = $Synergy/Layout/Weapons
@onready var synergy_panel: PanelContainer = $Synergy
@onready var effects_panel: PanelContainer = $Effects
@onready var deploy_button: Button = $Center/Content/Deploy
var preview_aim_angle := -PI / 6
var preview_weapons: Array[Weapon] = []
var preview_loadout: Array[String] = []
var preview_projectiles := Node2D.new()
var preview_firing := false

@onready var preview: Control = $Center/Content/Preview
@onready var primary_weapon: OptionButton = $Center/Content/WeaponRow/PrimaryWeapon
@onready var debug_stage: OptionButton = $DebugStage/Content/Stage

var run: RunState
var reward_selected := false
var roster := {}
var selected: Array[String] = []
var slot_models: Array = []
var reserve_buttons: Dictionary = {}
var synergy_headings: Dictionary = {}
var synergy_effects: Dictionary = {}
var move_animation: Tween
var moving_button: Button


var starting_skills := RunState.Progress.owned(RunState.Progress.read())


func _companion_budget() -> int:
	return run.companion_budget() if run != null else RunState.STARTING_COMPANION_BUDGET + int("budget" in starting_skills)


func _has_reduced_cost() -> bool:
	return "cost_reduction" in (run.skills if run != null else starting_skills)


func _ready() -> void:
	Music.play_track(Music.Track.BRIEFING if run == null else Music.Track.REST)
	_build_synergy_weapons()
	deploy_button.item_rect_changed.connect(_position_synergy_panel)
	reserve_row.item_rect_changed.connect(_position_synergy_panel)
	$Center/Content.item_rect_changed.connect(_position_synergy_panel)
	synergy_panel.resized.connect(_position_synergy_panel)
	_position_synergy_panel.call_deferred()
	add_child(preview_projectiles)
	move_child(preview_projectiles, $Center.get_index())
	preview.draw.connect(_draw_preview)
	primary_weapon.item_selected.connect(func(_index: int) -> void: preview.queue_redraw())
	_fill_primary_weapons()
	if run == null:
		if OS.is_debug_build():
			for index in RunState.ACT_COUNT * RunState.BOSS_STAGE:
				@warning_ignore("integer_division")
				var act := index / RunState.BOSS_STAGE + 1
				var stage := index % RunState.BOSS_STAGE + 1
				debug_stage.add_item("%d · %d-%d" % [index + 1, act, stage])
			debug_stage.select(0)
			$DebugStage.show()
		var title: Label = $Center/Content/Title
		var title_width := title.get_combined_minimum_size().x
		for button: Button in [deploy_button, $Center/Content/Back]:
			button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			button.custom_minimum_size.x = title_width * 3.0
		roster = Learning.unlocked_roster()
		var saved := Learning.read_data(Learning.MODEL_DIR.path_join("lineup.json"))
		if saved.get("version") == 1 and saved.get("slots") is Array:
			for snapshot: Variant in saved.slots:
				if not snapshot is Dictionary or not snapshot.get("fire") is Dictionary:
					continue
				var weapon_id: String = str(snapshot.fire.get("weapon_id", ""))
				var candidate := selected.duplicate()
				candidate.append(Learning.companion_id(weapon_id))
				if Lineup.can_deploy(roster, candidate, _companion_budget(), _has_reduced_cost()):
					selected = candidate
					slot_models.append(snapshot)
		_build_tiles()
		$Center/Content/Deploy.grab_focus()
		return

	$Center/Content.add_theme_constant_override("separation", 10)
	preview.custom_minimum_size.y = 112.0
	roster = run.roster.duplicate()
	roster.merge(Learning.unlocked_roster(), true)
	selected = run.lineup.duplicate()
	slot_models = run.slot_models.duplicate()
	_build_tiles()
	$Center/Content/Title.text = "휴식 · 동료 편성"
	$Center/Content/Back.hide()
	var deploy: Button = $Center/Content/Deploy
	if run.stage == RunState.BOSS_STAGE:
		deploy.text = "%d막 1스테이지 출전" % (run.act + 1)
	elif run.stage + 1 == RunState.BOSS_STAGE:
		deploy.text = "%d막 보스전 출전" % run.act
	else:
		deploy.text = "%d막 %d스테이지 출전" % [run.act, run.stage + 1]
	deploy.size_flags_horizontal = Control.SIZE_SHRINK_END
	deploy.custom_minimum_size.x = 200.0
	if run.stage == RunState.BOSS_STAGE:
		reward_selected = true
		_refresh_reward_effects()
		$Center/Content/Title.text = "%d막 보스 클리어 · 다음 막 편성" % run.act
		$Center/Content/Title.text += " · " + run.gold_notice
		deploy.grab_focus()
		return
	$Center.hide()
	synergy_panel.hide()
	$Rest.show()
	$Rest/Content/Heading.text = "%d막 %d스테이지 클리어" % [run.act, run.stage]
	$Rest/Content/Heading.text += " · " + run.gold_notice
	var cards: HBoxContainer = $Rest/Content/Cards
	var rewards := run.draw_stage_rewards()
	for index in rewards.size():
		var card: Button = cards.get_child(index)
		_configure_reward_card(card, rewards[index])
	(cards.get_child(0) as Button).grab_focus()


func _fill_primary_weapons() -> void:
	for weapon: RunState.PrimaryWeapon in Arena.PRIMARY_WEAPON_IDS:
		var weapon_id: String = Arena.PRIMARY_WEAPON_IDS[weapon]
		var title: String = Lineup.WEAPONS[weapon_id]["name"]
		var level := run.level_for_weapon(weapon) if run != null else RunState.starting_weapon_level(starting_skills)
		title += " · Lv.%d" % level
		primary_weapon.add_item(title, weapon)
	var active_weapon := RunState.PrimaryWeapon.MACHINE_GUN if run == null else run.primary_weapon
	primary_weapon.select(primary_weapon.get_item_index(active_weapon))


func _configure_reward_card(card: Button, reward: RunState.Reward) -> void:
	var reward_name: String
	var effect: String
	match reward:
		RunState.Reward.HEAL:
			reward_name = "체력 회복"
			effect = "최대 체력의 %d%% 회복" % roundi(run.heal_fraction() * 100)
		RunState.Reward.ATTACK:
			reward_name = "범용 공격력 +%d%%" % roundi(RunState.STAT_BONUS * 100)
			effect = "플레이어 및 동료 공격력 증가"
		RunState.Reward.MOVE_SPEED:
			reward_name = "이동속도 +%d%%" % roundi(RunState.STAT_BONUS * 100)
			effect = "플레이어 이동속도 증가"
		RunState.Reward.WEAPON_LEVEL:
			var next_level := run.weapon_level + 1
			var weapon_id: String = Arena.PRIMARY_WEAPON_IDS[run.primary_weapon]
			var weapon_name: String = Lineup.WEAPONS[weapon_id]["name"]
			reward_name = "%s Lv.%d → Lv.%d" % [weapon_name, run.weapon_level, next_level]
			effect = RunState.WEAPON_UPGRADES[weapon_id][next_level - 1]["text"]
	card.text = "%s\n%s" % [reward_name, effect]
	card.set_meta("custom_press_sound", true)
	card.pressed.connect(_choose_reward.bind(reward))


func _choose_reward(reward: RunState.Reward) -> void:
	if run == null or reward_selected:
		return
	reward_selected = true
	run.apply_reward(reward)
	SoundEffects.play("reward")
	primary_weapon.clear()
	_fill_primary_weapons()
	_refresh_reward_effects()
	$Rest.hide()
	$Center.show()
	synergy_panel.visible = not selected.is_empty()
	$Center/Content/Deploy.grab_focus()


func _refresh_reward_effects() -> void:
	var lines := PackedStringArray()
	if run.attack_multiplier > 1.0:
		lines.append("범용 공격력 +%d%%" % roundi((run.attack_multiplier - 1.0) * 100))
	if run.move_speed_multiplier > 1.0:
		lines.append("이동속도 +%d%%" % roundi((run.move_speed_multiplier - 1.0) * 100))
	if run.heal_cards_used > 0:
		lines.append("체력 회복 %d회" % run.heal_cards_used)
	$Effects/Layout/Bonuses.text = "\n".join(lines)
	effects_panel.visible = not lines.is_empty()


func _build_tiles() -> void:
	for weapon_id: String in RESERVE_WEAPON_ORDER:
		var companion_id := Learning.companion_id(weapon_id)
		var button := Button.new()
		button.custom_minimum_size = TILE_SIZE
		reserve_row.add_child(button)
		if not roster.has(companion_id):
			button.text = "%s - 2회 사용시 해금" % Lineup.WEAPONS[weapon_id]["name"]
			button.disabled = true
			continue
		button.pressed.connect(_add_companion.bind(companion_id))
		reserve_buttons[companion_id] = button
	for index in selected.size():
		_add_selected_tile()
	_refresh_lineup()


func _add_selected_tile() -> Button:
	var tile := Control.new()
	tile.custom_minimum_size = TILE_SIZE
	var button := Button.new()
	button.size = TILE_SIZE
	button.pressed.connect(_remove_companion.bind(tile))
	tile.add_child(button)
	selected_row.add_child(tile)
	return button


func _add_companion(companion_id: String) -> void:
	var candidate := selected.duplicate()
	candidate.append(companion_id)
	if not Lineup.can_deploy(roster, candidate, _companion_budget(), _has_reduced_cost()):
		return
	var pool := Learning.model_pool(roster[companion_id])
	if pool.is_empty():
		return
	slot_models.append(pool.pick_random())
	Learning.save_slots(slot_models)
	_stop_move()
	var source: Button = reserve_buttons[companion_id]
	var start := source.global_position
	var button := _add_selected_tile()
	selected = candidate
	_refresh_lineup()
	button.hide()
	button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.z_index = 1
	moving_button = button
	await get_tree().process_frame
	if moving_button != button:
		return
	button.global_position = start
	button.show()
	move_animation = create_tween()
	move_animation.tween_property(button, "position", Vector2.ZERO, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	move_animation.finished.connect(_stop_move)


func _remove_companion(tile: Control) -> void:
	_stop_move()
	selected.remove_at(tile.get_index())
	slot_models.remove_at(tile.get_index())
	Learning.save_slots(slot_models)
	selected_row.remove_child(tile)
	tile.queue_free()
	_refresh_lineup()


func _stop_move() -> void:
	if move_animation != null and move_animation.is_valid():
		move_animation.kill()
	if is_instance_valid(moving_button):
		moving_button.position = Vector2.ZERO
		moving_button.mouse_filter = Control.MOUSE_FILTER_STOP
		moving_button.z_index = 0
		moving_button.show()
	moving_button = null


func _position_synergy_panel() -> void:
	var bottom := deploy_button.get_global_rect().position.y
	if reserve_row.is_visible_in_tree():
		bottom = minf(bottom, reserve_row.get_global_rect().position.y)
	var panel_top := maxf(12.0, bottom - global_position.y - synergy_panel.size.y - 8.0)
	synergy_panel.position.y = panel_top
	effects_panel.position.y = panel_top


func _build_synergy_weapons() -> void:
	for weapon_id in RESERVE_WEAPON_ORDER:
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 1)
		synergy_weapons.add_child(column)
		var heading := Label.new()
		column.add_child(heading)
		synergy_headings[weapon_id] = heading
		var effect := Label.new()
		effect.add_theme_font_size_override("font_size", 13)
		effect.text = Lineup.DUPLICATE_SYNERGIES[weapon_id]["description"]
		column.add_child(effect)
		synergy_effects[weapon_id] = effect


func _refresh_synergies() -> void:
	var counts := Lineup.weapon_counts(roster, selected)
	var active := Lineup.active_synergies(roster, selected)
	synergy_panel.visible = not counts.is_empty()
	for weapon_id in RESERVE_WEAPON_ORDER:
		var heading: Label = synergy_headings[weapon_id]
		var effect: Label = synergy_effects[weapon_id]
		var count: int = counts.get(weapon_id, 0)
		var column := heading.get_parent() as VBoxContainer
		column.visible = count > 0
		var enabled := active.has(weapon_id)
		heading.text = "%s  %s  %d/%d" % [
			"◆" if enabled else "◇", Lineup.WEAPONS[weapon_id]["name"],
			count, Lineup.DUPLICATE_THRESHOLD,
		]
		var color := Color("#ffd685") if enabled else Color("#9aaebb")
		heading.add_theme_color_override("font_color", color)
		effect.add_theme_color_override("font_color", color)


func _refresh_lineup() -> void:
	var costs := Lineup.cost_breakdown(roster, selected, _has_reduced_cost())
	var used := Lineup.total_cost(costs)
	_refresh_synergies()
	budget_label.text = "Cost : %d / %d" % [used, _companion_budget()]
	for slot in selected.size():
		var companion_id := selected[slot]
		var tile := selected_row.get_child(slot)
		var button: Button = tile.get_child(0)
		var weapon_id: String = roster[companion_id]
		var weapon_name: String = Lineup.WEAPONS[weapon_id]["name"]
		button.text = "%s - cost %d" % [weapon_name, costs[slot]]
	for companion_id: String in reserve_buttons:
		var button: Button = reserve_buttons[companion_id]
		var weapon_id: String = roster[companion_id]
		var weapon_name: String = Lineup.WEAPONS[weapon_id]["name"]
		var candidate := selected.duplicate()
		candidate.append(companion_id)
		var candidate_costs := Lineup.cost_breakdown(roster, candidate, _has_reduced_cost())
		var cost: int = candidate_costs.back()
		var shortfall := maxi(used + cost - _companion_budget(), 0)
		button.text = "%s - cost %d" % [weapon_name, cost]
		button.disabled = shortfall > 0
		button.modulate.a = 0.55 if button.disabled else 1.0
	preview.queue_redraw()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		preview_firing = false
		if event.pressed and preview.is_visible_in_tree():
			var hovered := get_viewport().gui_get_hovered_control()
			if hovered is BaseButton:
				return
			preview_firing = true
			_update_preview_weapons()
			_fire_preview()
	elif event.is_action_pressed("reload") and preview.is_visible_in_tree():
		for weapon in preview_weapons:
			weapon.start_reload()


func _physics_process(_delta: float) -> void:
	if not preview.is_visible_in_tree():
		preview_firing = false
		return
	_update_preview_weapons()
	if preview_firing and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_fire_preview()


func _update_preview_weapons() -> void:
	var primary := primary_weapon.get_selected_id()
	var primary_id: String = Arena.PRIMARY_WEAPON_IDS.get(primary, "machine_gun")
	var loadout: Array[String] = [primary_id]
	for companion_id in selected:
		loadout.append(roster[companion_id])
	if loadout != preview_loadout:
		for weapon in preview_weapons:
			weapon.queue_free()
		preview_weapons.clear()
		preview_loadout = loadout
		var skills := run.skills if run != null else starting_skills
		var attack := run.attack_multiplier if run != null else 1.0
		var level := run.level_for_weapon(primary) if run != null else RunState.starting_weapon_level(skills)
		var synergies := Lineup.active_synergies(roster, selected)
		for slot in loadout.size():
			var weapon := Weapon.new()
			var weapon_id := loadout[slot]
			weapon.projectiles = preview_projectiles
			weapon.ammo_ring_radius = 19.0 if slot == 0 else 13.0
			if slot == 0:
				Arena.configure_primary_weapon(weapon, weapon_id, level, skills, attack)
			else:
				Arena.configure_companion_weapon(weapon, weapon_id, synergies.get(weapon_id, {}), skills, attack)
			preview.add_child(weapon)
			preview_weapons.append(weapon)
	var center := preview.size * 0.5
	preview_weapons[0].position = center
	for index in selected.size():
		preview_weapons[index + 1].position = _preview_slot_position(center, index)


func _fire_preview() -> void:
	var pointer := preview.get_global_mouse_position()
	for weapon in preview_weapons:
		weapon.try_fire(pointer - weapon.global_position)


func _preview_slot_position(center: Vector2, index: int) -> Vector2:
	var angle := deg_to_rad(Lineup.slot_angle_degrees(index, selected.size()))
	return center + Vector2.from_angle(angle) * 39.0


func _process(delta: float) -> void:
	if not preview.is_visible_in_tree():
		return
	var to_pointer := preview.get_local_mouse_position() - preview.size * 0.5
	if to_pointer.length_squared() > 1.0:
		preview_aim_angle = lerp_angle(preview_aim_angle, to_pointer.angle(), 1.0 - exp(-18.0 * delta))
	preview.queue_redraw()


func _draw_preview() -> void:
	var center := preview.size / 2.0
	var radius := 39.0
	preview.draw_arc(center, radius, 0.0, TAU, 48, Color("#526579"), 1.0, true)
	var primary_id: String = Arena.PRIMARY_WEAPON_IDS.get(primary_weapon.get_selected_id(), "machine_gun")
	var aim := Vector2.from_angle(preview_aim_angle)
	preview.draw_line(center, center + aim * 25.0, Color("#d8fff9"), 7.0, true)
	preview.draw_circle(center, 15.0, Lineup.UNIT_COLORS[primary_id], true, -1.0, true)
	preview.draw_circle(center, 14.0, Color.WHITE, false, 2.0, true)
	preview.draw_circle(center, 6.0, Color("#284a59"), true, -1.0, true)
	var pointer := preview.get_local_mouse_position()
	for index in selected.size():
		var point := _preview_slot_position(center, index)
		var companion_aim := point.direction_to(pointer)
		var weapon_id: String = roster[selected[index]]
		preview.draw_line(point, point + companion_aim * 19.0, Color("#ffe1a4"), 4.0, true)
		preview.draw_circle(point, 11.0, Lineup.UNIT_COLORS[weapon_id], true, -1.0, true)
		preview.draw_circle(point, 5.0, Color("#624422"), true, -1.0, true)


func _deploy() -> void:
	if run != null and not reward_selected:
		return
	if not Lineup.can_deploy(roster, selected, _companion_budget(), _has_reduced_cost()):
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
	arena.run.slot_models = slot_models.duplicate()
	Learning.save_slots(slot_models)
	arena.run.primary_weapon = primary_weapon.get_selected_id() as RunState.PrimaryWeapon
	if run != null:
		arena.run.advance_stage()
	elif $DebugStage.visible:
		var index := debug_stage.selected
		@warning_ignore("integer_division")
		arena.run.act = index / RunState.BOSS_STAGE + 1
		arena.run.stage = index % RunState.BOSS_STAGE + 1


func _back_to_menu() -> void:
	get_tree().change_scene_to_file("res://ui/main_menu.tscn")
