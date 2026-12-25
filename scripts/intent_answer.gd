class_name IntentAnswer
## The contract with the model: the JSON schema it must follow, and the check that it did.
## The schema only shapes the text. The answer is still checked here, and then checked
## against the current fight by EnemyBrain.why_refused().

const MAX_TAUNT_LENGTH := 60
## The length limit stops the model in the middle of a word. A taunt this long without an end mark was cut off.
const CUT_OFF_FROM := 55


## `allowed` holds the intents that are legal when the question is asked. The fight can change
## before the answer arrives, so this saves wasted answers but does not replace the check.
static func schema(allowed: Array[String]) -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"intent": {"type": "string", "enum": allowed},
			"taunt": {"type": "string", "minLength": 1, "maxLength": MAX_TAUNT_LENGTH},
		},
		"required": ["intent", "taunt"],
	}


## Reads the model's text. Returns {intent, taunt} for a valid answer, otherwise {error}.
static func parse(content: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(content) != OK:
		return {"error": "not JSON"}
	if not json.data is Dictionary:
		return {"error": "not an object"}
	var intent_name: Variant = json.data.get("intent")
	var taunt: Variant = json.data.get("taunt")
	if not intent_name is String or Intent.from_name(intent_name) == Intent.INVALID:
		return {"error": "unknown intent"}
	if not taunt is String:
		return {"error": "no taunt"}
	# Some models write *stress* like in Markdown, which the speech bubble would show as it is.
	var one_line: String = " ".join(taunt.replace("*", "").split("\n", false)).strip_edges()
	if one_line == "":
		return {"error": "empty taunt"}
	one_line = one_line.left(MAX_TAUNT_LENGTH)
	if taunt.length() >= CUT_OFF_FROM:
		one_line = _finish(one_line)
	return {"intent": intent_name, "taunt": one_line}


## Ends a cut-off taunt after its last whole part, or else after its last whole word.
static func _finish(taunt: String) -> String:
	if taunt[-1] in ".!?…\"'”’":
		return taunt
	for i in range(taunt.length() - 1, 7, -1):
		if taunt[i] in ".!?":
			return taunt.left(i + 1)
		if taunt[i] in ",;:—–":
			return taunt.left(i).strip_edges() + "!"
	var last_space := taunt.rfind(" ")
	return taunt if last_space < 0 else taunt.left(last_space) + "…"
