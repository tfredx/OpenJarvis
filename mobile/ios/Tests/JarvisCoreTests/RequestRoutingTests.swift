import XCTest
@testable import JarvisCore

private actor RoutingScript: Intelligence {
    private var decisions: [Decision]
    private(set) var prompts: [String] = []
    init(_ decisions: [Decision]) { self.decisions = decisions }
    func decide(prompt: String) async throws -> Decision {
        prompts.append(prompt)
        guard !decisions.isEmpty else { throw AgentError.invalidDecision }
        return decisions.removeFirst()
    }
}

@MainActor final class RequestRoutingTests: XCTestCase {
    private func path() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("state.json")
    }

    func testBatteryRejectsObservedSearchThenEchoSequence() async throws {
        let engine = RoutingScript([
            .init("reply", "Water starts germination."),
            .init("search_memory", "battery"), .init("reply", "Memory matches:"),
            .init("reply", "A battery converts chemical energy into electrical energy.")
        ])
        let agent = try Agent(engine: engine, file: path())
        _ = try await agent.start("Describe germination.")
        let result = try await agent.start("Explain how a battery works.")
        let trace = await agent.executionTrace()
        let prompts = await engine.prompts
        XCTAssertEqual(trace?.route, .direct)
        XCTAssertEqual(trace?.modelActions, ["search_memory", "reply", "reply"])
        XCTAssertEqual(trace?.reads, [])
        XCTAssertEqual(trace?.toolOutputEchoesRejected, 1)
        XCTAssertFalse(prompts[1].contains("Water starts germination"))
        XCTAssertFalse(result.messages.contains { $0.role == "tool" })
        XCTAssertEqual(result.messages.last?.text, "A battery converts chemical energy into electrical energy.")
        XCTAssertEqual(result.status, .complete)
    }

    func testGeneralAndCreativeRequestsOfferReplyOnly() async throws {
        let inputs = ["What is a seed?", "Describe the process of germination.", "Explain gravity.",
                      "Can you explain how to cook rice?", "Write a bedtime story.", "Explain why 9 times 8 is 72."]
        let agent = try Agent(engine: Scripted([]), file: path())
        for input in inputs {
            let context = try await agent.upstreamContext(for: input)
            XCTAssertEqual(context.tools, ["reply"], input)
            XCTAssertTrue(context.memoryResults.isEmpty, input)
        }
    }

    func testFollowUpUsesDialogue() async throws {
        let engine = RoutingScript([.init("reply", "The root appears first."), .init("reply", "It absorbs water.")])
        let agent = try Agent(engine: engine, file: path())
        _ = try await agent.start("What happens first in germination?")
        let result = try await agent.start("Explain that.")
        let prompts = await engine.prompts
        XCTAssertTrue(prompts[1].contains("The root appears first."))
        XCTAssertEqual(result.messages.last?.text, "It absorbs water.")
        let trace = await agent.executionTrace()
        XCTAssertEqual(trace?.route, .continuation)
    }

    func testEmptyPersonalMemorySearchProducesHonestAnswerWithoutSecondCall() async throws {
        let agent = try Agent(engine: Scripted([.init("search_memory", "favorite color")]), file: path())
        let result = try await agent.run(input: "What is my favorite color?", context: nil)
        let trace = await agent.executionTrace()
        XCTAssertEqual(result.content, "I couldn’t find a saved memory that answers that.")
        XCTAssertEqual(trace?.reads.first?.count, 0)
        XCTAssertEqual(trace?.modelCalls, 1)
        XCTAssertEqual(result.toolResults.first?.metadata["result"],
                       .object(["tool": .string("search_memory"), "status": .string("no_matches"), "items": .array([])]))
    }

    func testPersonalReadIsSearchedOnceAndCanReportRequestedNote() async throws {
        let engine = RoutingScript([.init("save_memory", "Favorite color is blue."),
                                    .init("reply", "Saved."), .init("search_memory", "favorite color"),
                                    .init("search_memory", "favorite color"),
                                    .init("reply", "Favorite color is blue.")])
        let agent = try Agent(engine: engine, file: path())
        _ = try await agent.start("Remember my favorite color")
        _ = try await agent.approve(true)
        let result = try await agent.run(input: "Show my saved notes about my favorite color.", context: nil)
        let prompts = await engine.prompts
        XCTAssertTrue(prompts[3].contains("Favorite color is blue."))
        XCTAssertFalse(prompts[3].contains("Memory search found"))
        XCTAssertEqual(result.toolResults.map(\.toolName), ["search_memory"])
        XCTAssertEqual(result.content, "Favorite color is blue.")
    }
}
