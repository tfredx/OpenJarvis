"""Compare Apple-native retrieval experiments on committed synthetic data."""
import argparse
import fcntl
import json
import platform
import runpy
import statistics
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
recovery = runpy.run_path(str(HERE / "resume-transfer.py"))
write = recovery["write"]
digest = recovery["digest"]
metrics = runpy.run_path(str(HERE / "analyze-retrieval.py"))["metrics"]
EXPERIMENTS = ("query", "memory", "pair", "extract", "compare", "structured-pair", "native-prefilter", "indexed-pair")
DIMENSIONS = ("subject", "entity", "relationship", "temporal",
              "qualifier", "negation", "ownership", "answerType")
SEMANTIC_FIELDS = ("subject", "entity", "relationship", "answerType",
                   "temporal", "qualifier", "negation", "unresolvedReference")


class Incomplete(RuntimeError):
    pass


class Worker:
    def __init__(self, folder, binary, options):
        self.folder = folder
        self.binary = binary
        self.options = options
        self.calls = 0

    def ask(self, mode, payload, stats):
        key = digest(json.dumps([mode, payload], sort_keys=True).encode())
        result = self.folder / f"{key}.result.json"
        history = self.folder / f"{key}.attempts.json"
        source = self.folder / f"{key}.input.json"
        events = json.loads(history.read_text()) if history.exists() else []
        while True:
            if result.exists():
                stats["cache_hits"] += 1
                return json.loads(result.read_text())
            if events and events[-1]["status"] not in {"started", "rate-limited", "deadline"}:
                raise Incomplete(events[-1]["status"])
            if self.calls >= self.options.max_calls:
                raise Incomplete("session-call-budget")
            if len(events) >= self.options.attempts:
                raise Incomplete("item-attempt-budget")
            if events:
                time.sleep(1)
            write(source, payload)
            event = {"mode": mode, "status": "started"}
            events.append(event)
            write(history, events)
            self.calls += 1
            stats["calls"] += int(mode != "shortlist")
            stats["worker_invocations"] = stats.get("worker_invocations", 0) + 1
            start = time.monotonic()
            try:
                call = subprocess.run([self.binary, mode, source, result], capture_output=True,
                                      text=True, timeout=self.options.seconds)
                category = call.stderr.strip()
                known = {"rate-limited", "structured-generation", "context-window", "model-unavailable",
                         "guardrail", "unsupported-capability", "cancelled", "unknown", "worker-failure"}
                event["status"] = ("completed" if call.returncode == 0 and result.is_file()
                                   else category if category in known else "worker-failure")
            except subprocess.TimeoutExpired:
                event["status"] = "deadline"
            event["seconds"] = round(time.monotonic() - start, 4)
            stats["seconds"].append(event["seconds"])
            write(history, events)
            if self.calls % 25 == 0:
                print(f"Native calls this session: {self.calls}", flush=True)
            if event["status"] == "completed":
                return json.loads(result.read_text())


def span(value, source):
    return isinstance(value, str) and bool(value.strip()) and value in source


def semantic(result, source):
    return {key: result[key] for key in SEMANTIC_FIELDS if span(result.get(key), source)}


def pair_supports(result, source):
    return (span(result.get("evidence"), source)
            and result.get("answerType") == "match"
            and all(result.get(key) in {"match", "notApplicable"} for key in DIMENSIONS))


def extract_supports(result, source):
    return (result.get("answerable") is True and span(result.get("evidence"), source)
            and span(result.get("answer"), result["evidence"]))


def compare_choice(result, notes):
    i = result.get("index")
    if type(i) is int and 0 <= i < len(notes) and span(result.get("evidence"), notes[i]["text"]):
        return notes[i]["id"]
    return None


def evaluate(experiment, groups, worker, stats):
    choices = {}
    proposed = valid = compared = agreement = shortlisted = shortlist_hits = 0
    for group in groups:
        group_key = group["candidates"][0]["id"]
        query, notes = group["query"], group["candidates"]
        if experiment in {"query", "memory"}:
            texts = [query] if experiment == "query" else [r["text"] for r in notes]
            for source in texts:
                result = worker.ask(experiment, {"text": source}, stats)
                proposed += sum(bool(result.get(k)) for k in SEMANTIC_FIELDS)
                valid += len(semantic(result, source))
            continue
        if experiment == "compare":
            reversed_notes = notes[::-1]
            forward, reverse = (
                compare_choice(worker.ask("compare", {"question": query, "notes": [n["text"] for n in order]}, stats), order)
                for order in (notes, reversed_notes)
            )
            compared += 1
            agreement += forward == reverse
            choices[group_key] = {forward} if forward and forward == reverse else set()
            continue

        if experiment in {"native-prefilter", "indexed-pair"}:
            ranking = worker.ask("shortlist", {"question": query, "notes": [n["text"] for n in notes]}, stats)
            indices = ranking.get("indices")
            if (not isinstance(indices, list) or len(indices) != min(2, len(notes))
                    or any(type(i) is not int or not 0 <= i < len(notes) for i in indices)
                    or len(set(indices)) != len(indices)):
                raise Incomplete("invalid-shortlist")
            shortlisted += sum(n["relevant"] for n in notes)
            notes = [notes[i] for i in indices]
            shortlist_hits += sum(n["relevant"] for n in notes)
        selected = set()
        context = {}
        if experiment in {"structured-pair", "indexed-pair"}:
            query_fields = worker.ask("query", {"text": query}, stats)
            if query_fields.get("needsClarification") is True:
                choices[group_key] = set()
                continue
            context["queryFields"] = semantic(query_fields, query)
        for note in notes:
            source = note["text"]
            if experiment in {"structured-pair", "indexed-pair"}:
                context["memoryFields"] = semantic(worker.ask("memory", {"text": source}, stats), source)
            mode = ("pair" if experiment in {"structured-pair", "indexed-pair"}
                    else "extract" if experiment == "native-prefilter" else experiment)
            result = worker.ask(mode, {"question": query, "note": source, **context}, stats)
            supports = pair_supports if mode == "pair" else extract_supports
            if supports(result, source):
                selected.add(note["id"])
        choices[group_key] = selected if len(selected) == 1 else set()
    if experiment in {"query", "memory"}:
        return {"proposed_spans": proposed, "literal_spans": valid, "semantic_accuracy": None}
    result = metrics(groups, lambda rows: choices[rows[0]["id"]])
    p, r = result["precision"] or 0, result["recall"] or 0
    result["f1"] = 2 * p * r / (p + r) if p + r else 0
    if shortlisted:
        result["shortlist_recall"] = shortlist_hits / shortlisted
    if compared:
        result["order_agreement"] = agreement / compared
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=HERE.parent / "audit/native-research-phase2")
    parser.add_argument("--experiments", nargs="+", choices=EXPERIMENTS, default=EXPERIMENTS)
    parser.add_argument("--max-calls", type=int, default=700)
    parser.add_argument("--seconds", type=int, default=60)
    parser.add_argument("--attempts", type=int, choices=(1, 2, 3), default=2)
    parser.add_argument("--transfer-evidence", type=Path)
    options = parser.parse_args()
    if options.max_calls < 1 or not 1 <= options.seconds <= 600:
        parser.error("invalid call or timeout budget")
    options.output.mkdir(parents=True, exist_ok=True)
    corpus = HERE / "retrieval-transfer.json"
    worker_source = HERE / "StructuredRetrieval.swift"
    if options.transfer_evidence:
        report = runpy.run_path(str(HERE / "diagnose-transfer.py"))["diagnose"](options.transfer_evidence)
        write(options.output / "transfer-diagnostics.json", report)
        print("control", json.dumps(report["metrics"]), flush=True)
    with (options.output / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        identity = {"corpus": digest(corpus.read_bytes()), "worker": digest(worker_source.read_bytes()),
                    "runner": digest(Path(__file__).read_bytes()), "os": platform.platform(),
                    "hardware": subprocess.check_output(["sysctl", "-n", "hw.model"], text=True).strip(),
                    "xcode": subprocess.check_output(["xcodebuild", "-version"], text=True).strip(),
                    "commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=HERE, text=True).strip()}
        manifest = options.output / "manifest.json"
        if manifest.exists() and json.loads(manifest.read_text()) != identity:
            raise Incomplete("checkpoint identity differs. Choose a new --output directory.")
        write(manifest, identity)
        binary = options.output / "structured-worker"
        subprocess.run(["xcrun", "swiftc", "-swift-version", "6", "-parse-as-library", worker_source,
                        "-o", binary], check=True)
        worker = Worker(options.output, binary.resolve(), options)
        groups = json.loads(corpus.read_text())
        statuses = []
        for experiment in dict.fromkeys(options.experiments):
            print(f"Starting {experiment}", flush=True)
            stats = {"calls": 0, "cache_hits": 0, "seconds": []}
            try:
                result = evaluate(experiment, groups, worker, stats)
                if "precision" in result:
                    passes = ((result["precision"] or 0) >= .90 and result["recall"] >= .65
                              and result["fpr"] <= .05 and result["no_answer_injected"] == 0)
                    status = "development-thresholds-met" if passes else "rejected"
                else:
                    status = "span-audit-complete"
            except Incomplete as error:
                result, status = {"reason": str(error)}, "incomplete"
            report = {"status": status, "result": result, "execution": stats,
                      "median_call_seconds": statistics.median(stats["seconds"]) if stats["seconds"] else None}
            statuses.append(status)
            write(options.output / f"{experiment}-report.json", report)
            print(experiment, json.dumps(report), flush=True)
        return int(any(s in {"rejected", "incomplete"} for s in statuses))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit("Incomplete. Checkpoints retained.")
    except (Incomplete, OSError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(f"Research stopped ({type(error).__name__}). Saved results are retained.")
