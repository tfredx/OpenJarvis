import XCTest
@testable import JarvisCore

private actor ContextScript: Intelligence {
    private(set) var prompt = ""
    func decide(prompt: String) async throws -> Decision {
        self.prompt = prompt
        return .init("reply", "Here is my response.")
    }
}

@MainActor final class ConversationContractTests: XCTestCase {
    private func path() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
    }

    func testDefaultThreadContextSurvivesRestartBeyondSixMessages() async throws {
        let file = path()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let first = try Agent(engine: ContextScript(), file: file)
        for input in ["My fictional dog is named Atlas.", "Write a story about him.", "Make the ending happier.", "Explain gravity."] {
            _ = try await first.start(input)
        }
        let engine = ContextScript()
        let reopened = try Agent(engine: engine, file: file)
        _ = try await reopened.start("What is the dog’s name?")
        let prompt = await engine.prompt
        let trace = await reopened.executionTrace()
        XCTAssertTrue(prompt.contains("Atlas"))
        XCTAssertTrue(prompt.contains("Make the ending happier"))
        XCTAssertEqual(trace?.offeredActions, [["reply"]])
        XCTAssertEqual(trace?.contextMessages, [9])
    }

    func testWholeMessagesAndPrivacyBudget() throws {
        let long = String(repeating: "word ", count: 250)
        let prior = [Message("user", "Old fact"), Message("tool", "Private tool result"),
                     Message("assistant", long)]
        let current = [Message("user", "Explain that.")]
        let included = try ConversationContext.assemble(prior: prior[...], current: current,
                                                        mayReadPrior: true, bridge: SwiftConversationBridge())
        XCTAssertEqual(included.messages.map(\.content), ["Old fact", long, "Explain that."])
        let denied = try ConversationContext.assemble(prior: prior[...], current: current,
                                                      mayReadPrior: false, bridge: SwiftConversationBridge())
        XCTAssertEqual(denied.messages.map(\.content), ["Explain that."])
        let oversized = [Message("user", "Old"), Message("assistant", String(repeating: "x", count: 5_500))]
        let limited = try ConversationContext.assemble(prior: oversized[...], current: current,
                                                       mayReadPrior: true, bridge: SwiftConversationBridge())
        XCTAssertEqual(limited.messages.map(\.content), ["Explain that."])
        XCTAssertEqual(limited.omitted, 2)
    }

    func testSaturnSaveApprovalCorrectionRecallDeletionAndIsolation() async throws {
        let file = path()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let model = ContextScript()
        let first = try Agent(engine: model, file: file)
        let pending = try await first.start("Remember that my favorite planet is Saturn.")
        XCTAssertEqual(pending.status, .approval)
        XCTAssertEqual(pending.pending?.value, "my favorite planet is Saturn.")
        XCTAssertTrue(pending.notes.isEmpty)
        let reopened = try Agent(engine: model, file: file)
        let approved = try await reopened.approve(true)
        XCTAssertEqual(approved.notes.map(\.text), ["my favorite planet is Saturn."])
        let restored = try Agent(engine: model, file: file)
        let recall = try await restored.start("What is my favorite planet?")
        XCTAssertEqual(recall.messages.last?.text, "Saturn.")
        _ = try await restored.start("Update my favorite planet to Jupiter.")
        let corrected = try await restored.approve(true)
        XCTAssertEqual(corrected.notes.map(\.text), ["my favorite planet is Jupiter."])
        let updated = try await restored.start("What is my favorite planet?")
        XCTAssertEqual(updated.messages.last?.text, "Jupiter.")
        _ = try await restored.deleteMemory(corrected.notes[0].id)
        let afterDelete = try await restored.start("What is my favorite planet?")
        XCTAssertTrue(afterDelete.notes.isEmpty)
        XCTAssertTrue(afterDelete.messages.last?.text.contains("couldn’t establish") == true)
        let other = try Agent(engine: model, file: file.deletingLastPathComponent().appendingPathComponent("other.json"))
        let isolated = try await other.start("What is my favorite planet?")
        XCTAssertTrue(isolated.messages.last?.text.contains("couldn’t establish") == true)
        let modelPrompt = await model.prompt
        XCTAssertTrue(modelPrompt.isEmpty)
    }

    func testReplyCannotCompleteAmbiguousWrite() async throws {
        let file = path()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let agent = try Agent(engine: Scripted([.init("reply", "Saved!")]), file: file)
        let result = try await agent.start("Remember this.")
        XCTAssertEqual(result.status, .cancelled)
        XCTAssertTrue(result.notes.isEmpty)
        XCTAssertEqual(result.messages.last?.text, "What exact fact would you like me to save?")
    }

    func testModelCannotSubstituteAnEstimatedClock() async throws {
        let file = path()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let agent = try Agent(engine: Scripted([.init("reply", "It is probably lunchtime.")]), file: file)
        let result = try await agent.run(input: "What time is it?", context: nil)
        XCTAssertTrue(result.content.hasPrefix("The local time is "))
        XCTAssertNotNil(ISO8601DateFormatter().date(from: result.toolResults.first?.content ?? ""))
        let trace = await agent.executionTrace()
        XCTAssertEqual(trace?.fulfilledObligation, "authoritativeClock")
    }
}
