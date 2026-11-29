import XCTest
@testable import JarvisCore

private struct NoSavedReads: ToolAuthorization {
    func permits(_ action: String) -> Bool { action != "search_memory" }
}

private actor ContextSourceScript: Intelligence, ConversationalInference {
    private(set) var histories: [[WireMessage]] = []
    private(set) var decisions = 0

    func decide(prompt: String) async throws -> Decision {
        decisions += 1
        return .init("search_memory", "favorite season")
    }

    func converse(history: [WireMessage], request: String) async throws -> String {
        histories.append(history)
        if request.contains("Find evidence") {
            if request.contains("What is my spaceship called") {
                return "1: Horizon\n2: Captain Vega\n3: nine crew members"
            }
            if request.contains("What is my project called") {
                return "1: Glass Orchard\n2: a rooftop greenhouse"
            }
            if request.contains("What is my locker number") {
                return "1: Box 17\n1: door code 4242"
            }
            return "NONE"
        }
        if request.contains("Multiply 14 by 3") { return "The result is 42." }
        if request.contains("What number did we calculate") && history.contains(where: { $0.content == "The result is 42." }) {
            return "We calculated 42."
        }
        if request.contains("Continue the rooftop story") && history.contains(where: { $0.content.contains("Glass Orchard") }) {
            return "Mira unlocked the rooftop greenhouse."
        }
        return "Acknowledged."
    }
}

@MainActor final class ContextSourceTests: XCTestCase {
    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    func testCompoundOwnerQuestionUsesThreadAfterRestart() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let model = ContextSourceScript()
        let first = try SessionCoordinator(root: root, engine: model)
        try await first.submit("Let's design a fictional spaceship called Horizon. It has seven crew members.")
        try await first.submit("Let's go with Captain Vega.")
        try await first.submit("Correct the ship to nine crew members.")
        let reopened = try SessionCoordinator(root: root, engine: model)
        let question = "What is my spaceship called, who commands it, and how many crew members does it have?"
        try await reopened.submit(question)
        let text = try XCTUnwrap(reopened.snapshot.messages.last?.text)
        XCTAssertTrue(text.contains("Horizon"), text)
        XCTAssertTrue(text.contains("Captain Vega"), text)
        XCTAssertTrue(text.contains("nine crew members"), text)
        XCTAssertFalse(text.contains("seven"), text)
        XCTAssertTrue(reopened.snapshot.notes.isEmpty)
        XCTAssertEqual(reopened.latestExecutionTrace?.finalProvenance, "threadExcerpts")
        XCTAssertEqual(reopened.latestExecutionTrace?.reads, [])
        let decisions = await model.decisions
        XCTAssertEqual(decisions, 0)
    }

    func testFictionalProjectPlanningEarlierCalculationAndWritingUsePlainContext() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let model = ContextSourceScript()
        let session = try SessionCoordinator(root: root, engine: model)
        try await session.submit("Let's call the fictional project Glass Orchard.")
        try await session.submit("For the plan, use a rooftop greenhouse.")
        try await session.submit("What is my project called, and where are we building it?")
        let grounded = try XCTUnwrap(session.snapshot.messages.last?.text)
        XCTAssertTrue(grounded.contains("Glass Orchard"))
        XCTAssertTrue(grounded.contains("a rooftop greenhouse"))
        try await session.submit("Multiply 14 by 3.")
        try await session.submit("What number did we calculate?")
        XCTAssertEqual(session.snapshot.messages.last?.text, "We calculated 42.")
        try await session.submit("Continue the rooftop story.")
        XCTAssertEqual(session.snapshot.messages.last?.text, "Mira unlocked the rooftop greenhouse.")
        XCTAssertEqual(session.latestExecutionTrace?.finalProvenance, "conversationModel")
        let decisions = await model.decisions
        XCTAssertEqual(decisions, 0)
    }

    func testLatestThreadFactTakesPrecedenceAndExplicitSavedReadStaysScoped() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = try SessionCoordinator(root: root, engine: ContextSourceScript())
        try await session.submit("Remember that my favorite season is spring.")
        try await session.approve(true)
        try await session.submit("My favorite season is autumn.")
        try await session.submit("Actually, my favorite season is winter.")
        try await session.submit("What is my favorite season?")
        XCTAssertEqual(session.snapshot.messages.last?.text, "winter.")
        XCTAssertEqual(session.latestExecutionTrace?.finalProvenance, "threadFact")
        XCTAssertEqual(session.latestExecutionTrace?.reads, [])
        try await session.submit("What is my favorite season from my saved memories?")
        XCTAssertEqual(session.snapshot.messages.last?.text, "spring.")
        XCTAssertEqual(session.latestExecutionTrace?.route, .personalMemory)
        XCTAssertEqual(session.latestExecutionTrace?.reads.first?.tool, "search_memory")
        XCTAssertFalse(try XCTUnwrap(session.latestExecutionTrace?.contextIncludesPriorDialogue))
        let restricted = try SessionCoordinator(root: root, engine: ContextSourceScript(), authorization: NoSavedReads())
        try await restricted.submit("What is my favorite season from my saved memories?")
        XCTAssertEqual(restricted.latestExecutionTrace?.finalProvenance, "permissionDenial")
        XCTAssertEqual(restricted.latestExecutionTrace?.reads, [])
    }

    func testScopedDenialsKeepAuthorizedUserHistoryAndSuppressSavedReads() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let model = ContextSourceScript()
        let session = try SessionCoordinator(root: root, engine: model)
        try await session.submit("Remember that my favorite season is spring.")
        try await session.approve(true)
        try await session.submit("What is my favorite season?")
        XCTAssertEqual(session.snapshot.messages.last?.text, "spring.")
        try await session.submit("My favorite season is winter.")
        try await session.submit("What is my favorite season? Do not search saved memories.")
        XCTAssertEqual(session.snapshot.messages.last?.text, "winter.")
        XCTAssertEqual(session.latestExecutionTrace?.reads, [])

        try await session.submit("What is my favorite season? Use this thread and no tools.")
        XCTAssertEqual(session.latestExecutionTrace?.offeredActions, [["reply"]])
        XCTAssertEqual(session.latestExecutionTrace?.reads, [])
        XCTAssertEqual(session.snapshot.messages.last?.text, "winter.")

        let combined = "What is my favorite season? Answer without searching saved memories or using tools."
        XCTAssertTrue(RequestToolPolicy.deniesTools(in: combined))
        XCTAssertTrue(RequestToolPolicy.deniesMemory(in: combined))
        try await session.submit(combined)
        XCTAssertEqual(session.snapshot.messages.last?.text, "winter.")
        XCTAssertEqual(session.latestExecutionTrace?.reads, [])

        try await session.submit("Explain my season change without searching saved memories or using tools.")
        let history = await model.histories.last
        XCTAssertTrue(history?.contains(.init(role: .user, content: "My favorite season is winter.")) == true)
        XCTAssertTrue(history?.allSatisfy { $0.role == .user && !$0.content.contains("spring") } == true)
        XCTAssertEqual(session.latestExecutionTrace?.reads, [])
    }

    func testBroadAndPriorDenialsAndConversationIsolationRemainEnforced() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let model = ContextSourceScript()
        let session = try SessionCoordinator(root: root, engine: model)
        try await session.submit("My favorite season is winter.")
        for restriction in [
            "No tools.", "Do not use memory.", "No prior conversation context.",
            "Use this thread but ignore earlier messages. No saved memories."
        ] {
            try await session.submit("What is my favorite season? " + restriction)
            XCTAssertEqual(session.latestExecutionTrace?.finalProvenance, "noContextEvidence")
            XCTAssertEqual(session.latestExecutionTrace?.reads, restriction.contains("No prior")
                ? [.init(tool: "search_memory", count: 0)] : [])
            XCTAssertFalse(try XCTUnwrap(session.latestExecutionTrace?.contextIncludesPriorDialogue))
        }
        try session.create(title: "Separate thread")
        XCTAssertNil(session.latestExecutionTrace)
        try await session.submit("What is my favorite season? Use this conversation.")
        XCTAssertEqual(session.latestExecutionTrace?.finalProvenance, "noContextEvidence")
        XCTAssertEqual(session.latestExecutionTrace?.reads, [])
        XCTAssertEqual(session.latestExecutionTrace?.modelCalls, 0)
    }

    func testUnavailableFactsAndAnInventedExcerptAbstain() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = try SessionCoordinator(root: root, engine: ContextSourceScript())
        try await session.submit("The prop reads Box 17.")
        try await session.submit("What is my locker number and door code?")
        XCTAssertEqual(session.latestExecutionTrace?.finalProvenance, "noContextEvidence")
        XCTAssertFalse(try XCTUnwrap(session.snapshot.messages.last?.text).contains("4242"))
        try await session.submit("Search my memory for my favorite season.")
        XCTAssertEqual(session.latestExecutionTrace?.reads.first?.count, 0)
        XCTAssertEqual(session.latestExecutionTrace?.finalProvenance, "noMemoryFallback")
        let recall = ThreadRecall(history: [.init(role: .user, content: "The current gate is B17."),
                                            .init(role: .assistant, content: "I guessed A42.")])
        XCTAssertEqual(recall.excerpts(from: "1: B17"), ["B17"])
        XCTAssertTrue(recall.excerpts(from: "1: B1").isEmpty)
        XCTAssertTrue(recall.excerpts(from: "2: A42").isEmpty)
        let uncertain = ThreadRecall(history: [.init(role: .user, content: "My gate might be B17.")])
        XCTAssertTrue(uncertain.excerpts(from: "1: B17").isEmpty)
        XCTAssertEqual(uncertain.excerpts(from: "1: My gate might be B17."), ["My gate might be B17."])
    }
}
