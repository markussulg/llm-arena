"""Runs the test set on several models and prompts, and makes one table.

    python eval/compare.py --models llama3.2:3b qwen3.5:4b ministral-3:3b --prompts v1 v2

The models must be installed (ollama pull <name>). Three models and two prompts are 1260 questions.
"""

import argparse
import datetime
import json
import sys
import urllib.request

import run_eval


def check_installed(url, models):
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        with opener.open(url + "/api/tags", timeout=10) as response:
            installed = {m["name"] for m in json.load(response)["models"]}
    except OSError as error:
        sys.exit(f"Cannot reach Ollama at {url}. Is it running? ({error})")
    missing = [m for m in models if m not in installed and m + ":latest" not in installed]
    if missing:
        sys.exit("Not installed: " + ", ".join(missing) + ". Get them with: ollama pull <name>")


def unload(url, model):
    """Frees the graphics card, so that the next model is not slowed down by this one."""
    run_eval.post(url, {"model": model, "messages": [], "keep_alive": 0}, 60)


def table(results):
    lines = ["| Model | Prompt | Accuracy | p50 | p95 | Valid JSON | Intent not offered | Within 1.5 s |",
             "|---|---|---|---|---|---|---|---|"]
    for (model, prompt), rows in results.items():
        times = [r["ms"] for r in rows]
        lines.append(f"| `{model}` | {prompt} | {run_eval.share(rows, lambda r: r['intent'])} "
                     f"| {run_eval.percentile(times, 0.5)} ms | {run_eval.percentile(times, 0.95)} ms "
                     f"| {run_eval.share(rows, lambda r: r['json'])} "
                     f"| {run_eval.share(rows, lambda r: r['not_offered'])} "
                     f"| {run_eval.share(rows, lambda r: r['time'])} |")
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description="Compares models and prompts on the test set.")
    parser.add_argument("--models", nargs="+", default=["llama3.2:3b", "qwen3.5:4b", "ministral-3:3b"])
    parser.add_argument("--prompts", nargs="+", default=["v1", "v2"])
    parser.add_argument("--repeats", type=int, default=5)
    parser.add_argument("--url", default="http://127.0.0.1:11434")
    args = parser.parse_args()
    if args.repeats < 1:
        parser.error("--repeats must be at least 1")
    sys.stdout.reconfigure(errors="replace")
    for prompt in args.prompts:
        run_eval.read_prompt(prompt)
    situations = run_eval.load_situations()
    people = run_eval.load_people()
    check_installed(args.url, args.models)

    results = {}
    for model in args.models:
        run_eval.load_model(args.url, model)
        for prompt in args.prompts:
            rows = run_eval.ask_all(args.url, model, prompt, args.repeats, situations, people)
            run_eval.print_report(rows, situations)
            run_eval.save(rows, model, prompt)
            results[model, prompt] = rows
        unload(args.url, model)

    text = table(results)
    print(f"\n{text}")
    path = run_eval.HERE / "results" / f"{datetime.datetime.now():%Y-%m-%d_%H-%M-%S}_comparison.md"
    path.write_text(text + "\n", encoding="utf-8")
    print(f"\nThe table is in {path}")


if __name__ == "__main__":
    main()
