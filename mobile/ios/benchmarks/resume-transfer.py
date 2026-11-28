"""Resume the frozen synthetic transfer benchmark using Apple Foundation Models."""
import argparse
import fcntl
import hashlib
import json
import os
import platform
import re
import runpy
import subprocess
import sys
import tempfile
import time
from pathlib import Path

BENCH = Path(__file__).resolve().parent
BASE = "20b12fb543461d79bb3fd19cf31525f30f7065b3"
MODE = "frozen-transfer-v1"
RETRYABLE = {"rate-limited", "deadline", "interrupted"}


def atomic(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
        temporary = Path(out.name)
        try:
            out.write(data)
            out.flush()
            os.fsync(out.fileno())
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)


def write(path, value):
    atomic(path, (json.dumps(value, sort_keys=True) + "\n").encode())


def load(path):
    return json.loads(path.read_bytes())


def digest(data):
    return hashlib.sha256(data).hexdigest()


def verdicts(rows, expected):
    result = {}
    for row in rows:
        ident, answer = row["id"], row.get("answers")
        if ident in result or ident not in expected or (answer is not None and type(answer) is not bool):
            raise ValueError("Invalid or duplicate verdict identifier or value")
        result[ident] = answer
    if set(result) != expected:
        raise ValueError("Evidence identifiers do not match the frozen corpus")
    return result


def evaluate(binary, folder, item, stage, attempts, timeout):
    ident = item[0]["candidates"][0]["id"]
    prefix = folder / f"{stage}-{ident}"
    input_file = prefix.with_suffix(".input.json")
    output = prefix.with_suffix(".json")
    history = prefix.with_suffix(".attempts.json")
    events = load(history) if history.exists() else []
    started = time.monotonic()
    while True:
        if output.exists():
            answer = verdicts(load(output), {ident})[ident]
            if answer is not None:
                return answer
        if events and events[-1]["category"] not in RETRYABLE | {"started"}:
            raise RuntimeError(f"incomplete {stage} {ident}: {events[-1]['category']}")
        remaining = timeout - (time.monotonic() - started)
        if len(events) >= attempts or remaining <= 0:
            raise RuntimeError(f"incomplete {stage} {ident}: retry budget exhausted")
        if events:
            time.sleep(min(1, remaining))
        write(input_file, item)
        command = [binary, input_file, output, "--pointwise"]
        if stage == "grounded":
            approved = prefix.with_suffix(".approved.json")
            write(approved, [{"id": ident, "answers": True}])
            command = [binary, input_file, output, "--verify-all", approved, prefix.with_suffix(".quote")]
        event = {"attempt": len(events) + 1, "category": "started", "stage": stage}
        events.append(event)
        write(history, events)
        call_started = time.monotonic()
        try:
            run = subprocess.run(command, capture_output=True, text=True,
                                 timeout=max(0.01, timeout - (time.monotonic() - started)))
            diagnostic = re.findall(r"^inference-failure ([a-z-]+) ([a-z-]+)$", run.stderr, re.MULTILINE)
            answer = verdicts(load(output), {ident})[ident] if output.exists() else None
            if run.returncode == 0 and answer is not None:
                event["category"] = "completed"
            elif diagnostic:
                event["stage"], event["category"] = diagnostic[-1]
            elif run.returncode < 0:
                event["category"] = "interrupted"
            else:
                event["category"] = "unknown"
        except subprocess.TimeoutExpired:
            event["category"] = "deadline"
        event["seconds"] = round(time.monotonic() - call_started, 3)
        write(history, events)
        print(f"{stage} {ident}: attempt {event['attempt']} {event['category']}", flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("evidence", type=Path)
    parser.add_argument("--attempts", type=int, choices=(1, 2, 3), default=2)
    parser.add_argument("--seconds", type=int, default=90)
    args = parser.parse_args()
    if not 1 <= args.seconds <= 600:
        parser.error("--seconds must be between 1 and 600")
    source = args.evidence.resolve() / "retrieval-transfer-pointwise.json"
    original = source.read_bytes()
    corpus = BENCH / "retrieval-transfer.json"
    for name in (corpus.name, "confirm-retrieval.py", "analyze-retrieval.py"):
        frozen = subprocess.check_output(["git", "show", f"{BASE}:mobile/ios/benchmarks/{name}"], cwd=BENCH)
        if frozen != (BENCH / name).read_bytes():
            raise ValueError(f"Frozen evaluation file differs: {name}")
    groups = load(corpus)
    items = {}
    for group in groups:
        for candidate in group["candidates"]:
            ident = candidate["id"]
            if ident in items or not re.fullmatch(r"transfer-\d+-\d+", ident):
                raise ValueError("Invalid corpus identifier")
            items[ident] = [{"id": group["id"], "query": group["query"],
                             "candidates": [{"id": ident, "text": candidate["text"]}]}]
    decisions = verdicts(json.loads(original), set(items))
    missing = [ident for ident, answer in decisions.items() if answer is None]
    if missing not in ([], ["transfer-5-4"]):
        raise ValueError("Unexpected missing identifiers for this recovery")
    folder = source.parent / "transfer-recovery"
    folder.mkdir(exist_ok=True)
    with (folder / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        metadata = {
            "protocol": MODE, "original_commit": BASE,
            "recovery_commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=BENCH, text=True).strip(),
            "corpus_sha256": digest(corpus.read_bytes()), "original_sha256": digest(original),
            "configuration_sha256": digest((BENCH / "MeasureAnswerability.swift").read_bytes()),
            "runner_sha256": digest(Path(__file__).read_bytes()),
            "os": platform.platform(), "hardware": subprocess.check_output(["sysctl", "-n", "hw.model"], text=True).strip(),
            "xcode": subprocess.check_output(["xcodebuild", "-version"], text=True).strip(),
            "attempt_limit": args.attempts, "seconds_per_candidate": args.seconds,
        }
        manifest = folder / "manifest.json"
        if manifest.exists() and load(manifest) != metadata:
            raise ValueError("Recovery metadata differs from existing checkpoints")
        write(manifest, metadata)
        snapshot = folder / "original-pointwise.json"
        if snapshot.exists() and snapshot.read_bytes() != original:
            raise ValueError("Original evidence differs from its recovery snapshot")
        atomic(snapshot, original)
        print(f"Original pointwise: {len(items) - len(missing)}/{len(items)} complete. Missing: {missing}", flush=True)
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "measure"
            subprocess.run(["xcrun", "swiftc", "-swift-version", "6", "-parse-as-library",
                            BENCH / "MeasureAnswerability.swift", "-o", binary], check=True)
            for ident in missing:
                decisions[ident] = evaluate(binary, folder, items[ident], "pointwise", args.attempts, args.seconds)
            pointwise = [{"id": ident, "answers": answer} for ident, answer in decisions.items()]
            write(folder / "recovered-pointwise.json", pointwise)
            print(f"Pointwise complete: {len(pointwise)}/{len(items)}", flush=True)
            approved = [ident for ident, answer in decisions.items() if answer]
            verified = [{"id": ident, "answers": evaluate(binary, folder, items[ident], "grounded", args.attempts, args.seconds)}
                        for ident in approved]
        print(f"Evidence extraction complete: {sum((folder / f'grounded-{i}.quote').exists() for i in approved)}/{len(approved)}", flush=True)
        print(f"Grounded verification complete: {len(verified)}/{len(approved)} decisions", flush=True)
        write(folder / "recovered-verified.json", verified)
        result = runpy.run_path(str(BENCH / "confirm-retrieval.py"))["score"](groups, pointwise, verified)
        passed = ((result["precision"] or 0) >= .90 and result["recall"] >= .65
                  and result["fpr"] <= .05 and result["no_answer_injected"] == 0)
        write(folder / "score.json", {"metrics": result, "passed": passed})
        print("retrieval-transfer", json.dumps(result), flush=True)
        print("Transfer accepted" if passed else "Rejected on retrieval-transfer")
        return 0 if passed else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit("Incomplete: interrupted. Checkpoints retained.")
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, subprocess.SubprocessError) as error:
        if isinstance(error, (ValueError, RuntimeError)):
            sys.exit(str(error))
        sys.exit(f"Recovery stopped ({type(error).__name__}). Check paths, permissions, and Xcode. Checkpoints retained.")
