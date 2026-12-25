# What went wrong, and how it was fixed

Raw material for the write-up. Everything here happened on 24 December 2026. Newest last.

Numbers marked **PC** come from the request log of real sessions on Markus's Windows PC. Numbers marked **sim** come from
simulated rounds with a scripted player, so they compare versions with each other and don't
describe a real person's game. **Test machine** is a 4-core Linux computer without a graphics card.

When something new goes wrong, add an entry with: what was seen, why, the fix, the numbers, the lesson.

## 1. The speech bubble was empty

- **Seen:** a screenshot showed the bubble without text. All automated tests passed.
- **Why:** the bubble was a label that also drew its own background. In Godot, that drawing lands on top of the text.
- **Fix:** the background and the text are now two nodes.
- **Lesson:** a test that reads the text can't see that nobody else can read it. Look at the screen.

## 2. The game froze for up to a minute

- **Seen:** with a real Llama model, single frames took 30 to 63 seconds. This broke the most important rule: never wait for the model.
- **Why:** requests ran in their own thread. When the game gave up on one, Godot waited for that thread, and the thread waited for Ollama.
- **Fix:** `HTTPRequest.use_threads = false`. Godot then checks the connection once per frame without blocking.
- **Numbers:** slowest frame 29,726 ms and more before, 27 ms after (test machine, real models).
- **Lesson:** "runs in a thread" doesn't mean "never blocks". The pretend Ollama hadn't shown it, because no test gave up on a request.

## 3. The model wasted answers on illegal intents

- **Seen:** 3 of 13 answers from `llama3.2:1b` were refused, for example an ambush during its pause.
- **Why:** the JSON schema always offered all six intents.
- **Fix:** the schema offers only what is legal at that moment. The rules are still checked when the answer arrives, because the fight goes on in the meantime.
- **Lesson:** use the schema to prevent mistakes and the validator to catch them. Neither replaces the other.

## 4. A list of numbers was a bad prompt

- **Seen:** the model chased when it couldn't see the player, and ran at a player who was aiming at it.
- **Why:** small models did little with lines like "Distance to player: 300".
- **Fix:** the state is now told in sentences ("The player is far away and is aiming at you"), with a hint for when each intent fits.
- **Numbers:** `llama3.2:3b` then flanked in 4 of 4 answers when aimed at, and ambushed in 4 of 4 when it saw nobody. With the old prompt it was 1 of 4 and 2 of 4. This is a tiny sample. `llama3.2:1b` didn't improve.
- **Lesson:** worth measuring properly in step 5. This is the natural "prompt 1 against prompt 2".

## 5. "I did not see good flanking"

- **Seen:** Markus, after playing.
- **Why:** a flank was a slight curve that ended after 0.8 seconds. It started rarely, and stopped as soon as a wall was in the way.
- **Fix:** the enemy circles about 100 degrees around the player, also behind cover, and then rushes in.
- **Numbers (sim, 400 seconds):** 11 flanks before, 44 after. Average way around the player 47 degrees before, 134 after.
- **Lesson:** the player's feeling was right, and measuring showed why.

## 6. The AI never played, and the game didn't say so

- **Seen:** the log had only load requests. Two failed after 30 seconds (PC). The screen said "Loading" all that time.
- **Why:** nothing answered at Ollama's address, and Godot waits 30 seconds for a connection by default.
- **Fix:** it gives up after 2 seconds and shows an orange "AI OFF" line with the reason. It keeps trying in the background.
- **Lesson:** a good fallback hides failures. The game has to say when it is using it.

## 7. The model never finished loading

- **Seen:** a load was cancelled after 29.8 seconds, without an error (PC).
- **Why:** the end of a round cancelled every request, also the load, and the next round started it from zero. The old log didn't say why a request was cancelled, so closing the game could also have caused this one.
- **Fix:** loading lives outside the round and has 10 minutes. Cancelled requests now log the reason.
- **Result:** in the next session the model played (PC).

## 8. Half of the model's flanks were refused

- **Seen:** 5 of 10 flanks were refused as "not possible right now" (PC).
- **Why:** a check for free space beside the player, added in number 5. It changed so fast that it often said yes at the question and no 350 ms later.
- **Fix:** the check is gone. It had no value: of 260 simulated flanks, 77% of those it would have refused got around the player, against 74% of those it allowed.
- **Numbers (sim, 350 ms answer time):** 39% refused because of this check before, 0 of 216 after. In the next session, 23 of 23 answers were accepted (PC).
- **Lesson:** test whether a rule helps before keeping it.

## 9. "Now he does not flee at all"

- **Seen:** Markus, after playing. The log had 23 answers and no retreat (PC).
- **Why:** success caused it. Answers now came every 1.5 seconds and were all accepted, so the state machine never got a turn to start its own retreat.
- **Fix:** fleeing below 35% health is a reflex that interrupts the model.
- **Numbers (sim):** badly hurt 16 times and fled once before. Badly hurt 25 times and fled 22 times after.
- **Lesson:** a fallback that only acts when the model is silent can't protect anything. Rules that must hold belong above the model.

## 10. The same taunt again and again

- **Seen:** "You'll never catch me" in about a quarter of the answers (PC).
- **Why:** every question was new to the model. It couldn't know what it had just said.
- **Fix:** the prompt contains its last four actions and taunts. A taunt that is still nearly the same as one of the last eight isn't shown, but its intent counts.
- **Numbers:** 9 different lines in a row with `llama3.2:3b` (test machine, small sample).

## 11. Asterisks in the taunts

- **Seen:** with `ministral-3:3b`, 27 of 210 taunts in the test set looked like "Your bullets miss \*my\* skin!" (PC, prompt v2).
- **Why:** the model stresses words as in Markdown. The JSON schema can't forbid it, because the text is still valid.
- **Fix:** the validator removes asterisks before the taunt is shown or remembered.

## 12. Taunts that stop in the middle of a word

- **Seen:** at least 7 of 44 taunts from `ministral-3:3b` in the real game, such as "let me show you how w" (PC).
- **Why:** the JSON schema limits a taunt to 60 characters. Ollama enforces that by stopping the model there, finished or not.
- **Fix:** a taunt that ran into the limit now ends after its last whole part, or else after its last whole word with "…".

## Answer times so far

| Where | Model | Answers | Time per answer |
|---|---|---|---|
| PC | `llama3.2:3b` | 48 | p50 334 ms, p95 434 ms, slowest 515 ms |
| PC | `ministral-3:3b` | 44 | p50 383 ms, slowest 633 ms |
| Test machine, no graphics card | `llama3.2:3b` | 8 | 3.5 to 5.8 s |
| Test machine, no graphics card | `llama3.2:1b` | 19 | 1.0 to 2.4 s |
