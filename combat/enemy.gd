extends CharacterBody2D

signal defeated

const PlayerBody = preload("res://combat/player.gd")

enum Kind { RUNNER, HEAVY, CHARGER, GUARD, BOSS, SPLITTER, BOSS_FRAGMENT }
enum Phase { APPROACH, WARN, DASH, RECOVER }

const BOSS_FRAGMENT_MAX_HEALTH := 250

const DASH_TRIGGER := 180.0
const DASH_SPEED := 420.0
const DASH_TIME := 0.45
const GUARD_SPEED := 100.0
const GUARD_DEFENSE_SPEED := 65.0
const GUARD_DEFENSE_TIME := 4.0
const GUARD_DAMAGE_REDUCTION := 2.0
const HIT_FLASH_DURATION := 0.08
const BOSS_BODY_COLORS := [Color("#d45a24"), Color("#165e59"), Color("#648a24")]
const BOSS_RIM_COLORS := [Color("#ffd166"), Color("#73e8c1"), Color("#d6ff68")]

var kind := Kind.RUNNER
var phase := Phase.APPROACH
var remaining := 0.0
var heading := Vector2.RIGHT
var hit := false
var defense_remaining := 0.0
var hit_flash_remaining := 0.0
var target: PlayerBody
var speed := 108.0
var radius := 12.0
var health := 20.0
var max_health := 20.0
var contact_damage := 10
var color := Color("#ff8779")
var rim_color := Color("#524665")
var boss_mark_count := 0


func style_boss(act: int, mark_count: int) -> void:
	color = BOSS_BODY_COLORS[act - 1]
	rim_color = BOSS_RIM_COLORS[act - 1]
	boss_mark_count = mark_count
	queue_redraw()


func configure(enemy_kind: Kind, player: PlayerBody) -> void:
	target = player
	kind = enemy_kind
	if kind == Kind.HEAVY:
		speed = 65.0
		radius = 20.0
		health = 60.0
		contact_damage = 20
		color = Color("#bd9cf5")
	elif kind == Kind.CHARGER:
		speed = 90.0
		radius = 14.0
		health = 15.0
		contact_damage = 15
		color = Color("#ffba54")
	elif kind == Kind.GUARD:
		speed = GUARD_SPEED
		radius = 24.0
		health = 60.0
		contact_damage = 10
		color = Color("#368e83")
	elif kind == Kind.SPLITTER:
		speed = 90.0
		radius = 17.5
		health = 30.0
		color = Color("#b6d957")
	elif kind == Kind.BOSS:
		speed = 80.0
		radius = 32.0
		health = 300.0
		contact_damage = 25
		color = Color("#e05f68")
	elif kind == Kind.BOSS_FRAGMENT:
		radius = 16.0
		health = float(BOSS_FRAGMENT_MAX_HEALTH)
		color = Color("#b6d957")
		rim_color = BOSS_RIM_COLORS[2]
		boss_mark_count = 1
	max_health = health
	var shape := CircleShape2D.new()
	shape.radius = radius
	$CollisionShape2D.shape = shape


func _physics_process(delta: float) -> void:
	if hit_flash_remaining > 0.0:
		hit_flash_remaining = maxf(0.0, hit_flash_remaining - delta)
		queue_redraw()
	if defense_remaining > 0.0:
		defense_remaining = maxf(0.0, defense_remaining - delta)
		if is_zero_approx(defense_remaining):
			defense_remaining = 0.0
			speed = GUARD_SPEED
			queue_redraw()
	var offset := target.global_position - global_position
	var reach := radius + PlayerBody.BODY_RADIUS
	var distance := offset.length()
	if kind == Kind.CHARGER:
		if phase != Phase.APPROACH:
			_update_charge(delta, reach)
			return
		if distance <= DASH_TRIGGER and not get_tree().has_group("active_chargers"):
			add_to_group("active_chargers")
			heading = offset.normalized() if distance > 0.0 else Vector2.RIGHT
			phase = Phase.WARN
			SoundEffects.play("charge_warning", false, 450)
			remaining = 0.6
			queue_redraw()
			return
	if distance > reach:
		global_position += offset.normalized() * minf(distance - reach, speed * delta)
	if kind != Kind.CHARGER and distance <= reach + 0.5:
		target.take_damage(contact_damage)


func _update_charge(delta: float, reach: float) -> void:
	var step := minf(remaining, delta)
	if phase == Phase.DASH:
		var start := global_position
		global_position += heading * DASH_SPEED * step
		var along := clampf((target.global_position - start).dot(heading), 0.0, DASH_SPEED * step)
		if not hit and (start + heading * along).distance_to(target.global_position) <= reach:
			hit = true
			target.take_damage(contact_damage)
	remaining -= step
	if remaining > 0.0:
		return
	match phase:
		Phase.WARN:
			phase = Phase.DASH
			remaining = DASH_TIME
			hit = false
		Phase.DASH:
			remove_from_group("active_chargers")
			phase = Phase.RECOVER
			remaining = 0.8
		Phase.RECOVER:
			phase = Phase.APPROACH
	queue_redraw()


func take_damage(amount: float) -> void:
	if health <= 0.000001:
		return
	if defense_remaining > 0.0:
		amount = maxf(1.0, amount - GUARD_DAMAGE_REDUCTION)
	health -= amount
	if amount > 0.0:
		SoundEffects.play("enemy_hit", false, 65)
	if health <= 0.000001:
		defeated.emit()
		queue_free()
		return
	if kind == Kind.GUARD:
		defense_remaining = GUARD_DEFENSE_TIME
		speed = GUARD_DEFENSE_SPEED
		queue_redraw()
	if amount > 0.0:
		hit_flash_remaining = HIT_FLASH_DURATION
		queue_redraw()


func _draw() -> void:
	if phase == Phase.WARN:
		draw_line(Vector2.ZERO, heading * DASH_SPEED * DASH_TIME, Color(1.0, 0.6, 0.22, 0.45), radius * 2.0)
	var body_color := color.lerp(Color.WHITE, hit_flash_remaining / HIT_FLASH_DURATION)
	draw_circle(Vector2.ZERO, radius, body_color, true, -1.0, true)
	var rim_width := 3.0 if kind == Kind.BOSS else 2.0
	draw_arc(Vector2.ZERO, radius - 4.0, 0.0, TAU, 48, rim_color, rim_width, true)
	if boss_mark_count == 1:
		draw_circle(Vector2.ZERO, 3.5, Color("#465925"), true, -1.0, true)
	elif boss_mark_count > 1:
		for index in range(boss_mark_count):
			var angle := TAU * (index + 0.5) / boss_mark_count
			draw_circle(Vector2.from_angle(angle) * 11.0, 3.5, rim_color, true, -1.0, true)
	if kind == Kind.SPLITTER:
		for index in range(3):
			var point := Vector2.UP.rotated(index * TAU / 3) * 6.5
			draw_circle(point, 2.5, Color("#465925"), true, -1.0, true)
	if defense_remaining > 0.0:
		draw_arc(Vector2.ZERO, radius - 4.0, 0.0, TAU, 48, Color("#a5f3ce"), 3.0, true)
