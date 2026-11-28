# Local diagnostic installation and retrieval validation

The owner ran commit `3e0c6bc5e7ec40084e0d633c4802c896224fc235` on Apple Silicon with Xcode 27.2 (27B52), Swift 6 and the macOS 27.2 SDK. JarvisCore compiled. XCTest completed 96 tests with 95 passes and one failure (zero unexpected). ResearchBenchmarkTests passed 3/3 and ResearchShortlistTests passed 6/6. The native setup stopped before bridge validation and device or simulator application compilation. No signed device installation resulted from that run.

## Separate contracts

| Contract | Evidence | Acceptance |
| --- | --- | --- |
| Native embedding characterization | Same germination and battery fixtures. Finite distances in the expected range and correct ordering. | Confirms local embedding behavior on that OS and language. |
| Production retrieval | Actual candidate discovery, relevance verification and context injection policy. | Keep the original regression and independent acceptance gates. A characterization pass supplies no production acceptance. |
| Local development diagnostics | Full Swift run, narrowly scoped and explicitly approved exception if needed, native bridge validation and both Apple target builds. | Installation only for collecting signed physical iPhone evidence. |

The original `NativeMemoryEmbeddingTests.testSentenceEmbeddingRanksSeedGerminationCloserThanBattery` remains at its original source location and preserves the threshold and assertions. For “How does germination proceed?”, the relevant fixture is “The sprouting process starts after hydration awakens an embryo.” The unrelated fixture is “A battery stores chemical energy and converts it into electrical energy.” Recorded framework distances are 1.0654124021530151 and 1.2653372287750244 respectively. The relative ranking passed and the relevant distance exceeded 0.45. PR #37 records the calibration and transfer evidence. PR #38 retains research comparisons. Neither supplies production acceptance.

## Proposed policy for review

Make native similarity an optional input to candidate discovery. Require evidence-based relevance verification and a separate authorization step before any memory can be injected. If the verified retrieval provider is unavailable, return no automatic context. Neither lexical overlap nor a semantic score alone authorizes injection. The basic assistant and independently authorized tools continue with an empty memory context. Allow explicit inspection and selection through the local memory UI, preserving stored notes and deletion. Treat any future model-initiated memory search as a candidate discovery action whose output is separately checked before entering the assistant context. Continue to enforce memory denial, tool denial and approval restrictions before reading or injecting data.

The proposed abstaining fallback would reduce automatic recall until a verified provider qualifies. Production activation requires policy review plus regression coverage for zero automatic injection with no provider, normal replies without retrieval, explicit selected access, denied memory and tool requests, storage accessibility, and unrelated candidates. This change set adds the development lane and characterization test. Production retrieval behavior remains subject to its current validation and policy review.

## Install and test on iPhone

1. From the PR #39 checkout, run `bash scripts/setup-ios-diagnostic.sh` in mobile/ios on the Mac. It runs the complete unfiltered Swift suite and stores output, exit status and environment under `audit/diagnostic.*`. The expected count is pinned in the diagnostic classifier and includes both Apple embedding cases.
2. If the exact known assertion is the sole failure, inspect the log and type **APPROVE DIAGNOSTIC** at the terminal prompt to authorize one local build. Any other failure, count, crash or incomplete log blocks the lane. The original assertion failure and approval remain in that run's evidence directory. The routine native and release paths do not use this exception.
3. The script validates the required Rust bridge and compiles unsigned Debug apps for iPhone and simulator. It opens the separate OpenJarvisDiagnostic project. In Xcode, select the OpenJarvisMobile Debug scheme, choose the owner's signing team, and use a unique diagnostic bundle ID if provisioning requires it. Select and trust the physical iPhone, enable Developer Mode as prompted, then Run. The app appears as Jarvis Diagnostics and displays an experimental build banner. The diagnostic bundle ID isolates its data from the normal build. See [DEVICE_INSTALL.md](../DEVICE_INSTALL.md) for signing prerequisites. Keep the build and its logs local.
4. After verifying model readiness, disconnect from the Mac, enable Airplane Mode and turn Wi-Fi off. Confirm cellular data is off. Run **Settings → Device diagnostics → Run local inference diagnostics** twice. Export both sanitized reports. Record device model, iOS version, checked-out commit, Xcode and whether each run was offline.
5. Compare direct and full-pipeline inference for basic generation, the process explanation, paraphrased and repeated requests, structured decision parsing, and explicit tool and memory denials. Check timing, context selection, approval state and terminal status. Use differences to localize the failing stage. The embedding assertion alone does not identify the cause of the phone failure.

The Debug research screen, bundled synthetic corpus, budget controls, checkpoints and sanitized export remain available in the diagnostic app. This lane has no release publication path. CI and production acceptance require the existing gates.
