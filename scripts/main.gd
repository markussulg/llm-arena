extends Node2D
## Wires the round together: starts, HUD, taunts, win, lose, restart, and the test keys.

const TAUNT_SHOW_TIME := 1.6

var _taunt_left := 0.0
var _round_over := false

@onready var arena: Arena = $Arena
@onready var player: Player = $Player
@onready var enemy: Enemy = $Enemy
@onready var player_bar: ProgressBar = $Hud/PlayerBar
@onready var enemy_bar: ProgressBar = $Hud/EnemyBar
@onready var state_label: Label = $Hud/State
@onready var message: Label = $Hud/Message
@onready var taunt: Label = $Hud/Taunt


func _ready() -> void:
	player.position = arena.player_start
	enemy.position = arena.enemy_start
	player_bar.max_value = Player.MAX_HEALTH
	enemy_bar.max_value = Enemy.MAX_HEALTH
	player.died.connect(_end_round.bind("You lost"))
	enemy.died.connect(_end_round.bind("You won"))
	enemy.taunted.connect(_show_taunt)
	enemy.brain.intent_changed.connect(_on_intent_changed)


func _process(delta: float) -> void:
	player_bar.value = player.health
	enemy_bar.value = enemy.health
	state_label.text = "%s  (%s)" % [Intent.to_name(enemy.brain.intent), enemy.brain.reason]
	_taunt_left -= delta
	taunt.visible = _taunt_left > 0.0
	taunt.position = enemy.position - Vector2(taunt.size.x / 2.0, 48.0)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart"):
		get_tree().reload_current_scene()
		return
	# Test keys 1 to 6 suggest an intent the way the model will later.
	var key := event as InputEventKey
	var index := key.physical_keycode - KEY_1
	if key.pressed and not key.echo and not _round_over and index >= 0 and index < Intent.NAMES.size():
		var refusal := enemy.brain.suggest(Intent.NAMES[index], enemy.senses)
		if refusal != "":
			print("[enemy] refused %s: %s" % [Intent.NAMES[index], refusal])


func _on_intent_changed(intent: int, reason: String) -> void:
	print("[enemy] %8.2fs %s (%s)" % [Time.get_ticks_msec() / 1000.0, Intent.to_name(intent), reason])


func _show_taunt(text: String) -> void:
	taunt.text = text
	taunt.reset_size()
	_taunt_left = TAUNT_SHOW_TIME


func _end_round(text: String) -> void:
	_round_over = true
	message.text = text + "\nPress R to play again"
	message.show()
	# Deferred, because this can be called from inside a physics callback.
	for actor: Node in [player, enemy]:
		actor.set_deferred("process_mode", Node.PROCESS_MODE_DISABLED)
