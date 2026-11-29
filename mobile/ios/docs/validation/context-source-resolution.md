# Context-source resolution

The owner reported substantive battery explanations, Horizon and Captain Vega, crew correction from seven to nine, creative continuation, topic switching and native time. After restart, the compound question beginning “What is my spaceship called” returned “I couldn’t establish that from your saved memories.” Subsequent explicit thread requests and a narrative continuation recovered the established and corrected details. The original phone execution trace is unavailable. On PR #39 baseline `2bbd2b7b92f03954afdf5260160704c9547c4f8c`, the new portable replay produced that exact response and failed each of the three expected facts. Source inspection shows it treated the entire question as one exact saved-memory key, with a terminal miss before conversational inference. The regression validates the mechanism on that source; it does not establish the unrecorded original device trace.

| Request | Allowed evidence |
| --- | --- |
| Ordinary contextual prompts | Bounded active-thread dialogue through the existing plain response path on the diagnostic build. |
| Implicit personal recall | Prefer a matching user-stated fact from the thread. For references or compound questions the conversational model selects exact excerpts from eligible user statements, and Swift verifies their source before display. An authorized exact saved fact is a fallback when the thread supplies no answer. |
| Explicit saved-memory inspection | Authorized saved facts only. The structured search path and existing lookup limits apply. No prior conversation is supplied for this route. |
| Named saved-memory denial | Saves and saved-memory reads are blocked. If prior dialogue is otherwise allowed, only eligible user messages supply history, since old assistant replies can include saved results without recorded provenance. |
| No tools | All tools and saved access are blocked. The legacy default also withholds history. A positively scoped thread, or a request that explicitly distinguishes saved memory and tools, can use allowed active-thread dialogue. |
| No memory or prior context | Broad memory denial still blocks saved memory and prior dialogue. A specific prior-context denial always blocks dialogue and does not itself deny an explicitly authorized saved read. |
| Separate conversations | Evidence remains scoped to the active session. |

Selected excerpts are displayed as quotes, with no model-written personal fact added. Invented, malformed and unsupported excerpts abstain. The model still selects the relevant quotes and must distinguish corrections from superseded text; exact source validation establishes provenance rather than relevance. Compound recall is limited to supported excerpts and does not merge unverified model-written facts with multiple notes. Historical assistant-only statements and suggestions cannot be used as personal recall evidence. Normal writing, planning and calculations can still use earlier assistant replies within the authorized dialogue window.

The diagnostic Activity tab shows the latest route, response source, prior-dialogue indicator, read operations and model-call count. An exact saved-note lookup is recorded as a `search_memory` read even when Swift resolves it directly. The trace is in memory, resets on session change or relaunch, and contains no query, reply or note text. It can establish the execution path on the next device run. It cannot recover the original turn.

## Verification and next device run

- Baseline scripted replay on Linux Swift 6.2.3, one test and three failed assertions. The returned string matched the reported saved-memory fallback.
- Corrective run on Linux Swift 6.2.3 completed 115 XCTest cases with zero failures. The three Python diagnostic-gate fixtures, shell packaging fixtures, diagnostic SwiftUI source parse and whitespace checks also passed. This was a portable run.
- The corrective tests exercise restored Horizon recall, an independent fictional project, planning, writing and calculation, a corrected preference conflicting with a saved note, explicit saved searches, empty and unavailable data, isolated sessions, all source denials, and invented or partial-token excerpts. Signing, Apple language-model behavior and the device Activity view require the phone.
- On build 9, ask the original compound question after force quit and relaunch. Expect Horizon, Captain Vega and nine crew. Check **Activity → Execution trace** for `threadExcerpts`, prior dialogue supplied and no read operations. Repeat with the explicit saved-memory/tools restriction, a broad memory denial, a prior-context denial, and in a fresh conversation. Check explicit saved recall and authoritative time separately. Recheck the battery explanation and narrative continuation.
- Keep the signed diagnostic lane, Rust bridge and upstream pin `556ddf32456bdf5c40195714a3385b339b5f98f9`. This increment adds no dependency, storage schema, model weights or network requirement. Production semantic retrieval, the original native embedding assertion and normal CI and release gates are unchanged. Use the existing approval prompt only when the exact documented native assertion is the sole failure.

The owner also observed literal Markdown, reversed anode and cathode polarity in battery explanations, and repeated story excerpts during continuation. This patch targets context source selection.
