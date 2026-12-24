class_name ModelLoader
extends Node
## Gets Ollama to load the model, once per game. It lives outside the round, because loading can
## take longer than a round, and Ollama drops a load whose request is cancelled.

## Loading from a slow disk can take minutes the first time.
const LOAD_TIMEOUT := 600.0
const RETRY_DELAY := 5.0

static var _instance: ModelLoader

var is_loaded := false
## True after a failure, until a load works again.
var is_down := false

var _model := ""
var _base_url := ""
var _problem := ""
var _next_try_ms := 0
var _request := OllamaRequest.new()


## The one loader, created on first use and kept when the scene restarts.
static func shared(tree: SceneTree) -> ModelLoader:
	if not is_instance_valid(_instance):
		_instance = ModelLoader.new()
		tree.root.add_child.call_deferred(_instance)
	return _instance


func _ready() -> void:
	add_child(_request)
	_request.finished.connect(_on_finished)


func _process(_delta: float) -> void:
	if _model != "" and not is_loaded and not _request.is_open() and Time.get_ticks_msec() >= _next_try_ms:
		# An empty chat makes Ollama load the model without answering anything.
		_request.send("load", _base_url, {
			"model": _model, "messages": [], "keep_alive": EnemyModel.KEEP_ALIVE,
		}, LOAD_TIMEOUT)


func _exit_tree() -> void:
	_request.cancel("the game was closed")


## Says which model to keep loaded. Asking again for the same one changes nothing.
func want(model: String, base_url: String) -> void:
	if model == _model and base_url == _base_url:
		return
	_request.cancel("the settings changed")
	_model = model
	_base_url = base_url
	is_loaded = false
	is_down = false
	_next_try_ms = 0


## Call when a question failed: Ollama may have stopped or dropped the model.
func report_problem(problem: String) -> void:
	is_loaded = false
	is_down = true
	_problem = problem
	_next_try_ms = Time.get_ticks_msec() + roundi(RETRY_DELAY * 1000.0)


func status() -> String:
	if is_down:
		return "AI OFF: %s (%s, %s) The state machine is playing." % [_problem, _model, _base_url]
	if _request.get_http_client_status() == HTTPClient.STATUS_REQUESTING:
		return "Loading %s... %d s. The state machine is playing until it is ready." % [
			_model, _request.elapsed_ms() / 1000]
	return "Connecting to Ollama..."


func _on_finished(entry: Dictionary, _reply: Dictionary) -> void:
	RequestLog.write(entry)
	if entry.result == "ok":
		is_loaded = true
		is_down = false
	else:
		report_problem(entry.detail)
