# Standalone iPhone intelligence

The native agent runs on the iPhone. The Mac builds and signs development installs and provides an optional benchmark launcher. The runtime depends on the OS model assets, JarvisCore, the existing native bridge and local app storage. The app's production path continues to enforce explicit tool and memory denial. Its research surface is opt-in in Debug builds and uses the bundled phase II synthetic transfer corpus.

## Audit of PRs #37 and #38

PR #37's completed recovery, failed transfer result and original embedding regression belong in the validation record. The transfer recovered 100/100 pointwise and 62/62 grounded results. The frozen policy failed all four acceptance criteria with 10 true positives, 5 false positives, 79 true negatives and 6 false negatives. PR #38's Mac development runner is evidence infrastructure. Both PRs remain unmerged.

| Component | Classification | iPhone and Mac implementation |
| --- | --- | --- |
| StructuredRetrieval.swift Apple prompts and schemas | Directly reusable | Ported to JarvisCore AppleResearch |
| Swift worker command line, Darwin exit and file arguments | Platform adaptation | Mac SwiftPM launcher and iPhone SwiftUI both call JarvisCore |
| native-research.py runner and #37 recovery | Development-only | Historical replay and checkpoint format retained |
| Python decision policy in #38 | Incompatible with iPhone execution | Swift literal span, typed alignment, abstention and order agreement policies in ResearchBenchmark |
| Query and memory decomposition | Directly reusable | Same exact-span checks on both devices |
| Typed assessment and extractive verification | Directly reusable | Same evidence gates on both devices |
| Comparative reasoning | Directly reusable | Same forward and reverse order requirement |
| Native semantic shortlist | Directly reusable subject to framework availability | Natural Language lemmas and embeddings with Accelerate dot products |
| Benchmark persistence | Platform adaptation | iPhone saves observations atomically in its app sandbox with file protection and backup exclusion |
| Model failure handling | Platform adaptation | Shared sanitized categories and bounded per-query call budgets with one rate-limit retry |
| Binary or subprocess execution on iPhone | Incompatible | App calls Swift functions directly |

The frozen #37 and #38 numerical results remain replayable through their original tools and commits. The new shared Swift experiments port #38's prompts and selection rules. Full behavioral parity on paired Apple hardware remains to be measured. The new production-control experiment calls the shipping ranker directly on the same corpus, including its existing cutoff. The shared Swift runner recomputes an interrupted query and resumes from saved completed queries. The Mac launcher emits JSON observations for reporting and does not implement model or selection policy. The transfer corpus previously informed development and cannot provide independent acceptance.

## Signed diagnostic installation

Use the full Xcode 27 native build and signing procedure in [DEVICE_INSTALL.md](../DEVICE_INSTALL.md). From the checked-out PR head in mobile/ios run `./scripts/setup-ios.sh --native`. This preserves the Swift test and native/simulator build gates. If a required gate fails, capture its output and resolve it before relying on a validated build.

In Xcode choose the Debug OpenJarvisMobile scheme, select your development team under Signing & Capabilities, and set a unique bundle identifier if required. Connect and trust the iPhone, enable Developer Mode as prompted, select the physical device, and Run. Verify the upstream conversation bridge indicator and Apple Intelligence readiness. Provisioning and device selection require the owner's Mac and iPhone. A local Debug install is development evidence only.

## Physical iPhone batch

1. Record the checked-out SHA, exact iPhone model, iOS version, Xcode version and build. Launch with model assets installed, disconnect the Mac and enable Airplane Mode. Confirm Wi-Fi and cellular are off.
2. Open **Settings → Device diagnostics → Run local inference diagnostics**. Run the direct Apple and app-pipeline comparisons twice. Export each report. Inspect the seed explanation, repeated and paraphrased requests, denied tools and memory, unrelated memory, approval state and retained context. A direct pass paired with an agent failure narrows the investigation. Capture the reported stage before attributing the fault.
3. Open **Settings → Device diagnostics → On-device retrieval research**. Run production-control and extract, then the other candidates. Start with five queries and 12 model calls per query. Resume through the corpus. Cancel a query and confirm completed cases survive. Background or leave the screen during inference, relaunch and resume. The app cancels its current research task on loss of foreground. Expect resumption at the next incomplete query.
4. Share the sanitized research results and diagnostic reports. Record if the run was offline. Review precision, recall, no-answer injections, query timing, call counts and the exported thermal snapshot. Diagnostic output contains IDs and counts rather than personal notes, prompts or generated content. The original native embedding and production activation gates remain applicable.
5. Use separate controlled runs for peak memory, thermals over time, energy and 10/100/1,000/10,000-note scaling. Use Instruments for developer measurements and repeat the offline functional pass unplugged afterward. The in-app screen does not measure battery impact or peak memory.

Optional Mac comparison from mobile/ios runs the shared implementation with `swift run JarvisResearch production-control extract compare`. The app target is iOS 27. The portable Swift package retains iOS 18 and macOS 15 minimums and guards Apple generation by framework import, OS and model readiness.

## Standalone milestones

1. Reproduce direct versus full iPhone inference under offline conditions. Repair the failing stage and validate cancellation, denial and recovery with the signed build.
2. Validate current conversation and task persistence. Ship approved memory inspection and correction with verified deletion. Keep experimental retrieval and SQLite activation behind separate validation.
3. Activate scoped Calendar and Reminders only after permissions, preview, approval and physical validation. Exercise a complete briefing and an explicitly approved reminder without replaying an uncertain write.
4. Validate durable workflow resume and task activity on device. Require an independent frozen corpus and physical iPhone resource measurements before any experimental retrieval promotion.

Local validation consists of the build-script fixture suite, static checks, and corpus identity verification. Swift tests are present for the shared policy, budget, and malformed shortlist. Apple compilation, live inference, benchmark parity and unplugged operation are pending.

## Xcode 27.2 compile correction

The owner build at `735ca657` with Xcode 27.2 (27B52) stopped compiling JarvisCore at the shortlist expression. It reported a type-check timeout and an unresolved key path. The correction uses explicitly typed ranking entries, separate lexical and cosine arithmetic, and explicit index projection. Apple declares `NLEmbedding.vector(for:)` as `[Double]?`. The Accelerate call uses the documented double-precision `vDSP_dotprD` entry point. Calls through the native shortlist serialize embedding access, and the deterministic ranker accepts fixture vectors for regression testing. Missing, empty, mismatched or zero-magnitude vectors contribute zero cosine score. The top-two cutoff and input-order tie break are preserved.

Static review covered the package resource declaration, test target and bundled corpus, the Mac entry point, shared benchmark, Apple provider and Debug SwiftUI view. Structured response encoding now has an explicit await boundary. Benchmark rank, ID mapping and selection use simpler typed expressions, and the research view declares its main-actor isolation explicitly. Foundation Models remains availability-gated. The existing greedy initializer is preserved for this correction. Assess a `samplingMode:` migration separately across supported SDKs and repeat benchmark evidence before changing its configuration.

The owner's original attempt reached compilation only. All 95 portable tests passed on Linux with Swift 6.2.3, including six shortlist fixtures. The Apple Accelerate path uses the documented double-precision ABI and still requires Xcode execution. Apple regression tests, native app compilation and signed offline iPhone execution require fresh device-side validation. The original production sentence-embedding regression remains a separate gate.
