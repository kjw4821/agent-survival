extends CanvasLayer

signal leave_requested

const GameSettings = preload("res://ui/game_settings.gd")

@onready var overlay: ColorRect = $Overlay
@onready var menu: VBoxContainer = %Menu
@onready var settings: VBoxContainer = %Settings
@onready var confirmation: VBoxContainer = %Confirmation
@onready var resume: Button = %Resume
@onready var open_settings: Button = %OpenSettings
@onready var fullscreen: CheckBox = %Fullscreen
@onready var volume: HSlider = %Volume
@onready var volume_label: Label = %VolumeLabel
@onready var leave: Button = %Leave
@onready var cancel: Button = %Cancel


func _ready() -> void:
	resume.pressed.connect(_resume)
	open_settings.pressed.connect(_open_settings)
	fullscreen.toggled.connect(GameSettings.apply_fullscreen)
	volume.value_changed.connect(_change_volume)
	%Back.pressed.connect(_close_settings)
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
		_close_settings()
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
	fullscreen.set_pressed_no_signal(DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN)
	volume.set_value_no_signal(AudioServer.get_bus_volume_linear(0) * 100.0)
	_update_volume_label(volume.value)
	menu.hide()
	settings.show()
	fullscreen.grab_focus()


func _close_settings() -> void:
	var error := GameSettings.save(fullscreen.button_pressed, volume.value)
	if error != OK:
		push_warning("Could not save game settings: %s" % error_string(error))
	settings.hide()
	menu.show()
	open_settings.grab_focus()


func _change_volume(percent: float) -> void:
	GameSettings.apply_volume(percent)
	_update_volume_label(percent)


func _update_volume_label(percent: float) -> void:
	volume_label.text = "사운드  %d%%" % roundi(percent)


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
