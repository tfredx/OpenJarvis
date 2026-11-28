"""Trace the exact frozen transfer scorer against saved native evidence."""
import argparse
import inspect
import json
import runpy
from pathlib import Path

HERE = Path(__file__).resolve().parent


def diagnose(evidence):
    groups = json.loads((HERE / "retrieval-transfer.json").read_text())
    pointwise = json.loads((evidence / "recovered-pointwise.json").read_text())
    verified = json.loads((evidence / "recovered-verified.json").read_text())
    decisions = {r["id"]: r["answers"] for r in pointwise}
    grounded = {r["id"]: r["answers"] for r in verified}
    baseline = runpy.run_path(str(HERE / "confirm-retrieval.py"))["score"]
    scorer = baseline.__globals__["scorer"]
    metrics = scorer["metrics"]
    rows = []

    def trace(groups, policy):
        context = inspect.getclosurevars(policy).nonlocals
        for group in groups:
            selected = policy(group["candidates"])
            for candidate in group["candidates"]:
                ident = candidate["id"]
                expected, actual = candidate["relevant"], ident in selected
                if expected == actual:
                    continue
                quote_file = evidence / f"grounded-{ident}.quote"
                quote = quote_file.read_text() if quote_file.exists() else None
                valid_quote = bool(quote and quote in candidate["text"])
                if actual:
                    stage, category = "pointwise", "incorrect approval propagated through verification"
                elif not decisions[ident]:
                    stage, category = "pointwise", "relevant note rejected"
                elif not grounded.get(ident):
                    stage = "extraction" if not valid_quote else "verification"
                    category = "missing or invalid supporting quote" if stage == "extraction" else "support rejected"
                else:
                    stage = "policy"
                    category = ("query specificity or qualifier veto" if ident not in context["eligible"]
                                else "candidate ambiguity or dominance")
                rows.append(dict(query=group["id"], question=group["query"], candidate=ident,
                                 note=candidate["text"], expected=expected, selected=actual,
                                 pointwise=decisions[ident], quote=quote, grounded=grounded.get(ident),
                                 lexical_overlap=sorted(context["overlaps"][ident]),
                                 policy_decision="select" if actual else "abstain on candidate",
                                 earliest_stage=stage, category=category))
        return metrics(groups, policy)

    scorer["metrics"] = trace
    result = baseline(groups, pointwise, verified)
    positive = [r["id"] for g in groups for r in g["candidates"] if r["relevant"]]
    ceiling = sum(decisions[i] for i in positive)
    return {"metrics": result, "pointwise_recall_ceiling": ceiling / len(positive),
            "pointwise_relevant_approved": ceiling, "relevant": len(positive), "failures": rows}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("evidence", type=Path)
    args = parser.parse_args()
    print(json.dumps(diagnose(args.evidence), indent=2))
