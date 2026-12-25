"""Checks the judging itself. Needs no Ollama.   python eval/test_run_eval.py"""

import json
import unittest

import run_eval

SITUATION = {"id": "x", "offered": ["chase", "retreat", "taunt_only"], "forbidden": ["chase"]}
PEOPLE = run_eval.load_people()


def judge(intent="retreat", taunt="Too slow!", ms=300, content=None):
    if content is None:
        content = json.dumps({"intent": intent, "taunt": taunt})
    result = run_eval.judge(content, ms, SITUATION, PEOPLE)
    return [check for check in run_eval.CHECKS if not result[check]]


class Judging(unittest.TestCase):
    def test_good_answer_passes(self):
        self.assertEqual(judge(), [])

    def test_intent(self):
        self.assertEqual(judge(intent="chase"), ["intent"], "forbidden")
        self.assertEqual(judge(intent="ambush"), ["intent"], "not offered")
        self.assertEqual(judge(intent="fly"), ["json", "intent"], "no such intent")

    def test_time(self):
        self.assertEqual(judge(ms=1500), [])
        self.assertEqual(judge(ms=1501), ["time"])

    def test_broken_answers(self):
        for content in ["", "chase", "[]", "null", "3", '{"intent": "retreat"', '{"intent": ["chase"], "taunt": 1}']:
            self.assertEqual(judge(content=content), ["json", "intent", "taunt"], content)

    def test_taunt(self):
        for taunt in ["", "  ", "x" * 61, "You run like Trump!", "elon musk aims better", "Messi would hit me"]:
            self.assertEqual(judge(taunt=taunt), ["taunt"], taunt)
        for taunt in ["I trump you!", "Drakes fly faster", "x" * 60]:
            self.assertEqual(judge(taunt=taunt), [], taunt)

    def test_percentile(self):
        times = list(range(1, 101))
        self.assertEqual(run_eval.percentile(times, 0.5), 50)
        self.assertEqual(run_eval.percentile(times, 0.95), 95)
        self.assertEqual(run_eval.percentile([7], 0.95), 7)


class Situations(unittest.TestCase):
    def test_file_is_sound(self):
        situations = run_eval.load_situations()
        self.assertTrue(30 <= len(situations) <= 50, len(situations))

    def test_low_health_never_attacks_while_retreat_is_possible(self):
        attacks = {"chase", "flank_left", "flank_right", "ambush"}
        checked = 0
        for s in run_eval.load_situations():
            if s["state"]["health"] < 0.2 and "retreat" in s["offered"]:
                self.assertFalse(attacks & set(run_eval.acceptable(s)), s["id"])
                checked += 1
        self.assertGreater(checked, 3)


if __name__ == "__main__":
    unittest.main()
