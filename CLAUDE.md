# LLM Arena

Top-down arena game in Godot 4.5+ (GDScript). A local model in Ollama picks the enemy's intent.
A state machine drives the enemy every frame and is the fallback. See `docs/architecture.md` for
how it fits together and `TODO.md` for what is next.

## Commands

Run from the project folder. After adding a script with `class_name`, run the import first.

```
godot --headless --path . --import
godot --headless --fixed-fps 60 --path . --script res://tests/run_tests.gd   # state machine, movement
godot --headless --path . --script res://tests/test_model.gd                 # model connection, about 20 s
```

```
python eval/run_eval.py --model ministral-3:3b --prompt v2   # score a model, needs Ollama
python eval/compare.py --models llama3.2:3b qwen3.5:4b --prompts v1 v2   # several, as a table
python eval/test_run_eval.py                  # checks the scoring, no Ollama needed
```

- `test_model.gd` runs in real time: never add `--fixed-fps`.
- It uses ports 11435 and 11436, so never run two copies at once.
- It writes its fake requests to the same CSV log as the game. Don't read those rows as real timings.

## Rules that must hold

- **The game never waits for the model.** No `await` on a request in game code, and no blocking calls.
- **`HTTPRequest.use_threads` stays false.** With threads, giving up on a request froze the game for up to a minute.
- **`EnemyBrain.suggest()` is the only way in** for an intent from outside the state machine. Don't set `intent` directly.
- **The six intent names are fixed:** `chase`, `flank_left`, `flank_right`, `retreat`, `ambush`, `taunt_only`. They live in `intent.gd`.
- **Check every answer three times:** the JSON schema shapes it, `IntentAnswer.parse()` validates it, `EnemyBrain.why_refused()` checks it against the current fight. The schema alone is not enough.
- **Fleeing beats the model.** Below 35% health the enemy retreats, whatever the model says.
- **Every request gets a line in the log** through `RequestLog.write()`, with its time and result, also failed and cancelled ones.
- **Loading the model lives outside the round** (`ModelLoader`). A restart must not cancel it.

- **The game and the test set must ask the same.** The prompt lives in `prompts/`. The rest of the request is built twice: in `EnemyModel.describe()` and `request_body()`, and in `eval/run_eval.py`. Change both. `run_tests.gd` fails if they differ. After changing situations or the request, run `run_eval.py` once to update `eval/samples.json`.

## Conventions

- Typed GDScript, tabs, constants with units or meaning in a `##` comment.
- `EnemyBrain` stays pure logic: no nodes, no physics, no time functions. That keeps it testable.
- Comments say why, not what.
- Commit the `.uid` file that Godot creates next to each new script.
- Godot imports every file it finds, and treats `.csv` as translations. Folders without game files need an empty `.gdignore`, as in `docs/` and `eval/`.
- An exported game contains `prompts/` only if the export filter includes `*.txt`.
- A node's own `_draw()` covers its own text, so put text in a child node (see `speech_bubble.gd`).

## When changing things

- Run both test files. A bug fix comes with a test that fails without it.
- Measure behaviour before and after instead of judging by eye, and put the numbers in `docs/problems-and-fixes.md`.
- Test against a real model too. The pretend Ollama missed the worst bug so far.
- Don't change the balance (health, speeds, times) as a side effect. Say so, or put it in `TODO.md`.
