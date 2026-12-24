class_name Bullet
extends Area2D

const SPEED := 640.0
const DAMAGE := 8

var direction := Vector2.RIGHT


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	position += direction * SPEED * delta


func _on_body_entered(body: Node2D) -> void:
	if body is Enemy:
		body.take_damage(DAMAGE)
	queue_free()


func _draw() -> void:
	draw_circle(Vector2.ZERO, 4.0, Color("d8f3ff"))
