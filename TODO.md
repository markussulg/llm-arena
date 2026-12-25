# TODO

## Done

- [x] 1. Arena and state machine
- [x] 2. Model connection, speech bubble, time of every request
- [x] 3. Intents: JSON schema, validator, fallback, enemy acts on the intent
- [x] 4. Test set: 42 situations and a Python script that prints the score
- [x] 5. Compare 3 models and 2 prompts: the table is in [docs/evaluation.md](docs/evaluation.md)

## Next

### 6. Video and write-up (2 days)

- [ ] Record the game: a flank, a flight, a taunt, and the fallback with Ollama stopped
- [ ] Write-up with the table and what went wrong. The raw material is in `docs/problems-and-fixes.md`

How to run and score is in [docs/evaluation.md](docs/evaluation.md).

## Decided

- **Low health:** the game stays as it is. The rule for the test set is "below 20% health the enemy must not
  attack while it may retreat". In the 8 seconds after a flight it may attack.
- **The test set measures the model,** so its schema allows all six intents.
- **The prompt is a file** that the game and the test set share.
- **The game uses `ministral-3:3b` with prompt v2,** the choice after step 5. Asterisks in taunts are removed.
- **Real people:** a list of names, plus reading the taunts the script points out.

## Known gaps

- [ ] `test_model.gd` writes fake requests into the real log. Give the tests their own file.
- [ ] `llama3.2:1b` mostly picks chase or ambush.
- [ ] No license yet. Needed before others may reuse the code.
