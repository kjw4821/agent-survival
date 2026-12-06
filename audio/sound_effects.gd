extends Node

const CLIPS := {
	"charge_warning": "res://audio/sfx/charge_warning.wav",
	"clear": "res://audio/sfx/clear.wav",
	"defeat": "res://audio/sfx/defeat.wav",
	"enemy_hit": "res://audio/sfx/enemy_hit.wav",
	"level_up": "res://audio/sfx/level_up.wav",
	"machine_gun": "res://audio/sfx/machine_gun.wav",
	"pistol": "res://audio/sfx/pistol.wav",
	"player_hit": "res://audio/sfx/player_hit.wav",
	"reload_done": "res://audio/sfx/reload_done.wav",
	"reload_start": "res://audio/sfx/reload_start.wav",
	"reward": "res://audio/sfx/reward.wav",
	"shotgun": "res://audio/sfx/shotgun.wav",
	"sniper": "res://audio/sfx/sniper.wav",
}

var _players: Dictionary[String, AudioStreamPlayer] = {}
var _last_played: Dictionary[String, int] = {}


func _ready() -> void:
	for clip: String in CLIPS:
		var stream := load(CLIPS[clip]) as AudioStream
		if stream == null:
			continue
		_add_player(clip, stream, -9.0)
		if clip in ["pistol", "machine_gun", "shotgun", "sniper", "reload_start", "reload_done"]:
			_add_player("ally/" + clip, stream, -17.0)


func play(clip: String, ally := false, min_interval_ms := 0) -> void:
	var key := "ally/" + clip if ally else clip
	var group := key
	if ally and not clip.begins_with("reload_"):
		group = "ally_shots"
	var interval := maxi(min_interval_ms, 95) if ally else min_interval_ms
	var now := Time.get_ticks_msec()
	if now - _last_played.get(group, -interval) < interval:
		return
	var player := _players.get(key) as AudioStreamPlayer
	if player != null:
		_last_played[group] = now
		player.play()


func _add_player(key: String, stream: AudioStream, volume: float) -> void:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume
	add_child(player)
	_players[key] = player
