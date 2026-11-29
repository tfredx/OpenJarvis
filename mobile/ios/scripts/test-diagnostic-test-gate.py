"""Adversarial fixtures for the diagnostic-only XCTest log classifier."""
import runpy
import unittest
from pathlib import Path

gate = runpy.run_path(str(Path(__file__).with_name("diagnostic-test-gate.py")))
classify = gate["classify"]
case = f"-[JarvisCoreTests.NativeMemoryEmbeddingTests {gate['TEST']}]"
error = f"/tmp/sample/MemoryRetrievalTests.swift:58: error: {case} : {gate['OBSERVED_ASSERTION']}"
failed = f"""Test Case '{case}' started.
{error}
Test Case '{case}' failed (0.014 seconds).
Test Suite 'All tests' failed at 2026-11-28 15:42:46.123.
	 Executed 111 tests, with 1 failure (0 unexpected) in 0.40 seconds
"""
passed = """Test Suite 'All tests' passed at 2026-11-28 15:42:46.123.
	 Executed 111 tests, with 0 failures (0 unexpected) in 0.40 seconds
"""


class DiagnosticGateTests(unittest.TestCase):
    def test_only_exact_threshold_failure_is_eligible(self):
        self.assertEqual(classify(failed, 1), "known-embedding-failure")
        self.assertEqual(classify(passed, 0), "passed")

    def test_rejects_inconsistent_status_and_missing_summary(self):
        for log, status in ((failed, 0), (failed, 65), (passed, 1), (error, 1), ("", 0)):
            with self.subTest(log=log, status=status):
                self.assertEqual(classify(log, status), "blocked")

    def test_rejects_unexpected_failure_or_incomplete_run(self):
        for log in (
            failed + "\nCompiler.swift:11: error: failed to link\n",
            failed + f"\nTest Case '{case}' failed (0.1 seconds).\n",
            failed + "\n✘ Test unrelated failed.\n",
            failed.replace("111 tests", "110 tests"),
            failed.replace("0 unexpected", "1 unexpected"),
            failed.replace("1 failure ", "2 failures "),
            failed.replace("0.45", "0.50"),
            failed.replace("1.0654124021530151", "1.1"),
            failed.replace("XCTAssertLessThanOrEqual", "XCTAssertLessThan"),
            failed.replace("Tests.swift:58", "Tests.swift:57"),
            failed.replace(case, "-[MemoryTests testDifferent]"),
            failed + "\nTest Case '-[OtherTests testOther]' skipped (0.001 seconds).\n",
            failed + passed,
        ):
            with self.subTest(log=log):
                self.assertEqual(classify(log, 1), "blocked")


if __name__ == "__main__":
    unittest.main()
