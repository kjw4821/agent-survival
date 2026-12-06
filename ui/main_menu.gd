extends Control

const Progress = preload("res://combat/skill_progress.gd")
const GameSettings = preload("res://ui/game_settings.gd")


@onready var background: ColorRect = $Background


func _ready() -> void:
	GameSettings.restore()
	background.draw.connect(_draw_grid)
	background.resized.connect(background.queue_redraw)
	var skills: Button = $Center/Content/Skills
	skills.disabled = not Progress.skills_unlocked(Progress.read())
	if skills.disabled:
		skills.text = "스킬 구성 * 1회 플레이 후 해금"
		var lock := Image.new()
		lock.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" fill="none" stroke="#adc3cb" stroke-width="1.5"><path d="M5 7V5a3 3 0 0 1 6 0v2"/><rect x="3" y="7" width="10" height="7" rx="1.5"/></svg>')
		skills.icon = ImageTexture.create_from_image(lock)
		skills.tooltip_text = "1회 플레이 후 해금"
	var outline := StyleBoxFlat.new()
	outline.draw_center = false
	outline.border_color = Color("#55d9ba")
	outline.set_border_width_all(2)
	outline.set_corner_radius_all(4)
	for child in $Center/Content.get_children():
		if child is Button:
			child.add_theme_stylebox_override("focus", outline)
			child.mouse_entered.connect(func():
				if not child.disabled:
					child.grab_focus()
			)
	$Center/Content/NewGame.grab_focus()


func _draw_grid() -> void:
	var grid := Color("#19313e")
	for x in range(0, int(background.size.x), 36):
		background.draw_line(Vector2(x, 0), Vector2(x, background.size.y), grid)
	for y in range(0, int(background.size.y), 36):
		background.draw_line(Vector2(0, y), Vector2(background.size.x, y), grid)


func _start_game() -> void:
	get_tree().change_scene_to_file("res://ui/briefing.tscn")


func _quit_game() -> void:
	get_tree().quit()


func _open_skills() -> void:
	get_tree().change_scene_to_file("res://ui/skills.tscn")
