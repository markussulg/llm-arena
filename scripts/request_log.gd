class_name RequestLog
extends RefCounted
## Writes one line per model request to the console and to a CSV file.

const PATH := "user://model_requests.csv"
const COLUMNS: PackedStringArray = [
	"started_at", "kind", "model", "result", "total_ms",
	"load_ms", "prompt_ms", "generate_ms", "intent", "taunt", "detail",
]

var _file: FileAccess


func _init() -> void:
	var is_new := not FileAccess.file_exists(PATH)
	_file = FileAccess.open(PATH, FileAccess.WRITE if is_new else FileAccess.READ_WRITE)
	if _file == null:
		push_warning("Cannot write %s. Is it open in another program?" % PATH)
		return
	_file.seek_end()
	if is_new:
		_file.store_csv_line(COLUMNS)
	print("[model] logging requests to ", ProjectSettings.globalize_path(PATH))


## `entry` uses the names in COLUMNS. Missing ones are left empty.
func write(entry: Dictionary) -> void:
	print("[model] %s %s in %d ms %s %s" % [
		entry.kind, entry.result, entry.total_ms, entry.get("intent", ""), entry.get("detail", ""),
	])
	if _file == null:
		return
	var line := PackedStringArray()
	for column in COLUMNS:
		line.append(str(entry.get(column, "")))
	_file.store_csv_line(line)
	_file.flush()
