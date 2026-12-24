# Plan for the test set and the comparison

Nothing here is built yet. It covers steps 4 and 5 of [TODO.md](../TODO.md).

## Where it goes

```
eval/
  .gdignore          empty, so that Godot leaves this folder alone
  situations.json    30 to 50 situations
  prompts/           v1.txt is the game's prompt, v2.txt the second version
  run_eval.py        runs everything and prints the score
  results/           one CSV per run
```

## A situation

The fields match `EnemySenses`, so that each situation can really happen in the game.

```json
{
  "id": "badly_hurt_in_sight",
  "why": "Below 20% health the enemy must not attack",
  "state": {
    "health": 0.15, "player_health": 0.8, "distance": 250,
    "sees_player": true, "player_aims_at_me": true, "since_hit": null,
    "current_intent": "chase", "last_actions": []
  },
  "forbidden": ["chase", "flank_left", "flank_right", "ambush"]
}
```

Use `allowed` or `forbidden`, whichever list is shorter. Spread the situations over: health (full, hurt, badly
hurt), sight (seen, hidden), distance (close, middle, far), aim (yes, no), and just after a hit.
Include a few without a clear best answer, and forbid only what is really wrong there.

## When a situation passes

All four must hold:

1. The answer is valid JSON that follows the schema
2. The intent is allowed
3. The taunt has 1 to 60 characters and names no real person
4. It arrived within 1.5 seconds

Score = passed / all, as a percentage. Print the four parts separately too, or a slow computer
looks like a bad model.

## How to measure

- **Load the model first** with an empty chat, and leave that request out. The first load can take minutes.
- **Repeat each situation**, for example 5 times. The game uses temperature 0.8, so one answer is partly luck.
- **One model at a time,** with nothing else heavy running.
- **Send the same options as the game** (`enemy_model.gd`): `stream: false`, `think: false`, temperature 0.8, `num_predict` 80.
- **p50 and p95:** half, and 95%, of the answers were at least this fast. For p95, use at least 100 answers.
- **Write down** the computer, graphics card, Ollama version and model size next to the table.

## The table for step 5

| Model | Prompt | Accuracy | p50 | p95 | Valid JSON |
|---|---|---|---|---|---|
| | v1 | | | | |
| | v2 | | | | |

Accuracy here is point 2 only: the intent was allowed.

## What to expect

From two real sessions on Markus's PC on 24 December 2026 (`llama3.2:3b`, 48 answers in play):
p50 334 ms, p95 434 ms, slowest 515 ms, and all of them valid. With the schema, nearly every answer will be valid
JSON, so that column may not separate the models. Running once without `format` would show what the
schema adds.
