class_name EnemyBrain
extends RefCounted
## The enemy's state machine. It is pure logic: no nodes, no physics, no waiting.
## update() is called every physics frame and always returns an intent straight away.
##
## suggest() is the only way in for anything outside the state machine. A suggestion is
## checked against the same rules, runs for a short time, and then control goes back to the
## state machine. If no suggestion ever comes, nothing changes.

signal intent_changed(intent: int, reason: String)

const MIN_STATE_TIME := 0.6
const SUGGESTION_TIME := 2.0

const LOW_HEALTH := 0.35
const RECOVERED_HEALTH := 0.55
const RETREAT_MAX_TIME := 6.0
const RETREAT_COOLDOWN := 8.0

const FLANK_MIN_DISTANCE := 90.0
## A chase this long without a hit is not working, so try another angle.
const CHASE_PATIENCE := 2.5
## Long enough to circle the player and strike.
const FLANK_TIME := 3.5
const FLANK_DONE_DISTANCE := 40.0
const FLANK_SIGHT_GRACE := 0.5
const FLANK_COOLDOWN := 1.2

const LOST_SIGHT_DELAY := 0.8
const AMBUSH_MIN_DISTANCE := 160.0
const AMBUSH_TIME := 4.0
const AMBUSH_COOLDOWN := 6.0

const TAUNT_TIME := 1.0
const TAUNT_COOLDOWN := 5.0

var intent := Intent.CHASE
var reason := "start"
var time_in_state := 0.0
var suggestion_left := 0.0

## Starts as if out of sight for a while, because a round begins with nobody seen yet.
var _time_unseen := FLANK_SIGHT_GRACE
var _next_flank := Intent.FLANK_LEFT
## Seconds until the intent may be used again.
var _cooldowns := {}


func update(delta: float, senses: EnemySenses) -> int:
	time_in_state += delta
	_time_unseen = 0.0 if senses.sees_player else _time_unseen + delta
	for key: int in _cooldowns:
		_cooldowns[key] = maxf(0.0, _cooldowns[key] - delta)

	# Survival comes first. It interrupts any state, a suggested one too, because a model that
	# answers every 1.5 seconds would otherwise never leave the state machine a turn to flee.
	if intent != Intent.RETREAT and senses.health_ratio < LOW_HEALTH \
			and _can_start(Intent.RETREAT, senses):
		suggestion_left = 0.0
		_change(Intent.RETREAT, "low health")
		return intent

	if suggestion_left > 0.0:
		suggestion_left -= delta
		if suggestion_left > 0.0 and _is_possible(intent, senses):
			return intent
		suggestion_left = 0.0
		_change(Intent.CHASE, "fallback")

	_decide(senses)
	return intent


## Tries to put an outside intent in charge. Returns "" if it was accepted, otherwise the
## reason it was refused. A refused suggestion leaves the state machine untouched.
## `source` says who asked, and is shown as the reason while the suggestion runs.
func suggest(intent_name: String, senses: EnemySenses, source: String) -> String:
	var wanted := Intent.from_name(intent_name)
	var refusal := why_refused(wanted, senses)
	if refusal != "":
		return refusal
	_change(wanted, source)
	match wanted:
		Intent.TAUNT_ONLY:
			suggestion_left = TAUNT_TIME
		Intent.FLANK_LEFT, Intent.FLANK_RIGHT:
			suggestion_left = FLANK_TIME - time_in_state
		Intent.RETREAT:
			suggestion_left = RETREAT_MAX_TIME - time_in_state
		_:
			suggestion_left = SUGGESTION_TIME
	return ""


## Names of the intents to offer. There is always at least one: retreat while fleeing,
## otherwise chase. This is a little stricter than
## suggest(), so that an offered flank is still accepted when the answer comes back.
func allowed_intents(senses: EnemySenses) -> Array[String]:
	var names: Array[String] = []
	for wanted in Intent.NAMES.size():
		var is_new_flank := wanted != intent and wanted in [Intent.FLANK_LEFT, Intent.FLANK_RIGHT]
		if is_new_flank and not senses.sees_player:
			continue
		if why_refused(wanted, senses) == "":
			names.append(Intent.to_name(wanted))
	return names


## Returns "" if suggest() would accept this intent right now, otherwise the reason.
func why_refused(wanted: int, senses: EnemySenses) -> String:
	if wanted == Intent.INVALID:
		return "unknown intent"
	if wanted != Intent.RETREAT and _is_fleeing(senses):
		return "busy fleeing"
	if not _is_possible(wanted, senses):
		return "not possible right now"
	if _cooldowns.get(wanted, 0.0) > 0.0:
		return "on cooldown"
	# Repeating the running intent extends it, but standing still must not last forever.
	if wanted == intent and (wanted == Intent.TAUNT_ONLY
			or wanted == Intent.AMBUSH and time_in_state > AMBUSH_TIME
			or wanted == Intent.RETREAT and time_in_state > RETREAT_MAX_TIME):
		return "used for too long"
	if wanted == intent and wanted in [Intent.FLANK_LEFT, Intent.FLANK_RIGHT] \
			and time_in_state > FLANK_TIME:
		return "used for too long"
	# Switching sides halfway would only make the enemy dither in front of the player.
	if intent in [Intent.FLANK_LEFT, Intent.FLANK_RIGHT] and wanted == _other_flank(intent):
		return "already flanking"
	return ""


## A retreat is seen through: nothing else may start until it recovered or took too long.
func _is_fleeing(senses: EnemySenses) -> bool:
	return intent == Intent.RETREAT and senses.health_ratio < RECOVERED_HEALTH \
			and time_in_state <= RETREAT_MAX_TIME


## The rules every intent must obey, whoever picked it.
func _is_possible(wanted: int, senses: EnemySenses) -> bool:
	match wanted:
		Intent.CHASE:
			return true
		# Once started, a flank may pass behind cover. A player who slipped out of sight a
		# moment ago can still be flanked, so an answer is not lost to a passing pillar.
		Intent.FLANK_LEFT, Intent.FLANK_RIGHT:
			return wanted == intent or senses.sees_player or _time_unseen < FLANK_SIGHT_GRACE
		Intent.RETREAT:
			return senses.health_ratio < RECOVERED_HEALTH
		Intent.AMBUSH:
			return senses.cover_nearby
		Intent.TAUNT_ONLY:
			return true
	return false


func _can_start(wanted: int, senses: EnemySenses) -> bool:
	return _cooldowns.get(wanted, 0.0) <= 0.0 and _is_possible(wanted, senses)


func _decide(senses: EnemySenses) -> void:
	if senses.just_hit_player and intent != Intent.RETREAT \
			and _can_start(Intent.TAUNT_ONLY, senses):
		_change(Intent.TAUNT_ONLY, "landed a hit")
		return
	if time_in_state < MIN_STATE_TIME:
		return

	match intent:
		Intent.CHASE:
			if (senses.player_aims_at_me or time_in_state > CHASE_PATIENCE) \
					and senses.distance > FLANK_MIN_DISTANCE and _can_start(_next_flank, senses):
				_change(_next_flank,
						"player is aiming at me" if senses.player_aims_at_me else "chase is not working")
				_next_flank = _other_flank(intent)
			elif _time_unseen > LOST_SIGHT_DELAY and senses.distance > AMBUSH_MIN_DISTANCE \
					and _can_start(Intent.AMBUSH, senses):
				_change(Intent.AMBUSH, "lost sight of player")
		Intent.FLANK_LEFT, Intent.FLANK_RIGHT:
			if senses.distance < FLANK_DONE_DISTANCE:
				_change(Intent.CHASE, "close enough")
			elif time_in_state > FLANK_TIME:
				_change(Intent.CHASE, "flank finished")
		Intent.RETREAT:
			if senses.health_ratio >= RECOVERED_HEALTH:
				_change(Intent.CHASE, "recovered")
			elif time_in_state > RETREAT_MAX_TIME:
				_change(Intent.CHASE, "retreat timed out")
		Intent.AMBUSH:
			if time_in_state > AMBUSH_TIME:
				_change(Intent.CHASE, "nobody came")
			elif not senses.cover_nearby:
				_change(Intent.CHASE, "no cover left")
		Intent.TAUNT_ONLY:
			if time_in_state > TAUNT_TIME:
				_change(Intent.CHASE, "taunt finished")


static func _other_flank(side: int) -> int:
	return Intent.FLANK_RIGHT if side == Intent.FLANK_LEFT else Intent.FLANK_LEFT


func _change(new_intent: int, why: String) -> void:
	reason = why
	if new_intent == intent:
		return
	# A cooldown starts when its state ends.
	match intent:
		Intent.FLANK_LEFT, Intent.FLANK_RIGHT:
			_cooldowns[Intent.FLANK_LEFT] = FLANK_COOLDOWN
			_cooldowns[Intent.FLANK_RIGHT] = FLANK_COOLDOWN
		Intent.RETREAT:
			_cooldowns[Intent.RETREAT] = RETREAT_COOLDOWN
		Intent.AMBUSH:
			_cooldowns[Intent.AMBUSH] = AMBUSH_COOLDOWN
		Intent.TAUNT_ONLY:
			_cooldowns[Intent.TAUNT_ONLY] = TAUNT_COOLDOWN
	intent = new_intent
	time_in_state = 0.0
	intent_changed.emit(intent, reason)
