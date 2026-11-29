import Foundation

public enum ResearchExperiment: String, Codable, CaseIterable, Sendable, Identifiable {
    case productionControl = "production-control"
    case query, memory, pair, extract, compare
    case structuredPair = "structured-pair"
    case nativePrefilter = "native-prefilter"
    case indexedPair = "indexed-pair"

    public var id: String { rawValue }
}

public struct ResearchObservation: Codable, Sendable {
    public let query: String
    public let truePositives: Int
    public let falsePositives: Int
    public let trueNegatives: Int
    public let falseNegatives: Int
    public let unanswerableInjection: Bool
    public let modelCalls: Int
    public let milliseconds: Int
    public let proposedSpans: Int
    public let literalSpans: Int
    public let orderAgreement: Bool?
    public let failure: ResearchFailure?
}

public enum ResearchBenchmark {
    public typealias Infer = @Sendable (String, Data) async throws -> Data

    private struct Group: Decodable, Sendable {
        struct Candidate: Decodable, Sendable {
            let id: String
            let text: String
            let relevant: Bool
        }
        let id: String
        let query: String
        let candidates: [Candidate]
    }

    private static func groups() throws -> [Group] {
        guard let url = Bundle.module.url(forResource: "retrieval-transfer", withExtension: "json") else {
            throw ResearchFailure.invalidConfiguration
        }
        return try JSONDecoder().decode([Group].self, from: Data(contentsOf: url))
    }

    public static let corpusID = "phase-ii-transfer-v1"
    public static func caseIDs() throws -> [String] { try groups().map(\.id) }

    private static let fields = ["subject", "entity", "relationship", "answerType", "temporal",
                                 "qualifier", "negation", "unresolvedReference"]
    private static let dimensions = fields.filter { $0 != "unresolvedReference" } + ["ownership"]

    static func containsSpan(_ value: Any?, in text: String) -> Bool {
        guard let value = value as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        return text.range(of: value, options: .literal) != nil
    }

    static func supportsPair(_ result: [String: Any], note: String) -> Bool {
        containsSpan(result["evidence"], in: note) && result["answerType"] as? String == "match"
            && dimensions.allSatisfy { ["match", "notApplicable"].contains(result[$0] as? String ?? "") }
    }

    public static func measure(_ id: String, using experiment: ResearchExperiment,
                               budget: Int, infer: Infer) async throws -> ResearchObservation {
        guard let group = try groups().first(where: { $0.id == id }), (1...32).contains(budget) else {
            throw ResearchFailure.invalidConfiguration
        }
        let clock = ContinuousClock()
        let start = clock.now
        var calls = 0
        var proposed = 0
        var literal = 0
        var agreement: Bool?
        var selected: Set<String> = []
        var failure: ResearchFailure?

        func ask(_ mode: String, _ payload: [String: Any]) async throws -> [String: Any] {
            let input = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            for attempt in 0..<2 {
                try Task.checkCancellation()
                if mode != "shortlist" {
                    guard calls < budget else { throw ResearchFailure.budget }
                    calls += 1
                }
                do {
                    let data = try await infer(mode, input)
                    try Task.checkCancellation()
                    guard let output = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                        throw ResearchFailure.structuredGeneration
                    }
                    return output
                } catch ResearchFailure.rateLimited where attempt == 0 {
                    try await Task.sleep(for: .seconds(1))
                }
            }
            throw ResearchFailure.rateLimited
        }

        func decompose(_ mode: String, _ text: String) async throws -> ([String: String], Bool) {
            let output = try await ask(mode, ["text": text])
            let values = fields.compactMap { field in
                (output[field] as? String).map { (field, $0) }
            }
            proposed += values.filter { !$0.1.isEmpty }.count
            let supported = values.filter { containsSpan($0.1, in: text) }
            literal += supported.count
            return (Dictionary(uniqueKeysWithValues: supported), output["needsClarification"] as? Bool == true)
        }

        func run() async throws -> Set<String> {
            var notes = group.candidates
            switch experiment {
            case .productionControl:
                let converted = notes.map { Note($0.text) }
                var ids: [UUID: String] = [:]
                for (note, candidate) in zip(converted, notes) {
                    ids[note.id] = candidate.id
                }
                let matcher = OnDeviceMemorySemanticMatcher()
                let ranked: [Note] = MemoryRetrieval.rank(query: group.query, notes: converted) { query, note in
                    matcher.distance(query: query, note: note)
                }
                let selectedIDs: [String] = ranked.prefix(3).compactMap { note in ids[note.id] }
                return Set(selectedIDs)
            case .query:
                _ = try await decompose("query", group.query)
                return []
            case .memory:
                for note in notes { _ = try await decompose("memory", note.text) }
                return []
            case .compare:
                func choose(_ ordered: [Group.Candidate]) async throws -> String? {
                    let output = try await ask("compare", ["question": group.query, "notes": ordered.map(\.text)])
                    guard let index = output["index"] as? Int, ordered.indices.contains(index),
                          containsSpan(output["evidence"], in: ordered[index].text) else { return nil }
                    return ordered[index].id
                }
                let forward = try await choose(notes)
                let reverse = try await choose(Array(notes.reversed()))
                agreement = forward == reverse
                if let forward, forward == reverse { return [forward] }
                return []
            default:
                break
            }

            if experiment == .nativePrefilter || experiment == .indexedPair {
                let ranking = try await ask("shortlist", ["question": group.query, "notes": notes.map(\.text)])
                guard let indices = ranking["indices"] as? [Int], indices.count == min(2, notes.count),
                      Set(indices).count == indices.count, indices.allSatisfy({ notes.indices.contains($0) }) else {
                    throw ResearchFailure.structuredGeneration
                }
                notes = indices.map { notes[$0] }
            }
            let structured = experiment == .structuredPair || experiment == .indexedPair
            let extract = experiment == .extract || experiment == .nativePrefilter
            var payload: [String: Any] = ["question": group.query]
            if structured {
                let (values, clarify) = try await decompose("query", group.query)
                if clarify { return [] }
                payload["queryFields"] = values
            }
            var approved: Set<String> = []
            for note in notes {
                payload["note"] = note.text
                if structured {
                    let (values, _) = try await decompose("memory", note.text)
                    payload["memoryFields"] = values
                }
                let result = try await ask(extract ? "extract" : "pair", payload)
                if extract {
                    if result["answerable"] as? Bool == true,
                       let evidence = result["evidence"] as? String, containsSpan(evidence, in: note.text),
                       containsSpan(result["answer"], in: evidence) {
                        approved.insert(note.id)
                    }
                } else if supportsPair(result, note: note.text) {
                    approved.insert(note.id)
                }
            }
            return approved.count == 1 ? approved : []
        }

        do { selected = try await run() }
        catch is CancellationError { throw CancellationError() }
        catch { failure = error as? ResearchFailure ?? .unknown }
        try Task.checkCancellation()

        let relevantIDs: [String] = group.candidates.filter { $0.relevant }.map { $0.id }
        let gold = Set(relevantIDs)
        let negativeCount = group.candidates.count - gold.count
        let auditOnly = experiment == .query || experiment == .memory
        let scored = failure == nil && !auditOnly
        let fp = selected.subtracting(gold).count
        let duration = start.duration(to: clock.now).components
        return ResearchObservation(query: id,
                                   truePositives: scored ? selected.intersection(gold).count : 0,
                                   falsePositives: scored ? fp : 0,
                                   trueNegatives: scored ? negativeCount - fp : 0,
                                   falseNegatives: scored ? gold.subtracting(selected).count : 0,
                                   unanswerableInjection: scored && gold.isEmpty && !selected.isEmpty,
                                   modelCalls: calls,
                                   milliseconds: Int(duration.seconds * 1_000 + duration.attoseconds / 1_000_000_000_000_000),
                                   proposedSpans: proposed, literalSpans: literal,
                                   orderAgreement: agreement, failure: failure)
    }
}
