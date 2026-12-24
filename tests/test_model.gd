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


func _initialize() -> void:
	_test_parsing()
	await _test_game()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAILED: " + what)


func _test_parsing() -> void:
	for bad: String in ["", "hello", "[]", "{}", '{"intent":"fly","taunt":"x"}', '{"intent":"chase"}',
			'{"intent":3,"taunt":"x"}', '{"intent":"chase","taunt":null}', '{"intent":"chase","taunt":"cut o']:
		_check(EnemyModel.parse_answer(bad).has("error"), "rejects %s" % bad)
	var good := EnemyModel.parse_answer('{"intent":"ambush","taunt":"Come\\nhere. %s"}' % "x".repeat(200))
	_check(good.intent == "ambush" and good.taunt.begins_with("Come here."), "reads a good answer")
	_check(good.taunt.length() == EnemyModel.MAX_TAUNT_LENGTH, "cuts a long taunt")


func _test_game() -> void:
	_check(_server.listen(PORT, "127.0.0.1") == OK, "test server starts")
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
	_check(question.format.properties.intent.enum == Array(Intent.NAMES), "sends the schema")
	_check(question.stream == false, "asks for one whole answer")
	_check("Allowed intents: chase" in question.messages[1].content, "sends the state")
	_check(enemy.brain.intent == Intent.TAUNT_ONLY, "the answer controls the enemy")
	_check(main.get_node("Hud/SpeechBubble/Label").text == "Hello there", "the bubble shows the taunt")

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
	await _until(func() -> bool: return "failed" in model.status)
	_check("model 'x' not found" in model.status, "shows Ollama's own error")

	# Giving up on an answer must not wait for it. This happens on timeouts, at the end of a
	# round and on restart.
	_code = 200
	_delay_ms = 3000
	model.stop()
	model.set_process(true)
	model._loaded = true
	model._next_ask_ms = 0
	before = _requests.size()
	await _until(func() -> bool: return _requests.size() > before)
	var stop_began := Time.get_ticks_msec()
	model.stop()
	_check(Time.get_ticks_msec() - stop_began < 50, "cancelling does not freeze the game")
	_check("cancelled" in model.status, "a cancelled request is logged")

	main.queue_free()
	await process_frame
	var lines := FileAccess.get_file_as_string(RequestLog.PATH).strip_edges().split("\n")
	for word: String in ["accepted", "refused", "invalid", "late", "failed"]:
		_check("," + word + "," in "\n".join(lines), "%s requests are in the log" % word)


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
				peer.answer_at = Time.get_ticks_msec() + (0 if is_load else _delay_ms)
		elif Time.get_ticks_msec() >= peer.answer_at:
			var body := JSON.stringify({"message": {"role": "assistant", "content": _content}, "eval_duration": 5e6})
			if _code != 200:
				body = JSON.stringify({"error": "model 'x' not found"})
			tcp.put_data(("HTTP/1.1 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s"
					% [_code, body.to_utf8_buffer().size(), body]).to_utf8_buffer())
			tcp.disconnect_from_host()
			_peers.erase(peer)
