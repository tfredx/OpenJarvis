# Apple-native retrieval research, phase II

The Mac ran the frozen transfer evaluation at the recovery commit `6dc3bc044301ad55def8153b31eed3ee6c521b53` using Apple Silicon and Xcode 27.2 (27B52). The missing verdict, `transfer-5-4`, recovered on attempt one. The original 99/100 pointwise evidence reached 100/100. Extraction and grounded decisions both reached 62/62. Recovery succeeded. The retrieval policy failed.

| Control dataset | TP | FP | TN | FN | Precision | Recall |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Calibration | 10 | 0 | 48 | 2 | 100% | 83.33% |
| Previous holdout | 11 | 0 | 48 | 1 | 100% | 91.67% |
| Confirmation | 11 | 0 | 84 | 5 | 100% | 68.75% |
| Replication | 12 | 0 | 84 | 4 | 100% | 75% |
| Transfer | 10 | 5 | 79 | 6 | 66.67% | 62.50% |

Transfer had 5.95% pair false positives, 37.5% false negatives, 10 abstaining groups and four no-answer injections. The minimums are 90% precision and 65% recall. The limits are 5% pair false positives and zero no-answer injections. All five corpora are development evidence.

## Reproduce and inspect

From `mobile/ios`, run:

```sh
python3 benchmarks/diagnose-transfer.py audit/confirmation-b12l4jl7/transfer-recovery
python3 benchmarks/native-research.py --transfer-evidence audit/confirmation-b12l4jl7/transfer-recovery
python3 benchmarks/test-native-research.py
```

The first command requires only saved evidence and Python. It executes the frozen scorer and reports every mislabeled selection, original synthetic question and note, pointwise result, exact saved quote, verifier result, scorer token overlap, outcome and earliest observable error. The upper bound on recall is the fraction of relevant notes approved by pointwise classification, assuming perfect downstream selection. An approved wrong note traces to pointwise over-approval, with later stages allowing it to propagate. Assign semantic causes such as ownership, negation, timing or missing qualifiers only after examining the row and quote. A missing quote is reported separately from an observed valid quote that failed verification.

The suite writes the baseline trace first. It compiles a benchmark-only Apple worker and runs these experiments:

| Experiment | Method | Primary comparison |
| --- | --- | --- |
| query, memory | Guided exact-span decomposition | Supported output spans per proposed field |
| pair | Typed alignment per dimension plus literal quote | Selection accuracy and abstention |
| extract | Exact answer inside a literal supporting span | Selection accuracy and answer evidence |
| compare | Joint comparison in both orders with agreement | Selection accuracy and order agreement |
| structured-pair | Pair assessment with cached, validated query and note attributes | Change from pair alone |
| native-prefilter | Natural Language lemmas and sentence vectors, Accelerate dot products, top two with extractive verification | Shortlist recall and saved model calls relative to extract |
| indexed-pair | Cached native shortlist and structured assessment | Change from structured-pair without a shortlist |

The process stores per-input verdicts and attempt history atomically. Only synthetic text and prompts enter model requests. Use `--output` for a distinct run, `--experiments` to choose experiments, and `--max-calls`, `--seconds` and `--attempts` for budgets. The default permits 700 worker launches and two attempts per input, with a 60-second process timeout. A valid abstention is terminal. Explicit rate limits and timeouts are retryable. Unavailable models, guardrails and unknown failures remain incomplete. Reports show per-call timing, cache hits, model calls, precision, recall, F1 and rejection reasons. Cold trials use distinct output directories, while repeated runs in the same directory measure cache reuse.

## Measurement and readiness

Use the same corpus, worker commit, OS revision, device configuration and resource limits for comparisons. Independently authored acceptance cases need frozen query, note and answer labels before running new candidates. Add per-field gold spans and attribution, timing and negation labels to score semantic correctness separately from span validity. Score exact extracted answers against independently reviewed references. For paired ablations compare pair versus structured-pair, extract versus native-prefilter and structured-pair versus indexed-pair, holding model settings constant. Compare model calls per group and cold p50/p95 latency. Repeat cold trials and report variability. Test shortlists at 10, 100, 1,000 and 10,000 notes before proposing a durable index. Only measured independent improvements qualify for an ensemble.

Source uses the Apple on-device default model, Natural Language and Accelerate. The Mac worker is separate from the core package and uses the same greedy initializer as the existing worker. Check supported SDK and runtime availability in native builds. Foundation Models needs OS availability and a model availability check before any shared layer is adopted on iOS. Embeddings can be unavailable for the requested language. The shortlist reports its embedding revision and can use lemma overlap when the model is unavailable. SQLite FTS and durable ingestion are separate experiments. The present cache only persists synthetic research records. Original memory and production stores are outside its scope.

Local deterministic tests cover invalid spans, uncertain typed alignment, candidate index remapping, label isolation, retry reuse and recall ceiling. Live Apple worker compilation, attribute accuracy, independent validation and scalability are pending. For physical iPhone work, use an opt-in synthetic diagnostic target that calls the same experiment functions. Record commit, device, OS, model availability and runtime metrics. Pair results with direct Apple inference, guided generation and OpenJarvis pipeline tests, with memory and tools independently denied. Include cancellation, model unavailability, repeated requests and interruption recovery. Keep signed-device activation and production storage gates in place.

The benchmark worker defines a candidate failure vocabulary. A separately reviewed shared inference abstraction should adopt it after Mac verification. Orchestration, Calendar and Reminders, explicit approvals, durable action checkpoints and task activity can develop from the integration branch independently. Experimental retrieval and SQLite production activation remain gated.
