# Conversation and execution contracts

## Owner evidence and root cause

At 0d4e67d8 the owner reported two substantive battery replies, a relevant but technically inaccurate rechargeable follow-up, a germination reply, a correct UTC clock reading, and inconsistent thread continuity. “Remember that my favorite planet is Saturn.” elicited an acknowledgment without approval or storage. Recall then failed. This supersedes the earlier battery status-echo observation for those two manual rechecks. It does not establish broad answer accuracy.

The direct route explicitly removed prior dialogue despite needing only to narrow tool access. The bridge payload also capped the window at six messages and clipped each message independently. Separately, the write route allowed a conversational reply to complete the task before any storage mutation. An isolated scripted test on the previous implementation reproduced completion with no pending approval and no saved Saturn note.

## Responsibilities

| Responsibility | Implementation |
| --- | --- |
| Context selection and bridge validation | ConversationContext assembles whole, ordered messages from the active snapshot. It excludes prior tool results and gates all prior dialogue independently of tool intent. |
| Intent and conversation dependency | ExecutionRoute determines the capability requested. The context manager retains eligible dialogue regardless of the route label. |
| Execution and response | ExecutionObligation plus Agent enforce evidence and approval before acknowledging completion. Existing typed read records, status echo checks, authorization and step limits remain in use. |
| Memory and checkpoints | The session repository and JSON snapshot remain authoritative. MemoryFact handles exact personal statements and explicit correction. The coordinator checks durable readback. |
| Native capability and inference | Existing Rust conversation/authorization bridge and native capability registry remain. AppleEngine continues using an on-device session for each decision. |
| Evidence | Schema 4 exports the source commit, model availability, selected route, context counts, omissions and assembly latency, model/tool actions, execution obligations and final provenance. Synthetic prompt and reply inspection is explicit. |

The initial window permits up to 32 messages subject to a 5,000-byte encoded dialogue budget. The latest request stays intact. Older messages enter in order as a recent suffix. An over-budget prior message stops the backfill. This leaves headroom for instructions, current tool evidence and the response. It is a conservative proxy rather than token measurement and omits rather than summarizes long history. The established explicit tool/memory-denial behavior excludes all prior dialogue. Separate threads use separate session snapshots.

Apple documents transcript accumulation, transcript rehydration and context limits. The current per-decision session reconstructs context from the persisted dialogue and keeps tool evidence separate. This limits privacy and restoration complexity. Profile actual token usage and compare fresh sessions with bounded and rehydrated transcripts on the phone before enabling rolling summaries. Preserve source roles, timestamps and user corrections in any future summary. No persistent native model session is required for the current implementation.

Literal personal save requests build an approval preview from the user's text with zero model calls. Approval atomically stores the note and records a deterministic confirmation. Decline ends cancelled without a write. A conversational acknowledgment to an ambiguous write prompts for clarification and cannot mark the write complete. Legacy free-form model proposals still require approval and are not independently validated for semantic correspondence. The supported explicit correction replaces matching structured notes in the same atomic approved save. Structured recall checks a unique approved session note or an explicitly stated thread fact. Conflicting values abstain. Other memory requests require authorized search evidence. The scope stays per conversation. Consider explicit app-wide sharing only with a separately reviewed access model. Deleting a saved note does not erase earlier chat text.

Authoritative time comes from the device clock and is displayed in the local locale. UTC remains in the tool evidence. Direct requests retain reply-only routing. Deterministic intent rules are still narrow. Guided classification, arbitrary tool-driven multi-step contracts, longer-history selection and summary policy need a comparative evaluation.

## Build and offline acceptance

The local diagnostic script preserves the full Swift suite and the existing one-assertion approval gate. The expected native count is 107. The original failed native embedding assertion, production CI, storage gates and PR #39 merge protections remain applicable.

Run the script from a clean tracked checkout. It generates the separate build 7 diagnostic project, checks the source SHA in the compiled app and opens Xcode for owner signing. Use `--install TEAM_ID DEVICE_ID` for automatic development signing and command-line installation after Xcode has an authenticated developer account and the device is paired and enabled for development. List device IDs with `xcrun devicectl list devices`. The command uses the approved gate before signing, verifies the signed app SHA and installs through CoreDevice. It does not publish a release.

1. Confirm the exported source SHA, version and OS. Disconnect the Mac, enable Airplane Mode and turn Wi-Fi off. Run both comparative reports.
2. Start a fresh thread with the Atlas story, revision and name sequence. Switch topics to batteries and back to Atlas. Force quit, reopen and ask for the dog's name. Check that another thread cannot supply the name. Repeat with explicit memory or tool denial.
3. Save Saturn. Verify preview text and check that denial leaves Memory empty. Reissue, approve, recall and relaunch before recalling again. Approve “Update my favorite planet to Jupiter.” Verify the old note is gone. Delete the replacement in Memory and verify recall abstains. Test cancellation before approval.
4. Ask what time it is. Verify localized presentation and time-source provenance. Repeat the battery and germination manual checks and test no tool status echoes. Export sanitized reports. Inspect exact synthetic contexts only through the opt-in toggle.
5. Compare assembly time, inference calls and reply latency. Run Instruments separately for peak memory, thermal trend and energy. No measured device resource result is available for this change.

Local portable tests cover restart beyond six messages, whole-message budgeting, isolation, Saturn lifecycle, ambiguous write clarification and authoritative time. Apple SDK validation, local code signing, CoreDevice installation and offline result quality remain pending.
