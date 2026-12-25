# Architecture

## One idea

The state machine is always in charge of the enemy. The model may only suggest. A good suggestion
runs for a short time, and then the state machine takes over again unless a new one came.

```
every physics frame                          every 1.5 s, one question at a time

Enemy._sense()  ->  EnemySenses  ----------> EnemyModel: describe the fight, offer legal intents
                        |                        |
                        v                        v
                    EnemyBrain               OllamaRequest -> Ollama
                    (state machine)              |
                        ^                        v
                        |                    IntentAnswer.parse(): is it valid?
                        |                        |
                        +---- suggest() <--------+   late or invalid: only logged
                        |     refused: only logged
                        v
Enemy._act()  <-  intent                     RequestLog: every request, with its time
```

## Files

| File | Job |
|---|---|
| `scenes/main.tscn` | The game. The model's settings are on its `EnemyModel` node |
| `scripts/main.gd` | Round start and end, HUD, speech bubble, test keys |
| `scripts/arena.gd` | Walls from a text map, line of sight, paths, cover |
| `scripts/player.gd`, `bullet.gd` | The player |
| `scripts/enemy.gd` | The enemy's body: senses, movement per intent, strikes |
| `scripts/enemy_senses.gd` | What the enemy knows in this frame |
| `scripts/enemy_brain.gd` | The state machine, the rules, and `suggest()` |
| `scripts/intent.gd` | The fixed list of intents |
| `scripts/enemy_model.gd` | Prompt, question every 1.5 s, judging the answer |
| `scripts/enemy_memory.gd` | Last actions for the prompt, and no repeated taunts |
| `scripts/intent_answer.gd` | JSON schema and validator |
| `scripts/ollama_request.gd` | One timed request that never blocks |
| `scripts/model_loader.gd` | Loads the model once per game, outside the round |
| `scripts/request_log.gd` | Console and CSV log |
| `scripts/speech_bubble.gd` | The bubble |
| `prompts/` | The model's instructions, shared with the test set. The game uses v2 |
| `eval/` | The test set for models, see [evaluation.md](evaluation.md) |
| `tests/run_tests.gd` | State machine, rules, movement, and that `eval/` asks what the game asks |
| `tests/test_model.gd` | Connection and validator, against a pretend Ollama |

## What happens to an answer

| Result in the log | Meaning | Enemy |
|---|---|---|
| `accepted` | Valid, in time and legal | Does it |
| `late` | Slower than `Late After` (1.5 s) | State machine |
| `invalid` | Not the JSON we asked for | State machine |
| `refused` | Breaks a rule at this moment, with the reason in `detail` | State machine |
| `failed` | No connection, an error, or nothing within 10 s | State machine, the model is loaded again |
| `cancelled` | The round or the game ended | - |

## Rules for intents

| Intent | Legal when | Lasts at most |
|---|---|---|
| `chase` | Always, except while fleeing | - |
| `flank_left`, `flank_right` | The player is in sight, or was within 0.5 s. No switching sides halfway | 3.5 s, then a 1.2 s pause |
| `retreat` | Health below 55% | 6 s, then an 8 s pause |
| `ambush` | Cover within reach | 4 s, then a 6 s pause |
| `taunt_only` | Always, except while fleeing | 1 s, then a 5 s pause |

Below 35% health the enemy flees by itself, and nothing else may start until it is back at 55% or
the 6 seconds are over. `chase` from the model counts for 2 seconds.

The numbers are constants at the top of `enemy_brain.gd` and `enemy.gd`.
