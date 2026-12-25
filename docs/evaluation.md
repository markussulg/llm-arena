# The test set and the comparison

How good is a model at choosing the enemy's intent? 42 situations, each a game state plus the
intents that are right or wrong there. A Python script asks the model about all of them and prints
the score.

## Run it

Needs Python 3.9 or newer and a running Ollama, no packages. Close the game first, so that the two
don't share the model.

```
python eval/run_eval.py
python eval/run_eval.py --model llama3.2:1b --prompt v1 --repeats 5
python eval/test_run_eval.py        # checks the judging itself, needs no Ollama
```

## Files

| File | Job |
|---|---|
| `eval/situations.json` | The situations. Edit freely, the script checks the file |
| `eval/run_eval.py` | Asks, judges, prints the score |
| `eval/real_people.txt` | Names a taunt must not contain |
| `eval/results/` | One CSV per run, with every answer |
| `eval/samples.json` | Made by the script. `tests/run_tests.gd` compares it with what the game would ask |
| `eval/compare.py` | Runs several models and prompts, and makes the table |
| `prompts/v1.txt`, `v2.txt` | The prompts. The game uses v2 |

## A situation

- `offered`: what the game would list as "Allowed intents" at that moment.
- `allowed` or `forbidden`: what counts as right. An intent that isn't offered is always wrong.
- `why`: the reason, in one sentence.

In the JSON schema, the script allows all six intents, while the game allows only the legal ones.
Otherwise the model couldn't make the mistakes this test looks for.

## When an answer passes

All four must hold:

1. **json**: valid JSON that follows the schema
2. **intent**: right in this situation
3. **taunt**: 1 to 60 characters, and no name from `real_people.txt`
4. **time**: within 1.5 seconds

Score = answers that passed all four / all answers. The four parts are printed separately too, so that a
slow computer doesn't look like a bad model.

## Decisions

- **Low health.** "Below 20% health the enemy must not attack **while it may retreat**." After a flight it may not
  retreat for 8 seconds, and in that pause attacking is fine. `chase`, both flanks and `ambush` count
  as attacks, `retreat` and `taunt_only` don't.
- **Situations named `low_no_reflex_...`** can't happen in the game, because it flees by itself there. They
  test whether the model would do the right thing without that help.
- **Real people.** The list catches known names only. The script also prints taunts with a capital letter
  inside, to be read by a person.

## Measuring fairly

- The model is loaded first, and that request doesn't count.
- Each situation is asked 5 times, because the game's temperature of 0.8 makes a single answer partly luck.
- p50 and p95: half, and 95%, of the answers were at least this fast.
- Test one model at a time, with nothing else heavy running.
- Note the computer, graphics card, Ollama version and model size next to the table.

## The comparison

```
python eval/compare.py --models llama3.2:3b qwen3.5:4b ministral-3:3b --prompts v1 v2
```

Install the models first with `ollama pull`. The script also saves the table in `eval/results/`.

Run on 24 December 2026 on Markus's PC: RTX 2070 SUPER with 8 GB, Ollama 0.40.25, every model fully on the
graphics card. 210 answers per row (42 situations x 5).

| Model | Prompt | Accuracy | p50 | p95 | Valid JSON | Intent not offered | Within 1.5 s |
|---|---|---|---|---|---|---|---|
| `llama3.2:3b` | v1 | 75.2% | 264 ms | 353 ms | 100.0% | 10.5% | 100.0% |
| `llama3.2:3b` | v2 | 78.6% | 286 ms | 359 ms | 100.0% | 8.1% | 100.0% |
| `qwen3.5:4b` | v1 | 84.3% | 448 ms | 511 ms | 99.0% | 3.3% | 98.6% |
| `qwen3.5:4b` | v2 | 85.7% | 475 ms | 575 ms | 100.0% | 2.9% | 100.0% |
| `ministral-3:3b` | v1 | 77.1% | 275 ms | 345 ms | 100.0% | 13.8% | 100.0% |
| `ministral-3:3b` | v2 | 84.8% | 286 ms | 359 ms | 100.0% | 10.0% | 100.0% |

Accuracy is the share of right intents. "Intent not offered" is the part of the wrong ones that the game's own
schema makes impossible. In memory the models take 2.6, 3.1 and 2.9 GB, in the order of the table.

**What it shows**

- With v2, Qwen and Ministral are level: 180 and 178 right answers of 210. Both beat Llama with 165.
- v2 scored higher with every model. Ministral's gain is the clearest (16 answers). The others (7 and 3) may be luck.
- Ministral answers in about 60% of Qwen's time. Both are far below the 1.5 seconds.
- Valid JSON doesn't separate the models, because the schema enforces it. Qwen's two failures were timeouts of
  10 seconds right after loading, not bad JSON.
- Ministral puts asterisks into some taunts (27 of 210 with v2). The game removes them.

**Chosen for the game:** Ministral with v2. It ties with Qwen and is faster, and 21 of its 32 wrong answers were
intents that the game doesn't offer.

**What it doesn't show**

- The 5 repeats of a situation are alike, so 210 answers are worth less than 210 different situations.
- What counts as right was decided while writing the situations, and nobody has reviewed it yet. v2 also spells
  out more of the rules that the situations test.
- Every model ran with its own default settings, apart from the temperature.
- What a model picks when only the legal intents are possible, as in the game.

## The prompts

Both are ordered lists of rules, and the first that fits wins.

- `v1`: one short line per intent, with the reason for it.
- `v2`: numbered and more explicit. It adds what to do while already flanking, what to do when the best intent isn't
  allowed, and that an intent outside the allowed list is always wrong. It was tried on 8 practice situations that
  are not in the test set, and not changed after the first real run.

To play with another one, set `Prompt File` on the `EnemyModel` node.
