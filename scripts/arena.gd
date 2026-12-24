class_name Arena
extends Node2D
## Builds walls from the text map below and answers questions about space:
## what is a wall, what can be seen, and how to get somewhere.

## '#' wall, '.' floor, 'P' player start, 'E' enemy start. Edit freely, keep it 32 x 18.
const MAP: Array[String] = [
	"################################",
	"#..............................#",
	"#..............................#",
	"#.....##...............##......#",
	"#.....##.......##......##......#",
	"#..............##..............#",
	"#..............##..............#",
	"#....###................###....#",
	"#.P........##......##........E.#",
	"#..........##......##..........#",
	"#....###................###....#",
	"#..............##..............#",
	"#..............##..............#",
	"#.....##.......##......##......#",
	"#.....##...............##......#",
	"#..............................#",
	"#..............................#",
	"################################",
]
const CELL := 40.0
const NO_POINT := Vector2.INF

const FLOOR_COLOR := Color("171b26")
const GRID_COLOR := Color("1e2433")
const WALL_COLOR := Color("3a4460")
const WALL_TOP_COLOR := Color("4d5a7d")

var player_start := Vector2.ZERO
var enemy_start := Vector2.ZERO

var _size := Vector2i(MAP[0].length(), MAP.size())
var _astar := AStarGrid2D.new()


func _ready() -> void:
	_astar.region = Rect2i(Vector2i.ZERO, _size)
	_astar.cell_size = Vector2(CELL, CELL)
	_astar.offset = Vector2(CELL, CELL) / 2.0
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.update()
	for y in _size.y:
		for x in _size.x:
			var cell := Vector2i(x, y)
			match MAP[y][x]:
				"#": _astar.set_point_solid(cell)
				"P": player_start = cell_center(cell)
				"E": enemy_start = cell_center(cell)
	_build_wall_bodies()


func cell_of(point: Vector2) -> Vector2i:
	return Vector2i((point / CELL).floor())


func cell_center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * CELL


## Anything outside the map counts as wall.
func is_wall(point: Vector2) -> bool:
	return _is_wall_cell(cell_of(point))


## True if a body of this radius can go straight from a to b. Radius 0 is line of sight.
func is_clear(a: Vector2, b: Vector2, radius := 0.0) -> bool:
	var steps := maxi(1, ceili(a.distance_to(b) / 10.0))
	var side := a.direction_to(b).orthogonal() * radius
	for i in steps + 1:
		var point := a.lerp(b, float(i) / steps)
		if is_wall(point):
			return false
		if radius > 0.0 and (is_wall(point + side) or is_wall(point - side)):
			return false
	return true


## The point to walk toward now in order to reach `to` around the walls.
func next_waypoint(from: Vector2, to: Vector2, radius: float) -> Vector2:
	var goal := nearest_floor(to)
	if is_clear(from, goal, radius):
		return goal
	var path := _astar.get_point_path(cell_of(from), cell_of(goal))
	for i in range(path.size() - 1, 0, -1):
		if is_clear(from, path[i], radius):
			return path[i]
	return path[1] if path.size() > 1 else goal


## Returns the point itself when it is on floor, otherwise the closest floor cell's center.
func nearest_floor(point: Vector2) -> Vector2:
	if not is_wall(point):
		return point
	var best := NO_POINT
	for y in _size.y:
		for x in _size.x:
			var center := cell_center(Vector2i(x, y))
			if not is_wall(center) and center.distance_squared_to(point) < best.distance_squared_to(point):
				best = center
	return best


## Best floor cell within `reach` of `from` that `viewer` cannot see, or NO_POINT.
## It prefers spots close to `from` whose distance to the viewer is close to `ideal_distance`.
func find_cover(from: Vector2, viewer: Vector2, reach: float, ideal_distance: float) -> Vector2:
	var best := NO_POINT
	var best_score := INF
	var center_cell := cell_of(from)
	var span := ceili(reach / CELL)
	for y in range(center_cell.y - span, center_cell.y + span + 1):
		for x in range(center_cell.x - span, center_cell.x + span + 1):
			var cell := Vector2i(x, y)
			var point := cell_center(cell)
			if _is_wall_cell(cell) or from.distance_to(point) > reach:
				continue
			var score := from.distance_to(point) + absf(viewer.distance_to(point) - ideal_distance)
			# The sight check is the slow part, so only do it for a possible winner.
			if score < best_score and not is_clear(viewer, point):
				best_score = score
				best = point
	return best


func _is_wall_cell(cell: Vector2i) -> bool:
	return not _astar.is_in_boundsv(cell) or _astar.is_point_solid(cell)


## One rectangle per block of wall cells, so bodies do not catch on seams between cells.
func _build_wall_bodies() -> void:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var used := {}
	for y in _size.y:
		for x in _size.x:
			if used.has(Vector2i(x, y)) or not _is_wall_cell(Vector2i(x, y)):
				continue
			var width := 1
			while _is_free_wall(Vector2i(x + width, y), used):
				width += 1
			var height := 1
			while range(width).all(func(i: int) -> bool:
					return _is_free_wall(Vector2i(x + i, y + height), used)):
				height += 1
			for dy in height:
				for dx in width:
					used[Vector2i(x + dx, y + dy)] = true
			var shape := RectangleShape2D.new()
			shape.size = Vector2(width, height) * CELL
			var collider := CollisionShape2D.new()
			collider.shape = shape
			collider.position = Vector2(x, y) * CELL + shape.size / 2.0
			body.add_child(collider)


func _is_free_wall(cell: Vector2i, used: Dictionary) -> bool:
	return _astar.is_in_boundsv(cell) and _astar.is_point_solid(cell) and not used.has(cell)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(_size) * CELL), FLOOR_COLOR)
	for x in _size.x:
		draw_line(Vector2(x, 0) * CELL, Vector2(x, _size.y) * CELL, GRID_COLOR)
	for y in _size.y:
		draw_line(Vector2(0, y) * CELL, Vector2(_size.x, y) * CELL, GRID_COLOR)
	for y in _size.y:
		for x in _size.x:
			var cell := Vector2i(x, y)
			if not _is_wall_cell(cell):
				continue
			draw_rect(Rect2(Vector2(cell) * CELL, Vector2(CELL, CELL)), WALL_COLOR)
			if not _is_wall_cell(cell + Vector2i.UP):
				draw_rect(Rect2(Vector2(cell) * CELL, Vector2(CELL, 5)), WALL_TOP_COLOR)
