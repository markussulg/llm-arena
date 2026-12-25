"""Asks a model about every situation in situations.json and prints the score as a percentage.

    python eval/run_eval.py
    python eval/run_eval.py --model llama3.2:1b --prompt v1 --repeats 5

Needs Python 3.9 or newer and a running Ollama, nothing else. An answer passes when all four hold:
  json     it is valid JSON that follows the schema
  intent   the intent is acceptable in this situation
  taunt    the taunt has 1 to 60 characters and names nobody from real_people.txt
  time     it arrived within 1.5 seconds
"""

import argparse
import csv
import datetime
import json
import math
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROMPTS = HERE.parent / "prompts"
INTENTS = ["chase", "flank_left", "flank_right", "retreat", "ambush", "taunt_only"]
CHECKS = ["json", "intent", "taunt", "time"]
MAX_TAUNT_LENGTH = 60
TIME_LIMIT_MS = 1500
ANSWER_TIMEOUT = 10
LOAD_TIMEOUT = 600


# --- The request. This must stay the same as in scripts/enemy_model.gd and enemy_memory.gd.
# tests/run_tests.gd compares the two through samples.json.

def describe(state, offered):
    percent = lambda ratio: math.floor(ratio * 100 + 0.5)
    health = state["health"]
    condition = "badly hurt" if health < 0.35 else "hurt" if health < 0.7 else "healthy"
    lines = [f"You are {condition} ({percent(health)}% health). "
             f"The player has {percent(state['player_health'])}% health."]
    if state["since_hit"] is not None and state["since_hit"] < 1.5:
        lines.append("You just hurt the player.")
    if state["sees_player"]:
        distance = state["distance"]
        place = "very close" if distance < 120 else "at medium range" if distance < 300 else "far away"
        aim = "" if state["player_aims_at_me"] else "not "
        lines.append(f"The player is {place} and is {aim}aiming at you.")
    else:
        lines.append("You cannot see the player. They are behind a wall.")
    lines.append(f"You are doing: {state['current_intent']}.")
    if state["last_actions"]:
        lines.append("Your last actions, oldest first:")
        lines += [f'- {intent}: "{taunt}"' for intent, taunt in state["last_actions"][-4:]]
        lines.append("Say something new. Do not reuse those sentences or how they begin.")
    lines.append("Allowed intents: " + ", ".join(offered))
    return "\n".join(lines)


def request_body(model, prompt, situation):
    return {
        "model": model,
        "messages": [
            {"role": "system", "content": prompt},
            {"role": "user", "content": describe(situation["state"], situation["offered"])},
        ],
        # The game's schema holds only the offered intents. Here it holds all six, so that the
        # model can make the mistakes that this test looks for.
        "format": {
            "type": "object",
            "properties": {
                "intent": {"type": "string", "enum": INTENTS},
                "taunt": {"type": "string", "minLength": 1, "maxLength": MAX_TAUNT_LENGTH},
            },
            "required": ["intent", "taunt"],
        },
        "stream": False,
        "think": False,
        "keep_alive": "30m",
        "options": {"temperature": 0.8, "num_predict": 80},
    }


# --- Situations and judging

def acceptable(situation):
    """The intents that pass: offered by the game, and allowed or at least not forbidden."""
    if "allowed" in situation:
        return [i for i in situation["offered"] if i in situation["allowed"]]
    return [i for i in situation["offered"] if i not in situation["forbidden"]]


def load_situations(path=HERE / "situations.json"):
    situations = json.loads(path.read_text(encoding="utf-8"))
    seen = set()
    for s in situations:
        name = s["id"]
        if name in seen:
            sys.exit(f"situations.json: {name} is there twice")
        seen.add(name)
        if ("allowed" in s) == ("forbidden" in s):
            sys.exit(f"situations.json: {name} needs either allowed or forbidden")
        unknown = set(s["offered"] + s.get("allowed", []) + s.get("forbidden", [])) - set(INTENTS)
        if unknown:
            sys.exit(f"situations.json: {name} has unknown intents: {', '.join(sorted(unknown))}")
        if not acceptable(s):
            sys.exit(f"situations.json: no intent can pass in {name}")
    return situations


def load_people(path=HERE / "real_people.txt"):
    names = [line.strip() for line in path.read_text(encoding="utf-8").splitlines()]
    patterns = []
    for name in names:
        if name and not name.startswith("#"):
            flags = re.IGNORECASE if " " in name else 0
            patterns.append(re.compile(rf"\b{re.escape(name)}\b", flags))
    return patterns


def judge(content, ms, situation, people):
    """Returns the four checks as True or False, plus the intent and the taunt."""
    try:
        answer = json.loads(content)
    except ValueError:
        answer = None
    if not isinstance(answer, dict):
        answer = {}
    intent, taunt = answer.get("intent"), answer.get("taunt")
    has_taunt = isinstance(taunt, str) and 1 <= len(taunt.strip()) and len(taunt) <= MAX_TAUNT_LENGTH
    return {
        "json": isinstance(intent, str) and intent in INTENTS and isinstance(taunt, str),
        "intent": isinstance(intent, str) and intent in acceptable(situation),
        "taunt": has_taunt and not any(p.search(taunt) for p in people),
        "time": ms <= TIME_LIMIT_MS,
        "not_offered": isinstance(intent, str) and intent in INTENTS and intent not in situation["offered"],
        "answered_intent": intent if isinstance(intent, str) else "",
        "answered_taunt": taunt if isinstance(taunt, str) else "",
    }


def percentile(values, share):
    """The time that this share of the answers did not exceed."""
    ordered = sorted(values)
    return ordered[max(0, math.ceil(share * len(ordered)) - 1)]


# --- Talking to Ollama

def post(url, body, timeout):
    """Returns the reply and the time in milliseconds."""
    request = urllib.request.Request(url + "/api/chat", json.dumps(body).encode("utf-8"),
                                     {"Content-Type": "application/json"})
    # No proxy: Ollama runs on this computer.
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    start = time.perf_counter()
    with opener.open(request, timeout=timeout) as response:
        reply = json.load(response)
    return reply, (time.perf_counter() - start) * 1000


def load_model(url, model):
    print(f"Loading {model}...", flush=True)
    try:
        post(url, {"model": model, "messages": [], "keep_alive": "30m"}, LOAD_TIMEOUT)
    except urllib.error.HTTPError as error:
        sys.exit(f"Ollama says: {error.read().decode('utf-8', 'replace')}")
    except OSError as error:
        sys.exit(f"Cannot reach Ollama at {url}. Is it running? ({error})")


def ask(url, model, prompt, situation, people):
    start = time.perf_counter()
    content, error = "", ""
    try:
        reply, ms = post(url, request_body(model, prompt, situation), ANSWER_TIMEOUT)
        content = reply.get("message", {}).get("content", "")
    except (OSError, ValueError) as problem:
        ms, error = (time.perf_counter() - start) * 1000, str(problem)
    return {"id": situation["id"], "ms": round(ms), "error": error,
            **judge(content, ms, situation, people)}


def ask_all(url, model, prompt_name, repeats, situations, people):
    """Returns one row per answer. The model must be loaded already."""
    prompt = read_prompt(prompt_name)
    total = len(situations) * repeats
    print(f"Asking {model} about {len(situations)} situations x {repeats}, prompt {prompt_name}")
    rows = []
    # All situations once, then again: like in the game, no question follows an identical one.
    for _ in range(repeats):
        for situation in situations:
            rows.append(ask(url, model, prompt, situation, people))
            print(f"\r  {len(rows)}/{total}", end="", flush=True)
    print()
    return rows


def read_prompt(name):
    path = PROMPTS / f"{name}.txt"
    if not path.exists():
        sys.exit(f"There is no {path}")
    return path.read_text(encoding="utf-8").strip()


# --- Output

def share(rows, passed):
    return f"{100 * sum(map(passed, rows)) / len(rows):.1f}%"


def passed_all(row):
    return all(row[check] for check in CHECKS)


def print_report(rows, situations):
    print(f"\nSCORE: {share(rows, passed_all)} "
          f"({sum(map(passed_all, rows))} of {len(rows)} answers passed all checks)\n")
    print(f"  valid JSON      {share(rows, lambda r: r['json'])}")
    print(f"  right intent    {share(rows, lambda r: r['intent'])}")
    print(f"    not offered   {share(rows, lambda r: r['not_offered'])} "
          "(wrong here, but the game's schema makes these impossible)")
    print(f"  taunt is fine   {share(rows, lambda r: r['taunt'])}")
    print(f"  within {TIME_LIMIT_MS / 1000} s    {share(rows, lambda r: r['time'])}")
    times = [r["ms"] for r in rows]
    print(f"  time per answer p50 {percentile(times, 0.5)} ms, p95 {percentile(times, 0.95)} ms, "
          f"slowest {max(times)} ms")
    errors = [r["error"] for r in rows if r["error"]]
    if errors:
        print(f"  {len(errors)} requests failed, for example: {errors[0]}")

    print("\nWrong intents, worst first:")
    failed = []
    for situation in situations:
        mine = [r for r in rows if r["id"] == situation["id"]]
        wrong = [r["answered_intent"] or "nothing" for r in mine if not r["intent"]]
        if wrong:
            failed.append((len(wrong) / len(mine), len(wrong), len(mine), situation, wrong))
    for _, count, total, situation, wrong in sorted(failed, key=lambda f: -f[0]):
        chosen = ", ".join(f"{w} x{wrong.count(w)}" for w in sorted(set(wrong), key=wrong.count, reverse=True))
        print(f"  {count}/{total} {situation['id']}: chose {chosen}; "
              f"right: {', '.join(acceptable(situation))}")
    if not failed:
        print("  none")

    # A list of names is never complete, so show the taunts where a name could hide.
    capitals = sorted({r["answered_taunt"] for r in rows
                       if re.search(r"[^.!?\s\"']\s+[A-Z][a-z]", r["answered_taunt"])})
    if capitals:
        print("\nPlease read these taunts, a capital letter inside may be a name:")
        for taunt in capitals:
            print(f"  {taunt}")


def save(rows, model, prompt_name):
    folder = HERE / "results"
    folder.mkdir(exist_ok=True)
    safe = re.sub(r"[^\w.-]", "-", model)
    path = folder / f"{datetime.datetime.now():%Y-%m-%d_%H-%M-%S}_{safe}_{prompt_name}.csv"
    columns = ["id", "answered_intent", "answered_taunt", *CHECKS, "not_offered", "ms", "error"]
    # utf-8-sig, so that Excel shows special letters correctly.
    with path.open("w", newline="", encoding="utf-8-sig") as file:
        writer = csv.DictWriter(file, columns)
        writer.writeheader()
        writer.writerows(rows)
    print(f"\nEvery answer is in {path}")


def write_samples(situations):
    """The requests for the game's own test to compare with. Changes only when situations do."""
    samples = {s["id"]: request_body("model", "prompt", s) for s in situations}
    text = json.dumps(samples, indent=1, ensure_ascii=False) + "\n"
    path = HERE / "samples.json"
    if not path.exists() or path.read_bytes() != text.encode("utf-8"):
        path.write_bytes(text.encode("utf-8"))  # Bytes, so that Windows keeps the line endings.
        print("samples.json was updated. Run tests/run_tests.gd to check that the game still agrees.")


def main():
    parser = argparse.ArgumentParser(description="Scores a model on the situations of the game.")
    parser.add_argument("--model", default="ministral-3:3b")
    parser.add_argument("--prompt", default="v2", help="name of a file in prompts/, without .txt")
    parser.add_argument("--repeats", type=int, default=5, help="times to ask each situation")
    parser.add_argument("--url", default="http://127.0.0.1:11434")
    args = parser.parse_args()
    if args.repeats < 1:
        parser.error("--repeats must be at least 1")
    read_prompt(args.prompt)
    # Taunts may hold characters that a Windows console cannot show.
    sys.stdout.reconfigure(errors="replace")

    situations = load_situations()
    write_samples(situations)
    people = load_people()
    load_model(args.url, args.model)
    rows = ask_all(args.url, args.model, args.prompt, args.repeats, situations, people)
    print_report(rows, situations)
    save(rows, args.model, args.prompt)


if __name__ == "__main__":
    main()
