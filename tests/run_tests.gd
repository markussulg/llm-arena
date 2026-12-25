extends SceneTree
## Run from the project folder, after opening the project in the editor once:
##   godot --headless --fixed-fps 60 --path . --script res://tests/run_tests.gd

const STEP := 1.0 / 60.0

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_test_state_machine()
	_test_suggestions()
	_test_fleeing_beats_the_model()
	_test_memory()
	_test_eval_matches_the_game()
	await _test_every_intent_moves_the_body()
	await _test_flank_goes_around_the_player()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAILED: " + what)


func _senses() -> EnemySenses:
	var senses := EnemySenses.new()
	senses.distance = 400.0
	senses.sees_player = true
	senses.cover_nearby = true
	return senses


func _run(brain: EnemyBrain, senses: EnemySenses, seconds: float) -> void:
	for i in roundi(seconds / STEP):
		brain.update(STEP, senses)


func _test_state_machine() -> void:
	var brain := EnemyBrain.new()
	var senses := _senses()
	_run(brain, senses, EnemyBrain.CHASE_PATIENCE - 0.1)
	_check(brain.intent == Intent.CHASE, "chases by default")

	senses.player_aims_at_me = true
	_run(brain, senses, 0.1)
	_check(brain.intent == Intent.FLANK_LEFT, "flanks when aimed at")
	_run(brain, senses, EnemyBrain.FLANK_TIME + 0.1)
	_check(brain.intent == Intent.CHASE, "a flank ends")
	_run(brain, senses, EnemyBrain.FLANK_COOLDOWN + 0.1)
	_check(brain.intent == Intent.FLANK_RIGHT, "the next flank uses the other side")

	senses.health_ratio = 0.2
	_run(brain, senses, STEP)
	_check(brain.intent == Intent.RETREAT, "low health interrupts a flank")
	senses.health_ratio = 0.6
	_run(brain, senses, 0.7)
	_check(brain.intent == Intent.CHASE, "returns once recovered")

	brain = EnemyBrain.new()
	senses = _senses()
	senses.sees_player = false
	_run(brain, senses, 1.0)
	_check(brain.intent == Intent.AMBUSH, "ambushes after losing sight")
	_run(brain, senses, EnemyBrain.AMBUSH_TIME)
	_check(brain.intent == Intent.CHASE, "an ambush times out")

	brain = EnemyBrain.new()
	senses = _senses()
	senses.just_hit_player = true
	brain.update(STEP, senses)
	senses.just_hit_player = false
	_check(brain.intent == Intent.TAUNT_ONLY, "taunts after a hit")
	_run(brain, senses, EnemyBrain.TAUNT_TIME + 0.1)
	_check(brain.intent == Intent.CHASE, "a taunt ends")


func _test_suggestions() -> void:
	var brain := EnemyBrain.new()
	var senses := _senses()
	for bad: String in ["", "CHASE", "fly", "chase "]:
		_check(brain.suggest(bad, senses, "test") != "", "refuses '%s'" % bad)
	_check(brain.suggest("retreat", senses, "test") != "", "refuses retreat at full health")
	senses.sees_player = false
	_check(brain.suggest("flank_left", senses, "test") != "", "refuses a flank without sight")
	senses.cover_nearby = false
	_check(brain.suggest("ambush", senses, "test") != "", "refuses an ambush without cover")
	_check(brain.intent == Intent.CHASE and brain.suggestion_left == 0.0,
			"refusals leave the state machine alone")

	senses = _senses()
	_check(brain.suggest("flank_right", senses, "test") == "", "accepts a legal flank")
	_run(brain, senses, 1.0)
	_check(brain.intent == Intent.FLANK_RIGHT, "a suggestion runs")
	senses.sees_player = false
	brain.update(STEP, senses)
	_check(brain.intent == Intent.FLANK_RIGHT, "a flank may pass behind cover")
	_check(brain.suggest("flank_left", senses, "test") != "", "refuses to switch sides halfway")
	_run(brain, senses, EnemyBrain.FLANK_TIME)
	_check(brain.intent != Intent.FLANK_RIGHT, "a suggested flank ends")

	brain = EnemyBrain.new()
	senses = _senses()
	_run(brain, senses, 0.1)
	senses.sees_player = false
	_run(brain, senses, 0.35)
	_check(brain.suggest("flank_left", senses, "test") == "", "a flank survives a short loss of sight")
	brain = EnemyBrain.new()
	_run(brain, _senses(), 0.1)
	_check(not "flank_left" in brain.allowed_intents(senses), "but it is not offered out of sight")

	brain = EnemyBrain.new()
	senses = _senses()
	_check(brain.suggest("ambush", senses, "test") == "", "accepts an ambush")
	senses.cover_nearby = false
	brain.update(STEP, senses)
	_check(brain.intent == Intent.CHASE, "a suggestion that became illegal is dropped")

	senses = _senses()
	_check(brain.suggest("taunt_only", senses, "test") == "", "accepts a taunt")
	_check(brain.suggest("taunt_only", senses, "test") != "", "refuses to stretch a taunt")
	_run(brain, senses, EnemyBrain.TAUNT_TIME + 0.1)
	_check(brain.intent == Intent.CHASE, "falls back when a suggestion runs out")
	_check(brain.suggest("taunt_only", senses, "test") != "", "refuses a taunt on cooldown")


## A model that wants to chase every 1.5 seconds must not stop a badly hurt enemy from fleeing.
func _test_fleeing_beats_the_model() -> void:
	var brain := EnemyBrain.new()
	var senses := _senses()
	brain.suggest("chase", senses, "model")
	_run(brain, senses, 0.5)
	senses.health_ratio = 0.3
	brain.update(STEP, senses)
	_check(brain.intent == Intent.RETREAT, "low health interrupts the model")
	_check(brain.allowed_intents(senses) == ["retreat"], "only retreat is offered while fleeing")
	for i in 3:
		_check(brain.suggest("chase", senses, "model") != "", "the model cannot end the flight")
		_check(brain.suggest("retreat", senses, "model") == "", "the model may agree to flee")
		_run(brain, senses, 1.5)
		_check(brain.intent == Intent.RETREAT, "still fleeing")
	senses.health_ratio = 0.6
	brain.update(STEP, senses)
	_check(brain.intent == Intent.CHASE, "comes back once recovered")

	brain = EnemyBrain.new()
	senses.health_ratio = 0.1
	_run(brain, senses, EnemyBrain.RETREAT_MAX_TIME + 0.1)
	_check(brain.intent != Intent.RETREAT, "does not flee forever")
	_check("chase" in brain.allowed_intents(senses), "the model gets its choice back")


func _test_memory() -> void:
	var memory := EnemyMemory.new()
	_check(memory.describe().is_empty(), "nothing to tell at the start")
	_check(not memory.is_repeat("You'll never catch me!"), "the first taunt is new")
	memory.add("chase", "You'll never catch me!")
	for same: String in ["You'll never catch me!", "youll never catch me", "You'll never catch me, coward!"]:
		_check(memory.is_repeat(same), "'%s' is a repeat" % same)
	for new: String in ["Shadows are my ally!", "Is that all you can do?"]:
		_check(not memory.is_repeat(new), "'%s' is new" % new)
	_check('- chase: "You\'ll never catch me!"' in memory.describe(), "the model sees its last action")
	for i in EnemyMemory.REMEMBERED:
		memory.add("chase", "Line number %d" % i)
	_check(not memory.is_repeat("You'll never catch me!"), "old taunts may come back")


## eval/run_eval.py builds the requests in Python. If the game's prompt changes, the score would
## silently be about a different game, so every situation is built here again and compared.
func _test_eval_matches_the_game() -> void:
	for prompt: String in ["v1", "v2"]:
		_check(EnemyModel.read_prompt("res://prompts/%s.txt" % prompt).begins_with("You are the enemy"), "reads prompt " + prompt)
	var situations: Array = JSON.parse_string(FileAccess.get_file_as_string("res://eval/situations.json"))
	var samples: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://eval/samples.json"))
	_check(situations.size() == samples.size(), "eval/samples.json is up to date (run eval/run_eval.py)")
	for situation: Dictionary in situations:
		var state: Dictionary = situation.state
		var senses := EnemySenses.new()
		senses.health_ratio = state.health
		senses.player_health_ratio = state.player_health
		senses.distance = state.distance
		senses.sees_player = state.sees_player
		senses.player_aims_at_me = state.player_aims_at_me
		senses.since_hit = INF if state.since_hit == null else state.since_hit
		senses.cover_nearby = "ambush" in situation.offered
		var memory := EnemyMemory.new()
		for action: Array in state.last_actions:
			memory.add(action[0], action[1])
		var offered: Array[String] = []
		offered.assign(situation.offered)
		var brain := EnemyBrain.new()
		brain.intent = Intent.from_name(state.current_intent)

		var body := EnemyModel.request_body("model", "prompt",
				EnemyModel.describe(senses, brain.intent, offered, memory), offered)
		body.format = IntentAnswer.schema(Intent.NAMES)
		# Through text and back, because JSON has only one kind of number.
		_check(JSON.parse_string(JSON.stringify(body)) == samples.get(situation.id),
				"game and eval ask the same in " + situation.id)
		var possible := brain.allowed_intents(senses)
		_check(offered.all(func(intent_name: String) -> bool: return intent_name in possible),
				"%s offers only what the game can offer (%s)" % [situation.id, possible])


## Runs the real scene. The player stands still and the enemy is given each intent in turn.
func _test_every_intent_moves_the_body() -> void:
	for intent in Intent.NAMES.size():
		var main: Node2D = load("res://scenes/main.tscn").instantiate()
		main.get_node("EnemyModel").enabled = false
		root.add_child(main)
		var player: Player = main.get_node("Player")
		var enemy: Enemy = main.get_node("Enemy")
		var arena: Arena = main.get_node("Arena")
		player.set_physics_process(false)
		player.position = Vector2(100, 360)
		player.aim_direction = Vector2.UP
		enemy.position = Vector2(400, 360)
		if intent == Intent.RETREAT:
			enemy.health = Enemy.MAX_HEALTH * 0.4
		await physics_frame
		await physics_frame
		var intent_name := Intent.to_name(intent)
		var start := enemy.position
		_check(enemy.brain.suggest(intent_name, enemy.senses, "test") == "", intent_name + " accepted")
		# Cover can be a longer walk than the other moves need.
		for i in (110 if intent == Intent.RETREAT else 55):
			await physics_frame
		var moved := enemy.position - start
		_check(enemy.brain.intent == intent, intent_name + " still running")
		_check(not arena.is_wall(enemy.position), intent_name + " stays out of walls")
		match intent:
			Intent.CHASE:
				_check(moved.x < -150.0, "chase closes in")
			# The enemy faces left here, so its own left is down the screen.
			Intent.FLANK_LEFT:
				_check(moved.y > 60.0 and moved.x < 0.0, "flank_left curves to its left")
			Intent.FLANK_RIGHT:
				_check(moved.y < -60.0 and moved.x < 0.0, "flank_right curves to its right")
			Intent.RETREAT, Intent.AMBUSH:
				_check(not arena.is_clear(enemy.position, player.position),
						intent_name + " gets out of sight")
			Intent.TAUNT_ONLY:
				_check(moved.length() < 1.0, "taunt_only stands still")
				_check(main.get_node("Hud/SpeechBubble").visible, "taunt_only shows a taunt")
		main.queue_free()
		await process_frame


## The player keeps aiming at the enemy. Both flanks must end beside or behind the place the
## enemy came from, close enough to strike.
func _test_flank_goes_around_the_player() -> void:
	for intent_name: String in ["flank_left", "flank_right"]:
		var main: Node2D = load("res://scenes/main.tscn").instantiate()
		main.get_node("EnemyModel").enabled = false
		root.add_child(main)
		var player: Player = main.get_node("Player")
		var enemy: Enemy = main.get_node("Enemy")
		player.set_physics_process(false)
		player.position = Vector2(100, 360)
		enemy.position = Vector2(400, 360)
		await physics_frame
		await physics_frame
		enemy.brain.suggest(intent_name, enemy.senses, "test")
		var bearing := player.position.direction_to(enemy.position)
		var frames := 0
		while player.health == Player.MAX_HEALTH and frames < 240:
			frames += 1
			await physics_frame
		var turned := rad_to_deg(bearing.angle_to(enemy.position - player.position))
		_check(player.health < Player.MAX_HEALTH, intent_name + " ends in a strike")
		_check(absf(turned) > 80.0, "%s goes around the player (%d degrees)" % [intent_name, turned])
		_check((turned > 0.0) == (intent_name == "flank_left"), intent_name + " keeps to its side")
		main.queue_free()
		await process_frame
