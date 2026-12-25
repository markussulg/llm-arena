# LLM Arena

A small top-down arena game in Godot 4. A local language model, run by [Ollama](https://ollama.com),
decides what the enemy wants to do and what it shouts at you. The game never waits for the model:
a state machine drives the enemy every frame and takes over whenever the model is slow, wrong or
not there.

![The enemy circles around the player before it strikes](docs/images/flank-path.png)

## Run it

You need Godot 4.5 or newer, and Ollama.

1. `ollama pull ministral-3:3b`
2. Import `project.godot` in Godot and press F5.

The line at the bottom of the screen shows the model's status. An orange "AI OFF" line means the
game can't use Ollama, and says why. Without Ollama the game still works, with the state machine only.

To use another model, open `scenes/main.tscn`, select `EnemyModel` and change `Model` in the Inspector.

## Controls

| Key | Action |
|---|---|
| WASD or arrows | Move |
| Mouse | Aim |
| Left click or Space | Fire |
| R | Restart |
| 1 to 6 | Suggest an intent to the enemy: chase, flank left, flank right, retreat, ambush, taunt |

The top of the screen shows the enemy's intent and the reason. `(model)` means the model chose it.

## Test it

Open the project in the editor once first. On Windows, use the `_console.exe` version of Godot to
see the output.

```
godot --headless --fixed-fps 60 --path . --script res://tests/run_tests.gd
godot --headless --path . --script res://tests/test_model.gd
```

The first tests the state machine and movement. The second plays against a pretend Ollama, so it
needs no model.

## Score a model

```
python eval/run_eval.py --model ministral-3:3b --prompt v2
python eval/compare.py --models llama3.2:3b qwen3.5:4b ministral-3:3b --prompts v1 v2
```

The first asks the model about 42 situations and prints how often it answers well, as a percentage. The
second does that for several models and prompts, and makes a table. Close the
game first. Details are in [docs/evaluation.md](docs/evaluation.md).

## Request log

Every model request is timed and written to
`%APPDATA%\Godot\app_userdata\LLM Arena\model_requests.csv`.

## More

- [TODO.md](TODO.md): what is done, what comes next, open decisions
- [docs/architecture.md](docs/architecture.md): how the parts work together
- [docs/problems-and-fixes.md](docs/problems-and-fixes.md): what went wrong and how it was fixed
- [docs/evaluation.md](docs/evaluation.md): the test set, how it scores, and the model comparison
- [CLAUDE.md](CLAUDE.md): rules for working on the code with Claude
