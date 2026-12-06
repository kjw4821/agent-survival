extends CharacterBody2D

signal defeated
signal revived
signal manual_fire_opportunity
signal manual_shot_fired(direction: Vector2)

const Weapon = preload("res://combat/weapon.gd")
const Lineup = preload("res://combat/companion_lineup.gd")
const BODY_RADIUS := 15.0
const HIT_INTERVAL := 0.65

@export var speed := 265.0
@export var max_health := 100

@onready var weapon: Weapon = $Weapon
@onready var health := max_health

var move_bounds := Rect2(16, 66, 928, 481)
var aim := Vector2.RIGHT
var body_color: Color = Lineup.UNIT_COLORS["machine_gun"]
var hit_cooldown := 0.0
var incoming_damage_multiplier := 1.0
var revival_available := false
var suppress_fire_until_release := false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("reload"):
		weapon.start_reload()


func _physics_process(delta: float) -> void:
	hit_cooldown = maxf(0.0, hit_cooldown - delta)
	velocity = Input.get_vector("move_left", "move_right", "move_up", "move_down") * speed
	move_and_slide()
	position = position.clamp(move_bounds.position, move_bounds.end)

	var cursor_direction := get_global_mouse_position() - global_position
	if not cursor_direction.is_zero_approx():
		aim = cursor_direction.normalized()
	manual_fire_opportunity.emit()
	var firing := Input.is_action_pressed("fire")
	if not firing:
		suppress_fire_until_release = false
	if firing and not suppress_fire_until_release and weapon.try_fire(aim):
		manual_shot_fired.emit(aim)
	queue_redraw()


func take_damage(amount: int) -> void:
	if health <= 0 or hit_cooldown > 0.0:
		return
	health = maxi(0, health - roundi(amount * incoming_damage_multiplier))
	SoundEffects.play("player_hit")
	hit_cooldown = HIT_INTERVAL
	if health > 0:
		return
	if revival_available:
		revival_available = false
		health = mini(20, max_health)
		revived.emit()
	else:
		defeated.emit()


func _draw() -> void:
	var color := body_color if hit_cooldown <= 0.0 else body_color.lerp(Color.WHITE, 0.55)
	draw_line(Vector2.ZERO, aim * 25.0, Color("#d8fff9"), 7.0, true)
	draw_circle(Vector2.ZERO, BODY_RADIUS, color, true, -1.0, true)
	draw_circle(Vector2.ZERO, BODY_RADIUS - 1.0, Color.WHITE, false, 2.0, true)
	draw_circle(Vector2.ZERO, 6.0, Color("#284a59"), true, -1.0, true)
