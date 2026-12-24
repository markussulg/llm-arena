# TODO

## Done

- [x] 1. Arena and state machine
- [x] 2. Model connection, speech bubble, time of every request
- [x] 3. Intents: JSON schema, validator, fallback, enemy acts on the intent

## Next

### 4. Test set (2 to 3 days)

- [ ] Settle the open decisions below
- [ ] Write 30 to 50 situations: a game state plus allowed or forbidden intents
- [ ] Python script that runs them all and prints the score as a percentage

### 5. Compare models and prompts (2 days)

- [ ] Choose 2 to 3 models
- [ ] Write a second prompt version
- [ ] Table: accuracy, p50 and p95 latency, share of valid JSON

### 6. Video and write-up (2 days)

- [ ] Record the game: a flank, a flight, a taunt, and the fallback with Ollama stopped
- [ ] Write-up with the table and what went wrong. The raw material is in `docs/problems-and-fixes.md`

The plan for 4 and 5 is in [docs/evaluation-plan.md](docs/evaluation-plan.md).

## Open decisions

- [ ] **"Below 20% health the enemy must not attack" is not true today.** Below 35% it flees for up
      to 6 seconds, but then can't flee again for 8 seconds. In that gap it attacks, also at 15% health.
      Either the game changes (no attack below 20%, so it may be hard to corner), or the test means
      only "while a retreat is allowed".
- [ ] **What the test set measures: the model or the whole game?** In the game, the schema only offers
      legal intents, and only `retreat` while fleeing. A forbidden intent then can't come out, and the
      score says little about the model. Suggestion: offer all six in the test set.
- [ ] **How the Python script gets the prompt.** It must use the same text as the game, or the score is
      about a different prompt. Suggestion: move the prompt to a file that both read.
- [ ] **How to check "never insult a real person".** A script can only search for names. Suggestion: a
      list of names plus reading all taunts of a run once.

## Known gaps

- [ ] `test_model.gd` writes fake requests into the real log. Give the tests their own file.
- [ ] `llama3.2:1b` mostly picks chase or ambush.
- [ ] No license yet. Needed before others may reuse the code.
