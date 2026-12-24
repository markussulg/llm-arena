class_name Player
extends CharacterBody2D
## WASD or arrows to move, mouse to aim, left mouse or Space to fire.

signal died

const RADIUS := 14.0
const SPEED := 230.0
const MAX_HEALTH := 100
const FIRE_INTERVAL := 0.28
const COLOR := Color("5cc8ff")
const BULLET := preload("res://scenes/bullet.tscn")

var health := MAX_HEALTH
var aim_direction := Vector2.RIGHT

var _fire_cooldown := 0.0
var _hurt_flash := 0.0


func _physics_process(delta: float) -> void:
	velocity = Input.get_vector("move_left", "move_right", "move_up", "move_down") * SPEED
	move_and_slide()
	var to_mouse := get_global_mouse_position() - global_position
	if to_mouse.length() > 1.0:
		aim_direction = to_mouse.normalized()
	_fire_cooldown -= delta
	if Input.is_action_pressed("fire") and _fire_cooldown <= 0.0:
		_fire_cooldown = FIRE_INTERVAL
		fire()


func _process(delta: float) -> void:
	_hurt_flash = maxf(0.0, _hurt_flash - delta)
	queue_redraw()


func fire() -> void:
	var bullet: Bullet = BULLET.instantiate()
	bullet.direction = aim_direction
	bullet.position = position + aim_direction * RADIUS
	add_sibling(bullet)


func take_damage(amount: int) -> void:
	if health <= 0:
		return
	health = maxi(0, health - amount)
	_hurt_flash = 0.15
	if health == 0:
		died.emit()


func _draw() -> void:
	draw_line(aim_direction * RADIUS, aim_direction * (RADIUS + 12.0), COLOR.lightened(0.4), 5.0)
	draw_circle(Vector2.ZERO, RADIUS, Color.WHITE if _hurt_flash > 0.0 else COLOR)
