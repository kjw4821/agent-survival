extends Control

const Progress = preload("res://combat/skill_progress.gd")


func _ready() -> void:
	var skills: Button = $Center/Content/Skills
	skills.disabled = not Progress.skills_unlocked(Progress.read())
	if skills.disabled:
		skills.tooltip_text = "첫 회차 종료 후 해금"
	$Center/Content/NewGame.grab_focus()


func _start_game() -> void:
	get_tree().change_scene_to_file("res://ui/briefing.tscn")


func _quit_game() -> void:
	get_tree().quit()


func _open_skills() -> void:
	get_tree().change_scene_to_file("res://ui/skills.tscn")
