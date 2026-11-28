import XCTest
@testable import JarvisCore

final class ResearchShortlistTests: XCTestCase {
    func testCosinePlusLexicalCoverageSelectsTopTwo() {
        let vectors: [String: [Double]] = [
            "aligned": [3, 4], "opposite": [-3, -4], "partial": [4, 0], "mixed": [4, 3]
        ]
        let terms: [String: Set<String>] = [
            "aligned": [], "opposite": ["seed", "root"], "partial": ["seed"], "mixed": ["root"]
        ]
        let indices = ResearchShortlist.topIndices(
            queryTerms: ["seed", "root"], queryVector: [3, 4],
            notes: ["aligned", "opposite", "partial", "mixed"],
            termsForNote: { terms[$0, default: []] }, vectorForNote: { vectors[$0] }
        )
        // Scores are 1.00, 0.00, 1.10 and 1.46 respectively.
        XCTAssertEqual(indices, [3, 2])
    }

    func testEqualScoresKeepInputOrder() {
        let indices = ResearchShortlist.topIndices(
            queryTerms: ["seed"], queryVector: [1, 0], notes: ["first", "second", "third"],
            termsForNote: { _ in ["seed"] }, vectorForNote: { _ in [1, 0] }
        )
        XCTAssertEqual(indices, [0, 1])
    }

    func testEmptyAndSingletonCollections() {
        let empty = ResearchShortlist.topIndices(
            queryTerms: [], queryVector: nil, notes: [],
            termsForNote: { _ in XCTFail("Empty notes have no terms to collect"); return [] },
            vectorForNote: { _ in XCTFail("Empty notes have no vectors to collect"); return nil }
        )
        XCTAssertEqual(empty, [])
        let single = ResearchShortlist.topIndices(
            queryTerms: [], queryVector: nil, notes: ["seed"],
            termsForNote: { _ in ["seed"] }, vectorForNote: { _ in nil }
        )
        XCTAssertEqual(single, [0])
    }

    func testMissingQueryEmbeddingUsesLexicalCoverageOnly() {
        let terms: [String: Set<String>] = ["battery": [], "seed": ["seed"], "both": ["seed", "root"]]
        let indices = ResearchShortlist.topIndices(
            queryTerms: ["seed", "root"], queryVector: nil, notes: ["battery", "seed", "both"],
            termsForNote: { terms[$0, default: []] },
            vectorForNote: { _ in
                XCTFail("Missing query embedding should bypass note embedding")
                return nil
            }
        )
        XCTAssertEqual(indices, [2, 1])
    }

    func testMissingInvalidAndZeroNoteVectorsUseLexicalCoverage() {
        let vectors: [String: [Double]] = ["wrong-size": [1, 0, 0], "zero": [0, 0], "valid": [1, 0]]
        let terms: [String: Set<String>] = [
            "missing": ["seed"], "wrong-size": [], "zero": ["seed", "root"], "valid": ["root"]
        ]
        let indices = ResearchShortlist.topIndices(
            queryTerms: ["seed", "root"], queryVector: [1, 0],
            notes: ["missing", "wrong-size", "zero", "valid"],
            termsForNote: { terms[$0, default: []] }, vectorForNote: { vectors[$0] }
        )
        XCTAssertEqual(indices, [3, 2])
    }

    func testZeroAndEmptyQueryVectorsUseLexicalCoverage() {
        for queryVector: [Double] in [[0, 0], []] {
            let indices = ResearchShortlist.topIndices(
                queryTerms: ["seed"], queryVector: queryVector, notes: ["other", "seed"],
                termsForNote: { [$0] }, vectorForNote: { _ in [1, 0] }
            )
            XCTAssertEqual(indices, [1, 0])
        }
    }
}
