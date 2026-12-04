extends Resource

@export var damage := 3
@export var shot_interval := 0.12
@export_range(1, 100, 1) var magazine_size := 30
@export_range(0.01, 10.0, 0.01) var reload_duration := 1.5
@export var range_px := 0.0
@export_range(1, 3, 1) var max_hits := 1
@export_range(0.0, 45.0) var spread_degrees := 0.0
