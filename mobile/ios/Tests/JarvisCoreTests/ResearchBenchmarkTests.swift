import Foundation
import XCTest
@testable import JarvisCore

final class ResearchBenchmarkTests: XCTestCase {
    func testLiteralEvidenceRejectsFabricatedSpanAndUnknownAlignment() {
        var result = ["evidence": "blue door", "subject": "match", "entity": "match",
                      "relationship": "match", "answerType": "match", "temporal": "notApplicable",
                      "qualifier": "notApplicable", "negation": "notApplicable", "ownership": "notApplicable"]
        XCTAssertTrue(ResearchBenchmark.supportsPair(result, note: "Use the blue door."))
        XCTAssertFalse(ResearchBenchmark.supportsPair(result, note: "Use the red door."))
        result["temporal"] = "unknown"
        XCTAssertFalse(ResearchBenchmark.supportsPair(result, note: "Use the blue door."))
    }

    func testValidAbstentionAndPerQueryBudget() async throws {
        let ids = try ResearchBenchmark.caseIDs()
        XCTAssertEqual(ids.count, 25)
        let id = try XCTUnwrap(ids.first)
        let result = try await ResearchBenchmark.measure(id, using: .extract, budget: 1) { mode, data in
            guard mode == "extract",
                  let request = try JSONSerialization.jsonObject(with: data) as? [String: String],
                  Set(request.keys) == ["question", "note"] else {
                throw ResearchFailure.invalidConfiguration
            }
            return Data(#"{"answerable":false,"answer":"","evidence":""}"#.utf8)
        }
        XCTAssertEqual(result.modelCalls, 1)
        XCTAssertEqual(result.failure, .budget)
        XCTAssertEqual(result.falseNegatives, 0)
    }

    func testInvalidShortlistDoesNotCallModel() async throws {
        let id = try XCTUnwrap(ResearchBenchmark.caseIDs().first)
        let row = try await ResearchBenchmark.measure(id, using: .indexedPair, budget: 12) { mode, _ in
            guard mode == "shortlist" else { throw ResearchFailure.invalidConfiguration }
            return Data(#"{"indices":[0,0]}"#.utf8)
        }
        XCTAssertEqual(row.failure, .structuredGeneration)
        XCTAssertEqual(row.modelCalls, 0)
    }
}
