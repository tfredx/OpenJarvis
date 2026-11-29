# Conversation inference comparison

## Evidence and source inspection

The owner reported substantive battery explanations on the routing build associated with `0d4e67d8`. A later Horizon thread retained the name, engine count and captain suggestions. The story, crew correction and battery prompts returned refusals marked complete. The crew recap remained at seven. The installed source SHA for that session is unverified. In the installed app, read Settings → Build → Source commit or export the original inference report from that same binary if it is still installed.

Source comparison with `90728f57` shows the Apple provider still used a fresh on-device session, the same system instruction, JSON decoding and default generation options. The newer path retained prior dialogue in a whole-message window (up to 32 messages and 5,000 encoded bytes), introduced deterministic execution obligations and added instrumentation. Both source revisions can accept a syntactically valid structured reply containing refusal text as completed. The latest structured error path instead marks a thrown generation error failed. This distinguishes a possible text-level refusal from a thrown framework error. Neither the generated payload, the actual refusal wording nor the original native error is available. Which mechanism produced the observed replies remains open.

## Diagnostic implementation

The signed diagnostic configuration opts into plain Apple Foundation Models responses for reply-only tasks. JarvisCore restores ordered same-thread user and assistant messages from persisted state through the existing conversation bridge. Current requests remain separate and intact. Earlier tool or system output is excluded. Established explicit deny behavior suppresses thread history. In the plain path, generated text leaves the task as **Response generated**. SDK refusals and guardrail interruptions leave it as **Model declined**, with separate diagnostic causes and no fallback or retry. Empty replies and internal statuses fail validation. A natural-language reply may still be wrong, request clarification, or decline in generated text. Human scoring of synthetic outputs determines those semantic outcomes.

Authorized clock and memory operations retain their structured or deterministic execution contracts. An ordinary revision uses plain dialogue; the provider prioritizes newer explicit user corrections and distinguishes alternatives from decisions. There are no fixture-specific production rules. Persisted history and authorization are shared. The production configuration continues using structured inference, and the experimental retrieval path stays inactive. The original native embedding threshold regression remains the only eligible development build exception.

## On-device comparison

Run **Settings → Device diagnostics → Run conversation comparison**. Enable **Include synthetic replies and context** before starting to export the exact generated text, including raw structured payloads that fail to decode. Standard exports omit the text. This probes fixed synthetic requests and never reads the active conversation or saved memory.

| Arm | Model input and output | Diagnostic comparison |
| --- | --- | --- |
| A | Natural language, fresh session, no prior dialogue | Plain generation control |
| B | Natural language with ordered role-tagged history serialized as JSON | Compare with A for history and with C for representation |
| C | Natural language in an Apple session rehydrated from equivalent prompt and response entries | Compare with B for native transcript handling |
| D | Existing structured request, fresh session, latest user turn only | Compare with E for history under agent instructions |
| E | Existing structured request and eligible prior dialogue, fresh session | Full structured control |
| F | Same structured envelope as E with reduced request instructions | Compare with E for instruction load |

Each arm uses the same local default model and default sampling, one sequential call per case if the model is available, with rotating arm order and no retries. Two seven-turn fixtures yield 84 observations. Fixed reference replies hold earlier dialogue constant. The Horizon references include a successful story and correction to avoid propagating a prior error into later comparisons. The live manual acceptance sequence measures propagation through actual generated replies. The Lighthouse fixture separately checks an explicitly selected name, a setting correction, an unrelated explanation and a viewpoint revision.

The export includes build SHA, OS, device, model availability, history counts, omissions, context bytes, full-probe elapsed time, attempted calls and sanitized errors. Stop early with Cancel and share the available rows. Run in the foreground. The caller counts attempts, including requests aborted during generation, and excludes known pre-generation failures. Latency includes local context assembly and decoding. Small samples and default sampling warrant repeating on the same device before treating differences as stable.

For each fixture and arm, grade instruction following, relevance, required facts and whether an answer is substantive, a revision, a clarification, a textual refusal or incorrect. Score generated text separately from typed refusals, guardrail errors, context exhaustion, rate limits and malformed decisions. Battery grading requires the chemical-to-electrical explanation to stand on its own after the topic change. Horizon grading requires nine crew after the correction, four engines and no invented selection of a captain. Lighthouse grading requires three windows and Fern after explicit selection. Compare counts and median/tail latency by arm. A finish with ungraded responses does not establish functional success.

## Signed device release checklist

1. Use the dedicated diagnostic lane on the exact PR commit. It requires all 111 XCTest cases to run and permits only the exact documented threshold failure with owner authorization. It retains the Rust bridge, simulator and device compilation, signed SHA verification and existing normal release gates.
2. Verify build 8 and the full source SHA in Settings. Disconnect the Mac, enable Airplane Mode and disable Wi-Fi. Leave Apple model assets enabled. Run the original eight probes and the combined A–F comparison twice if time permits. Share the synthetic reports.
3. In a fresh chat, run the full Horizon sequence, ask for the battery explanation both here and in a separate empty thread, and verify the second thread has no Horizon facts. Force quit/relaunch and verify the corrected crew size on return. Repeat a separate fixture with a selected name. Verify explicit tool and memory denial strips prior dialogue as specified.
4. Confirm an explicit memory write awaits approval, declined writes do not persist, and successful approved writes persist and recall in the same thread. Check localized current time against the device clock. Inspect Activity for **Response generated**, **Model declined**, pending approval and verified action outcomes.
5. Record case outcomes before promotion. A build with unresolved ordinary explanation or revision failures stays diagnostic. Native SDK compilation, model quality, signing, installation and physical offline performance require Apple hardware. Physical comparison results are pending for this increment.
