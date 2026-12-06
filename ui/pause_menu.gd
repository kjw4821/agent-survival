extends CanvasLayer

signal leave_requested

const SettingsPanel = preload("res://ui/settings_panel.gd")

@onready var overlay: ColorRect = $Overlay
@onready var menu: VBoxContainer = %Menu
@onready var settings: SettingsPanel = %Settings
@onready var confirmation: VBoxContainer = %Confirmation
@onready var resume: Button = %Resume
@onready var open_settings: Button = %OpenSettings
@onready var leave: Button = %Leave
@onready var cancel: Button = %Cancel


func _ready() -> void:
	resume.pressed.connect(_resume)
	open_settings.pressed.connect(_open_settings)
	settings.closed.connect(_return_to_menu)
	leave.pressed.connect(_confirm_leave)
	cancel.pressed.connect(_cancel_leave)
	%Confirm.pressed.connect(_leave_run)


func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or get_parent().finished:
		return
	get_viewport().set_input_as_handled()
	if confirmation.visible:
		_cancel_leave()
	elif settings.visible:
		settings.close()
	elif overlay.visible:
		_resume()
	else:
		_open()


func _open() -> void:
	get_tree().paused = true
	overlay.show()
	resume.grab_focus()


func _resume() -> void:
	get_parent().player.suppress_fire_until_release = Input.is_action_pressed("fire")
	overlay.hide()
	get_tree().paused = false


func _open_settings() -> void:
	menu.hide()
	settings.open()


func _return_to_menu() -> void:
	menu.show()
	open_settings.grab_focus()


func _confirm_leave() -> void:
	menu.hide()
	confirmation.show()
	cancel.grab_focus()


func _cancel_leave() -> void:
	confirmation.hide()
	menu.show()
	leave.grab_focus()


func _leave_run() -> void:
	overlay.hide()
	get_tree().paused = false
	leave_requested.emit()
