"""Deterministic tests for research policy and checkpointing."""
import json
import runpy
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
research = runpy.run_path(str(HERE / "native-research.py"))
diagnostics = runpy.run_path(str(HERE / "diagnose-transfer.py"))
groups = json.loads((HERE / "retrieval-transfer.json").read_text())


class ResearchTests(unittest.TestCase):
    def test_literal_evidence_and_typed_mismatch(self):
        supports = research["pair_supports"]
        result = dict.fromkeys(research["DIMENSIONS"], "match")
        result["evidence"] = "blue door"
        self.assertTrue(supports(result, "Use the blue door."))
        self.assertFalse(supports({**result, "temporal": "unknown"}, "Use the blue door."))
        self.assertFalse(supports(result, "Use the red door."))
        extract = research["extract_supports"]
        self.assertFalse(extract({"answerable": True, "evidence": "blue door", "answer": "red"}, "blue door"))

    def test_reverse_order_agreement_and_label_isolation(self):
        group = groups[0]
        note = group["candidates"][1]["text"]

        class Judge:
            def ask(self, mode, payload, _):
                assert mode == "compare" and set(payload) == {"question", "notes"}
                return {"index": payload["notes"].index(note), "evidence": note}

        result = research["evaluate"]("compare", [group], Judge(), {})
        self.assertEqual(result["order_agreement"], 1)

    def test_checkpoint_retains_valid_verdict_after_rate_limit(self):
        with tempfile.TemporaryDirectory() as directory:
            worker = research["Worker"](Path(directory), "mock", SimpleNamespace(attempts=2, seconds=30, max_calls=2))
            stats = {"calls": 0, "cache_hits": 0, "seconds": []}

            def run(args, **_):
                if worker.calls == 1:
                    return subprocess.CompletedProcess(args, 1, "", "rate-limited\n")
                args[-1].write_text('{"answerable": false}')
                return subprocess.CompletedProcess(args, 0, "", "")

            with patch("subprocess.run", side_effect=run) as fake, patch("time.sleep"):
                for _ in range(2):
                    self.assertFalse(worker.ask("extract", {"note": "synthetic"}, stats)["answerable"])
                self.assertEqual(fake.call_count, 2)
                self.assertEqual(stats["cache_hits"], 1)

    def test_trace_frozen_policy_and_ceiling(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            rows = [{"id": c["id"], "answers": False} for g in groups for c in g["candidates"]]
            (folder / "recovered-pointwise.json").write_text(json.dumps(rows))
            (folder / "recovered-verified.json").write_text("[]")
            report = diagnostics["diagnose"](folder)
            self.assertEqual(report["pointwise_recall_ceiling"], 0)
            self.assertEqual(report["metrics"]["fn"], 16)
            self.assertTrue(all(r["earliest_stage"] == "pointwise" for r in report["failures"]))


if __name__ == "__main__":
    unittest.main()
