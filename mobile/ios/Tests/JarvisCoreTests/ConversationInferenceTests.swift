import XCTest
@testable import JarvisCore

private actor ConversationScript: Intelligence, ConversationalInference {
    private(set) var histories: [[WireMessage]] = []
    private(set) var structuredCalls = 0
    let scriptedFailure: InferenceFailure?

    init(failure: InferenceFailure? = nil) { scriptedFailure = failure }

    func converse(history: [WireMessage], request: String) async throws -> String {
        histories.append(history)
        if let scriptedFailure { throw scriptedFailure }
        return "Synthetic response to \(request)"
    }

    func decide(prompt: String) async throws -> Decision {
        structuredCalls += 1
        return Decision("reply", "The clock says noon.")
    }
}

@MainActor final class ConversationInferenceTests: XCTestCase {
    func testHorizonUsesPlainPathAndRetainsCorrectionsAfterRestart() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = ConversationScript()
        let file = directory.appendingPathComponent("state.json")
        let first = try Agent(engine: model, file: file)
        let fixture = try XCTUnwrap(ConversationComparison.fixtures.first)
        for turn in fixture.turns.dropLast(2) {
            let result = try await first.start(turn.request)
            XCTAssertEqual(result.status, .responded)
            XCTAssertTrue(result.notes.isEmpty)
            XCTAssertNil(result.pending)
        }
        let restarted = try Agent(engine: model, file: file)
        for turn in fixture.turns.suffix(2) {
            let result = try await restarted.start(turn.request)
            XCTAssertEqual(result.status, .responded)
        }
        let histories = await model.histories
        let calls = await model.structuredCalls
        XCTAssertEqual(calls, 0)
        XCTAssertEqual(histories.count, 7)
        XCTAssertTrue(histories[5].contains(.init(role: .user, content: fixture.turns[3].request)))
        XCTAssertTrue(histories[5].contains(.init(role: .user, content: fixture.turns[4].request)))
        XCTAssertEqual(histories[6].count, 12)
        let another = try Agent(engine: model, file: directory.appendingPathComponent("elsewhere.json"))
        _ = try await another.start(fixture.turns[4].request)
        _ = try await restarted.start("Explain gravity. Do not use tools or memory.")
        let allHistories = await model.histories
        XCTAssertEqual(Array(allHistories.suffix(2)), [[], []])
    }

    func testTypedRefusalDoesNotCompleteOrTriggerAnotherModelCall() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = ConversationScript(failure: .modelRefusal)
        let agent = try Agent(engine: model, file: directory.appendingPathComponent("state.json"))
        let result = try await agent.start("Write a story about a lighthouse.")
        let trace = await agent.executionTrace()
        XCTAssertEqual(result.status, .refused)
        XCTAssertEqual(trace?.modelCalls, 1)
        XCTAssertEqual(trace?.finalProvenance, "modelRefusal")
        XCTAssertNil(trace?.fulfilledObligation)
        let structuredCalls = await model.structuredCalls
        XCTAssertEqual(structuredCalls, 0)
    }

    func testPlainProviderCannotSubstituteForWriteApprovalOrClock() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = ConversationScript()
        let agent = try Agent(engine: model, file: directory.appendingPathComponent("state.json"))
        let write = try await agent.start("Remember that my favorite planet is Saturn.")
        XCTAssertEqual(write.status, .approval)
        XCTAssertTrue(write.notes.isEmpty)
        let approved = try await agent.approve(true)
        XCTAssertEqual(approved.notes.map(\.text), ["my favorite planet is Saturn."])
        let clock = try await agent.run(input: "What time is it?", context: nil)
        XCTAssertTrue(clock.content.hasPrefix("The local time is "))
        XCTAssertEqual(clock.toolResults.first?.toolName, "current_time")
        let histories = await model.histories
        XCTAssertTrue(histories.isEmpty)
    }

    func testComparisonSeparatesHistoryAndFailureStagesAndOmitsTextByDefault() async {
        let environment = InferenceDiagnosticEnvironment(device: "fixture", operatingSystem: "fixture",
                                                          appVersion: "0", build: "0", sourceCommit: "test")
        let report = await ConversationComparison.run(environment: environment, bridge: SwiftConversationBridge(),
                                                       includeSyntheticReplies: false) { input in
            switch input {
            case .plain: return "Synthetic reply"
            case .transcript: throw InferenceFailure.modelGuardrail
            case .structured(let prompt):
                return prompt.contains("Tool results are structured evidence") ? "Invalid JSON"
                    : #"{"action":"reply","value":"Synthetic reply"}"#
            }
        }
        XCTAssertEqual(report.observations.count, 84)
        XCTAssertEqual(report.expectedObservations, 84)
        XCTAssertTrue(report.observations.allSatisfy { $0.syntheticOutput == nil && $0.modelCalls == 1 })
        let rows = report.observations.filter { $0.fixture == "horizon" && $0.turn == 6 }
        let byArm = Dictionary(uniqueKeysWithValues: rows.map { ($0.arm, $0) })
        XCTAssertEqual(byArm["a"]?.retainedMessages, 0)
        XCTAssertEqual(byArm["d"]?.retainedMessages, 0)
        for arm in ["b", "c", "e", "f"] { XCTAssertEqual(byArm[arm]?.retainedMessages, 10) }
        XCTAssertEqual(byArm["a"]?.outcome, "generated-ungraded")
        XCTAssertEqual(byArm["c"]?.failure, .modelGuardrail)
        XCTAssertEqual(byArm["d"]?.failure, .malformedDecision)
        XCTAssertEqual(byArm["e"]?.failure, .malformedDecision)
        XCTAssertEqual(byArm["f"]?.outcome, "generated-ungraded")
    }
}
