extends Node

enum Track { MAIN_MENU, BRIEFING, SKILLS, REST, COMBAT, BOSS, VICTORY, DEFEAT }

const TRACKS := {
	Track.MAIN_MENU: "res://audio/bgm/main_menu.wav",
	Track.BRIEFING: "res://audio/bgm/briefing.wav",
	Track.SKILLS: "res://audio/bgm/skills.wav",
	Track.REST: "res://audio/bgm/rest.wav",
	Track.COMBAT: "res://audio/bgm/combat.wav",
	Track.BOSS: "res://audio/bgm/boss.wav",
	Track.VICTORY: "res://audio/bgm/victory.wav",
	Track.DEFEAT: "res://audio/bgm/defeat.wav",
}

var _player := AudioStreamPlayer.new()


func _ready() -> void:
	_player.volume_db = -15.0
	add_child(_player)


func play_track(track: Track) -> void:
	var path: String = TRACKS[track]
	if _player.playing and _player.stream.resource_path == path:
		return
	var stream := load(path) as AudioStreamWAV
	if stream == null:
		stop()
		return
	if track != Track.VICTORY and track != Track.DEFEAT:
		stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_player.stream = stream
	_player.play()


func stop() -> void:
	_player.stop()
