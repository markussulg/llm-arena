class_name SpeechBubble
extends Control
## A rounded box with a tail that points down at whoever is speaking.
## The words are a child label, because a node's own _draw() would cover its text.

const PADDING := Vector2(12.0, 6.0)
const TAIL := 9.0
const COLOR := Color("f4f6fb")
const SCREEN_MARGIN := 6.0

var _tip := Vector2.ZERO

@onready var label: Label = $Label


func say(words: String) -> void:
	label.text = words
	label.reset_size()
	size = label.size


## Keeps the box on screen, while the tail stays on the speaker.
func point_at(tip: Vector2) -> void:
	_tip = tip
	var margin := PADDING + Vector2(SCREEN_MARGIN, SCREEN_MARGIN)
	var limit := get_viewport_rect().size - size - margin
	position = (tip - Vector2(size.x / 2.0, size.y + PADDING.y + TAIL)).clamp(margin, limit)
	queue_redraw()


func _draw() -> void:
	var box := Rect2(-PADDING, size + PADDING * 2.0)
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR
	style.set_corner_radius_all(10)
	draw_style_box(style, box)
	var tip := _tip - position
	if tip.y > box.end.y:
		var x := clampf(tip.x, box.position.x + 18.0, box.end.x - 18.0)
		draw_colored_polygon(PackedVector2Array([
			Vector2(x - TAIL, box.end.y - 1.0), Vector2(x + TAIL, box.end.y - 1.0), tip,
		]), COLOR)
