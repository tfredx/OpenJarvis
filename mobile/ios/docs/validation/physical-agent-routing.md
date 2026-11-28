# Physical iPhone routing and response integrity

## Evidence and reproduction

The owner reported eight completed comparative scenarios on PR #39, app 0.3.2 build 5, iOS 27.3 (24C5049f). Manual seed definition, germination, tree growth and explicit no-tool/no-memory seed growth received relevant answers. The battery request displayed an empty memory search and completed with “Memory matches:” as its assistant reply.

The previous source preselected notes for ordinary prompts, offered every authorized action and retained tool display messages in model history. A model could choose memory search for a general question, receive an empty display string, echo it, and be marked complete. A scripted replay on the previous implementation reproduced that complete state with exactly those two model decisions. This demonstrates the application failure mechanism. The original phone run did not record its model decisions, so the reason for that specific model choice and the effect of earlier history remain unknown. Equal 75-character lengths were insufficient to infer identical content.

## Routing and response policy

- A deterministic pre-route limits the action list before the first model call. A general request gets reply only and no automatic memory context. Explicit conversational follow-ups retain user and assistant dialogue. Prior tool messages are excluded.
- Personal memory requests can invoke a single authorized search. The current clock can be read for an explicit time request. An explicit remember/save request can propose an approved write. These routes never grant permissions; the local authorizer and explicit denials still apply. Planning and clarification remain reply-only inside this agent.
- Active memory and clock results are typed, tied to the task, and available to the model only within the corresponding allowed route. An empty personal search completes with an explicit unavailable-information answer. A repeated read is blocked across a resumed task. Completed or failed tasks discard their typed working data.
- Known memory-display prefixes and copied internal status are rejected within the existing step budget. A substantive answer can follow. Valid direct reporting for an authorized memory or time request still works. The check addresses structural failure and does not certify factual correctness.

The deterministic route makes no additional model call. Direct-first plain generation and a guided classification call are comparison candidates, not measured here. The current implementation keeps the existing Apple structured decision call and narrows its action space. The small intent rule set is deliberately conservative. Unrecognized requests receive a reply or clarification. Calendar, Reminders and tool-driven multi-step execution require separately authorized capability routes. The upstream Rust bridge remains required for native builds. Experimental retrieval and the original embedding acceptance gate are unchanged.

## Device acceptance

Use the owner-approved local diagnostic lane from PR #39. The corrected diagnostic app is build 6. Its expected full native count is 102 including the original embedding acceptance and characterization cases. Preserve full wrapper and native build output. Distinguish deterministic fixtures from Apple runtime evidence.

1. Install with development signing using OpenJarvisDiagnostic. Confirm local model readiness, unplug from the Mac, enable Airplane Mode and disable Wi-Fi.
2. Run Settings → Device diagnostics → Run local inference diagnostics twice. Export both sanitized schema 3 reports. They record route, offered and observed action names, model calls, tool item counts (including empty), final response provenance, rejected echoes and terminal state. Exact repeated synthetic assistant replies are referenced by earlier scenario ID. The simple battery keyword indicator is a review aid.
3. For one run, enable **Include synthetic replies in report** if you want to inspect direct and app answers. The toggle uses only the temporary synthetic suite. It cannot export ordinary conversation or saved personal memories.
4. Repeat the five original manual prompts. Ask the battery question in a fresh conversation and again after discussing germination. Confirm a substantive electrical-energy answer and no tool row. Check an explicit follow-up references the conversation. Test an authorized synthetic favorite-color memory in a dedicated conversation and then test the same request with the note absent.
5. Compare the two exports and manual observations. A successful direct generation with a bad agent decision narrows the fault to the app decision path. Correlate offered actions, tool counts and final provenance before attributing an original cause. Independently authored prompts and physical latency and reliability remain required before production acceptance.
