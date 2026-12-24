class_name Enemy
extends CharacterBody2D
## The enemy's body. Each physics frame it gathers senses, asks the brain for an intent,
## and turns that intent into movement. Striking in melee range is a reflex, not an intent.

signal died
signal taunted(text: String)

const RADIUS := 14.0
## Slightly under RADIUS, so standing against a wall does not count as blocked.
const PATH_RADIUS := 13.0
const MAX_HEALTH := 200.0
const COLOR := Color("ff5d5d")

const CHASE_SPEED := 200.0
const FLANK_SPEED := 285.0
const RETREAT_SPEED := 220.0
const POUNCE_SPEED := 320.0

## A flank circles the player at a distance until it has gone this far around, then rushes in.
const FLANK_ARC := deg_to_rad(100.0)
const FLANK_LEAD := deg_to_rad(45.0)
const FLANK_MIN_RADIUS := 130.0
const FLANK_MAX_RADIUS := 210.0
## Rush early if the way around is blocked and the circle stops making progress.
const FLANK_STALL_TIME := 0.5
const AIM_ANGLE := deg_to_rad(14.0)
const COVER_REACH := 360.0
const AMBUSH_DISTANCE := 200.0
const POUNCE_RANGE := 190.0
const RETREAT_DISTANCE := 700.0
## Health per second while retreating out of the player's sight.
const REGEN := 12.0

const STRIKE_RANGE := 48.0
## Close enough to strike without standing on top of the player.
const STOP_DISTANCE := 34.0
const STRIKE_WINDUP := 0.35
const STRIKE_COOLDOWN := 0.9
const STRIKE_DAMAGE := 15

const COVER_INTERVAL := 0.4
const PATH_INTERVAL := 0.12

const TAUNTS: Array[String] = [
	"Too slow.", "Is that all?", "You blinked.", "I expected more.", "Stay down.",
]

@export var arena: Arena
@export var player: Player

var health := MAX_HEALTH
var brain := EnemyBrain.new()
var senses := EnemySenses.new()

var _cover := Arena.NO_POINT
var _cover_timer := 0.0
var _waypoint := Vector2.ZERO
var _path_timer := 0.0
var _pouncing := false
var _flank_start := 0.0
var _flank_best := 0.0
var _flank_stall := 0.0
var _windup := 0.0
var _strike_cooldown := 0.0
var _landed_hit := false
var _facing := Vector2.LEFT
var _hurt_flash := 0.0


func _ready() -> void:
	brain.intent_changed.connect(_on_intent_changed)


func _physics_process(delta: float) -> void:
	_cover_timer -= delta
	_path_timer -= delta
	_sense(delta)
	brain.update(delta, senses)
	_act(delta)
	_update_strike(delta)


func _process(delta: float) -> void:
	_hurt_flash = maxf(0.0, _hurt_flash - delta)
	queue_redraw()


func take_damage(amount: int) -> void:
	if health <= 0.0:
		return
	health = maxf(0.0, health - amount)
	_hurt_flash = 0.08
	if health == 0.0:
		died.emit()


func _sense(delta: float) -> void:
	var to_me := position - player.position
	senses.distance = to_me.length()
	senses.sees_player = arena.is_clear(position, player.position)
	senses.player_aims_at_me = senses.sees_player \
			and absf(player.aim_direction.angle_to(to_me)) < AIM_ANGLE
	var from_player := to_me.normalized()
	senses.left_open = _has_room(from_player.orthogonal() * -1.0)
	senses.right_open = _has_room(from_player.orthogonal())
	senses.health_ratio = health / MAX_HEALTH
	senses.player_health_ratio = float(player.health) / Player.MAX_HEALTH
	senses.just_hit_player = _landed_hit
	senses.since_hit = 0.0 if _landed_hit else senses.since_hit + delta
	_landed_hit = false
	if _cover_timer <= 0.0:
		_cover_timer = COVER_INTERVAL
		var ideal := RETREAT_DISTANCE if brain.intent == Intent.RETREAT else AMBUSH_DISTANCE
		_cover = arena.find_cover(position, player.position, COVER_REACH, ideal)
	senses.cover_nearby = _cover != Arena.NO_POINT


func _act(delta: float) -> void:
	var from_player := player.position.direction_to(position)
	match brain.intent:
		Intent.CHASE:
			_move_to(player.position, CHASE_SPEED)
		# Left and right are the enemy's own, while it faces the player.
		Intent.FLANK_LEFT:
			_flank(1.0, from_player, delta)
		Intent.FLANK_RIGHT:
			_flank(-1.0, from_player, delta)
		Intent.RETREAT:
			if senses.cover_nearby:
				_move_to(_cover, RETREAT_SPEED)
			else:
				_move_to(position + from_player * 120.0, RETREAT_SPEED)
			if not senses.sees_player:
				health = minf(MAX_HEALTH, health + REGEN * delta)
		Intent.AMBUSH:
			if senses.sees_player and senses.distance < POUNCE_RANGE:
				_pouncing = true
			if _pouncing or not senses.cover_nearby:
				_move_to(player.position, POUNCE_SPEED if _pouncing else CHASE_SPEED)
			else:
				_move_to(_cover, CHASE_SPEED)
		Intent.TAUNT_ONLY:
			velocity = Vector2.ZERO
			_facing = -from_player


## Circles around the player on one side, then rushes in from there.
func _flank(side: float, from_player: Vector2, delta: float) -> void:
	if not _pouncing:
		var gone := angle_difference(_flank_start, from_player.angle()) * side
		if gone > _flank_best + deg_to_rad(3.0):
			_flank_best = gone
			_flank_stall = 0.0
		_flank_stall += delta
		_pouncing = gone >= FLANK_ARC or _flank_stall > FLANK_STALL_TIME
	if _pouncing:
		_move_to(player.position, POUNCE_SPEED)
		return
	var radius := clampf(senses.distance, FLANK_MIN_RADIUS, FLANK_MAX_RADIUS)
	_move_to(player.position + from_player.rotated(side * FLANK_LEAD) * radius, FLANK_SPEED)


## True if the spot beside the player is floor with a clear line to them.
func _has_room(direction: Vector2) -> bool:
	return arena.is_clear(player.position, player.position + direction * FLANK_MIN_RADIUS)


func _move_to(target: Vector2, speed: float) -> void:
	if _path_timer <= 0.0:
		_path_timer = PATH_INTERVAL
		_waypoint = arena.next_waypoint(position, target, PATH_RADIUS)
	var offset := _waypoint - position
	# Stand still during a windup, so the player can see the strike coming and step away.
	var touching := senses.distance < STOP_DISTANCE and brain.intent != Intent.RETREAT
	if _windup > 0.0 or touching or offset.length() < 6.0:
		velocity = Vector2.ZERO
	else:
		velocity = offset.normalized() * speed
		_facing = velocity.normalized()
	if senses.sees_player and brain.intent != Intent.RETREAT:
		_facing = position.direction_to(player.position)
	move_and_slide()


func _update_strike(delta: float) -> void:
	_strike_cooldown -= delta
	var in_range := senses.sees_player and senses.distance < STRIKE_RANGE
	if brain.intent == Intent.RETREAT or brain.intent == Intent.TAUNT_ONLY:
		_windup = 0.0
	elif _windup > 0.0:
		_windup -= delta
		if _windup <= 0.0:
			_strike_cooldown = STRIKE_COOLDOWN
			if in_range:
				player.take_damage(STRIKE_DAMAGE)
				_landed_hit = true
	elif in_range and _strike_cooldown <= 0.0:
		_windup = STRIKE_WINDUP


func _on_intent_changed(intent: int, _reason: String) -> void:
	_pouncing = false
	_path_timer = 0.0
	_cover_timer = 0.0
	_flank_start = player.position.direction_to(position).angle()
	_flank_best = 0.0
	_flank_stall = 0.0
	if intent == Intent.TAUNT_ONLY:
		taunted.emit(TAUNTS.pick_random())


func _draw() -> void:
	if _windup > 0.0:
		var progress := 1.0 - _windup / STRIKE_WINDUP
		draw_circle(Vector2.ZERO, STRIKE_RANGE, Color(COLOR, 0.12 + 0.25 * progress))
	draw_circle(Vector2.ZERO, RADIUS, Color.WHITE if _hurt_flash > 0.0 else COLOR)
	draw_circle(_facing * 7.0, 4.0, Color("2a0d12"))
