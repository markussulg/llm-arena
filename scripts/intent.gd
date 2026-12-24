class_name Intent
## The fixed list of things the enemy can want to do.
## The names are the exact strings the language model will be allowed to answer with.

enum { CHASE, FLANK_LEFT, FLANK_RIGHT, RETREAT, AMBUSH, TAUNT_ONLY }

const NAMES: Array[String] = [
	"chase", "flank_left", "flank_right", "retreat", "ambush", "taunt_only",
]
const INVALID := -1


static func to_name(intent: int) -> String:
	return NAMES[intent] if intent >= 0 and intent < NAMES.size() else "invalid"


## Returns INVALID for anything that is not exactly one of NAMES.
static func from_name(intent_name: String) -> int:
	return NAMES.find(intent_name)
