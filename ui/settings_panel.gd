extends VBoxContainer

signal closed

const GameSettings = preload("res://ui/game_settings.gd")

@onready var fullscreen: CheckBox = %Fullscreen
@onready var volume: HSlider = %Volume
@onready var volume_label: Label = %VolumeLabel


func _ready() -> void:
	fullscreen.toggled.connect(GameSettings.apply_fullscreen)
	volume.value_changed.connect(_change_volume)
	%Back.pressed.connect(close)


func open() -> void:
	fullscreen.set_pressed_no_signal(DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN)
	volume.set_value_no_signal(AudioServer.get_bus_volume_linear(0) * 100.0)
	_update_volume_label(volume.value)
	show()
	fullscreen.grab_focus()


func close() -> void:
	var error := GameSettings.save(fullscreen.button_pressed, volume.value)
	if error != OK:
		push_warning("Could not save game settings: %s" % error_string(error))
	hide()
	closed.emit()


func _change_volume(percent: float) -> void:
	GameSettings.apply_volume(percent)
	_update_volume_label(percent)


func _update_volume_label(percent: float) -> void:
	volume_label.text = "사운드  %d%%" % roundi(percent)
