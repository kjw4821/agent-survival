extends RefCounted

const PATH := "user://display_settings.cfg"


static func restore() -> void:
	var settings := ConfigFile.new()
	if settings.load(PATH) == OK:
		apply_fullscreen(settings.get_value("display", "fullscreen", false) == true)
		apply_volume(float(settings.get_value("audio", "master_percent", 100.0)))


static func apply_fullscreen(fullscreen: bool) -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(
			DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		)


static func apply_volume(percent: float) -> void:
	AudioServer.set_bus_volume_linear(0, clampf(percent / 100.0, 0.0, 1.0))


static func save(fullscreen: bool, volume_percent: float) -> Error:
	var settings := ConfigFile.new()
	settings.set_value("display", "fullscreen", fullscreen)
	settings.set_value("audio", "master_percent", volume_percent)
	return settings.save(PATH)
