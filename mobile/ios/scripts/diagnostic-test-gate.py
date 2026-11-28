"""Classify a full native XCTest log for the owner-approved diagnostic lane."""
import re
import sys
from pathlib import Path

TEST = "testSentenceEmbeddingRanksSeedGerminationCloserThanBattery"
CASE = rf"-\[(?:JarvisCoreTests\.)?NativeMemoryEmbeddingTests {TEST}\]"
OBSERVED_ASSERTION = (
    'XCTAssertLessThanOrEqual failed: ("1.0654124021530151") is greater than ("0.45")'
)
EXPECTED_TESTS = 97  # The original 96 cases plus the native characterization case.


def classify(log, status):
    suites = re.findall(
        r"^Test Suite 'All tests' (passed|failed) at [^\n]+\n"
        r"[ \t]*Executed (\d+) tests?, with (\d+) failures? "
        r"\((\d+) unexpected\)", log, re.MULTILINE,
    )
    errors = [line for line in log.splitlines() if re.search(r"(?:^|\s)(?:fatal )?error:", line)]
    abnormal = re.search(r"\b(?:crash|signal \d+|unexpectedly exited|skipped)\b", log, re.IGNORECASE)
    testing_failures = re.search(r"^✘ .*\b(?:failed|recorded an issue)\b", log, re.MULTILINE)
    if len(suites) != 1 or abnormal or testing_failures:
        return "blocked"

    result, count, failures, unexpected = suites[0]
    if int(count) != EXPECTED_TESTS or int(unexpected) != 0:
        return "blocked"
    failed_cases = re.findall(r"^Test Case '([^']+)' failed", log, re.MULTILINE)
    if status == 0 and result == "passed" and failures == "0" and not errors and not failed_cases:
        return "passed"
    if status != 1 or result != "failed" or failures != "1":
        return "blocked"
    if len(errors) != 1 or len(failed_cases) != 1 or not re.fullmatch(CASE, failed_cases[0]):
        return "blocked"

    expected_error = (
        rf"(?:.*/)?MemoryRetrievalTests\.swift:58: error: {CASE}[ \t]*:[ \t]+"
        + re.escape(OBSERVED_ASSERTION)
    )
    return "known-embedding-failure" if re.fullmatch(expected_error, errors[0]) else "blocked"


if __name__ == "__main__":
    result = classify(Path(sys.argv[1]).read_text(errors="replace"), int(sys.argv[2]))
    print(result)
    sys.exit(int(result == "blocked"))
