extends SceneTree
## Runs the real game against a pretend Ollama that answers well, badly, late or not at all.
##   godot --headless --path . --script res://tests/test_model.gd
## Runs in real time (about 10 seconds). Do not add --fixed-fps.

const PORT := 11435

var _checks := 0
var _failures := 0
var _server := TCPServer.new()
var _peers: Array[Dictionary] = []
var _requests: Array[Dictionary] = []
var _most_open := 0
## What the pretend Ollama does with the next questions.
var _content := ""
var _code := 200
var _delay_ms := 0
var _load_delay_ms := 0


func _initialize() -> void:
	_test_parsing()
	_check(_server.listen(PORT, "127.0.0.1") == OK, "test server starts")
	await _test_game()
	await _test_no_ollama()
	await _test_slow_load_outlives_the_round()
	await _test_every_intent_from_reply_to_movement()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAILED: " + what)


func _test_parsing() -> void:
	for bad: String in ["", "hello", "[]", "{}", '{"intent":"fly","taunt":"x"}', '{"intent":"chase"}',
			'{"intent":3,"taunt":"x"}', '{"intent":"chase","taunt":null}', '{"intent":"chase","taunt":"cut o',
			'{"intent":"CHASE","taunt":"x"}', '{"intent":"chase","taunt":" "}', '{"intent":"chase","taunt":"**"}', '"chase"', "null"]:
		_check(IntentAnswer.parse(bad).has("error"), "rejects %s" % bad)
	var good := IntentAnswer.parse('{"intent":"ambush","taunt":"Come\\nhere. %s"}' % "x".repeat(200))
	_check(good.intent == "ambush" and good.taunt.begins_with("Come here."), "reads a good answer")
	var stressed := IntentAnswer.parse('{"intent":"chase","taunt":"**Ha!** You missed *me*!"}')
	_check(stressed.taunt == "Ha! You missed me!", "removes asterisks")
	_check(good.taunt == "Come here.", "cuts a long taunt after its last sentence")
	for pair: Array in [
		["Your strength was never mine to claim—let me show you how w", "Your strength was never mine to claim!"],
		["You run and run and run but my claws are always right behin", "You run and run and run but my claws are always right…"],
		["You run and run and run but my claws are right behind you!", "You run and run and run but my claws are right behind you!"],
		["No end mark, but short", "No end mark, but short"],
	]:
		var taunt: String = IntentAnswer.parse(JSON.stringify({"intent": "chase", "taunt": pair[0]})).taunt
		_check(taunt == pair[1], "finishes '%s'" % pair[0])


func _test_game() -> void:
	var main: Node2D = load("res://scenes/main.tscn").instantiate()
	var model: EnemyModel = main.get_node("EnemyModel")
	var enemy: Enemy = main.get_node("Enemy")
	model.base_url = "http://127.0.0.1:%d" % PORT
	model.ask_interval = 0.4
	model.late_after = 0.4
	_content = '{"intent":"taunt_only","taunt":"Hello there"}'
	root.add_child(main)

	await _until(func() -> bool: return "accepted" in model.status)
	_check(_requests.size() >= 2 and _requests[0].messages.is_empty(), "loads the model first")
	var question: Dictionary = _requests[1]
	_check(question.format.properties.intent.enum == ["chase", "ambush", "taunt_only"],
			"the schema offers only the intents that are legal now")
	_check(question.stream == false, "asks for one whole answer")
	_check("Allowed intents: chase, ambush, taunt_only" in question.messages[1].content, "sends the state")
	_check(enemy.brain.intent == Intent.TAUNT_ONLY, "the answer controls the enemy")
	_check(main.get_node("Hud/SpeechBubble/Label").text == "Hello there", "the bubble shows the taunt")

	_content = '{"intent":"chase","taunt":"Hello, there!"}'
	await _until(func() -> bool: return "repeated taunt" in model.status)
	_check(enemy.brain.intent == Intent.CHASE, "a repeated taunt still changes the intent")
	_check(main.get_node("Hud/SpeechBubble/Label").text == "Hello there", "but it is not shown")
	_check('- taunt_only: "Hello there"' in _requests[-1].messages[1].content,
			"the model is told its last actions")

	_content = '{"intent":"retreat","taunt":"Bye"}'
	await _until(func() -> bool: return "refused" in model.status)
	_check(enemy.brain.intent != Intent.RETREAT, "a rule-breaking answer changes nothing")
	_check(main.get_node("Hud/SpeechBubble/Label").text != "Bye", "a refused taunt is not shown")

	_content = "I think you should chase"
	await _until(func() -> bool: return "invalid" in model.status)
	_check("invalid" in model.status, "text that is not JSON is invalid")

	_content = '{"intent":"ambush","taunt":"Late"}'
	_delay_ms = 1500
	var before := _requests.size()
	await _until(func() -> bool: return _requests.size() > before)
	var worst := [0]
	var frames := [0]
	var last := [Time.get_ticks_usec()]
	var start := enemy.position
	await _until(func() -> bool:
		frames[0] += 1
		worst[0] = maxi(worst[0], Time.get_ticks_usec() - last[0])
		last[0] = Time.get_ticks_usec()
		return "late" in model.status)
	print("while waiting %d ms: %d frames, slowest %.1f ms" % [_delay_ms, frames[0], worst[0] / 1000.0])
	_check("late" in model.status, "a slow answer is late")
	_check(worst[0] < 100000 and frames[0] > 60, "the game keeps running while it waits")
	_check(enemy.position.distance_to(start) > 50.0, "the enemy keeps moving while it waits")
	_check(main.get_node("Hud/SpeechBubble/Label").text != "Late", "a late taunt is not shown")
	_check(_most_open == 1, "only one request is open at a time")

	_delay_ms = 0
	_code = 404
	await _until(func() -> bool: return model.is_down)
	_check("model 'x' not found" in model.status, "shows Ollama's own error")

	# Giving up on an answer must not wait for it. This happens on timeouts and round ends.
	_code = 200
	await _until(func() -> bool: return not model.is_down)
	_delay_ms = 3000
	before = _requests.size()
	await _until(func() -> bool: return _requests.size() > before + 1)
	var stop_began := Time.get_ticks_msec()
	model.stop("the round ended")
	_check(Time.get_ticks_msec() - stop_began < 50, "cancelling does not freeze the game")

	main.queue_free()
	await process_frame
	var lines := FileAccess.get_file_as_string(RequestLog.PATH).strip_edges().split("\n")
	for word: String in ["accepted", "cancelled", "refused", "invalid", "late", "failed"]:
		_check("," + word + "," in "\n".join(lines), "%s requests are in the log" % word)


func _test_no_ollama() -> void:
	var main: Node2D = load("res://scenes/main.tscn").instantiate()
	var model: EnemyModel = main.get_node("EnemyModel")
	model.base_url = "http://127.0.0.1:%d" % (PORT + 1)
	var start := Time.get_ticks_msec()
	root.add_child(main)
	await _until(func() -> bool: return model.is_down)
	await process_frame
	var text: String = main.get_node("Hud/ModelStatus").text
	_check("Is Ollama running?" in text, "says that Ollama is missing (%s)" % text)
	_check(Time.get_ticks_msec() - start < 4000, "says so within seconds")
	model.base_url = "http://127.0.0.1:%d" % PORT
	model._loader.want(model.model, model.base_url)
	model._loader._next_try_ms = 0
	_code = 200
	_delay_ms = 0
	_peers.clear()
	_content = '{"intent":"chase","taunt":"Back again"}'
	await _until(func() -> bool: return "accepted" in model.status)
	_check(not model.is_down, "connects by itself once Ollama is up")
	main.queue_free()
	await process_frame


## Losing and restarting while the model loads must not start the load over.
func _test_slow_load_outlives_the_round() -> void:
	_requests.clear()
	_load_delay_ms = 2000
	for round_number in 3:
		var main: Node2D = load("res://scenes/main.tscn").instantiate()
		var model: EnemyModel = main.get_node("EnemyModel")
		model.model = "slow"
		model.base_url = "http://127.0.0.1:%d" % PORT
		root.add_child(main)
		if round_number < 2:
			var finish := Time.get_ticks_msec() + 600
			await _until(func() -> bool: return Time.get_ticks_msec() > finish)
			_check(model.status.begins_with("Loading slow"), "shows the loading (%s)" % model.status)
			main.get_node("Player").take_damage(999)
			await _until(func() -> bool: return true)
		else:
			await _until(func() -> bool: return "accepted" in model.status)
			_check("accepted" in model.status, "the model answers in a later round")
		main.queue_free()
		await process_frame
	var loads := _requests.filter(func(request: Dictionary) -> bool: return request.messages.is_empty())
	_check(loads.size() == 1, "one load request for all rounds (%d)" % loads.size())
	_load_delay_ms = 0


## The model answers, and the enemy's body must do what the answer says.
func _test_every_intent_from_reply_to_movement() -> void:
	_code = 200
	_delay_ms = 0
	for intent_name in Intent.NAMES:
		_peers.clear()
		_content = JSON.stringify({"intent": intent_name, "taunt": "I pick " + intent_name})
		var main: Node2D = load("res://scenes/main.tscn").instantiate()
		var model: EnemyModel = main.get_node("EnemyModel")
		var enemy: Enemy = main.get_node("Enemy")
		var player: Player = main.get_node("Player")
		model.base_url = "http://127.0.0.1:%d" % PORT
		root.add_child(main)
		player.set_physics_process(false)
		player.position = Vector2(100, 360)
		player.aim_direction = Vector2.UP
		enemy.position = Vector2(400, 360)
		if intent_name == "retreat":
			enemy.health = Enemy.MAX_HEALTH * 0.45
		await _until(func() -> bool: return "accepted" in model.status)
		var start := enemy.position
		var state: String = main.get_node("Hud/State").text
		_check(enemy.brain.reason == "model" and Intent.to_name(enemy.brain.intent) == intent_name,
				"%s: the model is in control (%s)" % [intent_name, state])
		_check(main.get_node("Hud/SpeechBubble/Label").text == "I pick " + intent_name,
				intent_name + ": the bubble matches")
		var finish := Time.get_ticks_msec() + 700
		await _until(func() -> bool: return Time.get_ticks_msec() > finish)
		var moved := enemy.position - start
		match intent_name:
			"chase":
				_check(moved.x < -90.0, "chase closes in")
			"flank_left":
				_check(moved.x < 0.0 and moved.y > 30.0, "flank_left curves to its left")
			"flank_right":
				_check(moved.x < 0.0 and moved.y < -10.0, "flank_right curves to its right")
			"taunt_only":
				_check(moved.length() < 1.0, "taunt_only stands still")
			_:
				_check(moved.length() > 60.0, intent_name + " heads for cover")
		if intent_name == "chase":
			model.stop("test")
			await _until(func() -> bool: return enemy.brain.suggestion_left <= 0.0)
			_check(enemy.brain.reason != "model", "without new answers the state machine takes over")
		main.queue_free()
		await process_frame


func _until(done: Callable) -> void:
	var give_up := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < give_up:
		await process_frame
		_serve()
		if done.call():
			return


func _serve() -> void:
	while _server.is_connection_available():
		_peers.append({"tcp": _server.take_connection(), "data": "", "answer_at": -1})
	_most_open = maxi(_most_open, _peers.size())
	for peer in _peers.duplicate():
		var tcp: StreamPeerTCP = peer.tcp
		tcp.poll()
		if peer.answer_at < 0:
			if tcp.get_available_bytes() > 0:
				peer.data += tcp.get_utf8_string(tcp.get_available_bytes())
			var json := JSON.new()
			if "\r\n\r\n" in peer.data and json.parse(peer.data.split("\r\n\r\n", true, 1)[1]) == OK:
				_requests.append(json.data)
				var is_load: bool = json.data.messages.is_empty()
				peer.answer_at = Time.get_ticks_msec() + (_load_delay_ms if is_load else _delay_ms)
		elif Time.get_ticks_msec() >= peer.answer_at:
			var body := JSON.stringify({"message": {"role": "assistant", "content": _content}, "eval_duration": 5e6})
			if _code != 200:
				body = JSON.stringify({"error": "model 'x' not found"})
			tcp.put_data(("HTTP/1.1 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s"
					% [_code, body.to_utf8_buffer().size(), body]).to_utf8_buffer())
			tcp.disconnect_from_host()
			_peers.erase(peer)
