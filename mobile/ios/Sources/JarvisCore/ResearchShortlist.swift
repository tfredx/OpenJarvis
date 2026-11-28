#if canImport(Accelerate)
import Accelerate
#endif

struct RankedCandidate {
    let index: Int
    let score: Double
}

enum ResearchShortlist {
    static func topIndices(
        queryTerms: Set<String>,
        queryVector: [Double]?,
        notes: [String],
        termsForNote: (String) -> Set<String>,
        vectorForNote: (String) -> [Double]?
    ) -> [Int] {
        let queryTermCount: Int = max(1, queryTerms.count)
        var ranked: [RankedCandidate] = []
        ranked.reserveCapacity(notes.count)

        for (index, note) in notes.enumerated() {
            let noteTerms: Set<String> = termsForNote(note)
            let overlapCount: Int = noteTerms.intersection(queryTerms).count
            let coverage: Double = Double(overlapCount) / Double(queryTermCount)
            let noteVector: [Double]? = queryVector == nil ? nil : vectorForNote(note)
            let similarity: Double = cosine(queryVector, noteVector)
            let score: Double = coverage + similarity
            ranked.append(RankedCandidate(index: index, score: score))
        }

        ranked.sort { (left: RankedCandidate, right: RankedCandidate) -> Bool in
            if left.score == right.score { return left.index < right.index }
            return left.score > right.score
        }
        return ranked.prefix(2).map { (candidate: RankedCandidate) -> Int in candidate.index }
    }

    private static func cosine(_ query: [Double]?, _ note: [Double]?) -> Double {
        guard let query, let note, !query.isEmpty, query.count == note.count else { return 0 }
        let querySquaredMagnitude: Double = dot(query, query)
        let noteSquaredMagnitude: Double = dot(note, note)
        let magnitudeProduct: Double = querySquaredMagnitude * noteSquaredMagnitude
        let normalization: Double = magnitudeProduct.squareRoot()
        guard normalization > 0, normalization.isFinite else { return 0 }
        let dotProduct: Double = dot(query, note)
        let similarity: Double = dotProduct / normalization
        return similarity.isFinite ? similarity : 0
    }

    private static func dot(_ left: [Double], _ right: [Double]) -> Double {
        #if canImport(Accelerate)
        var result: Double = 0
        let count: vDSP_Length = vDSP_Length(left.count)
        vDSP_dotprD(left, 1, right, 1, &result, count)
        return result
        #else
        var result: Double = 0
        for index in left.indices {
            result += left[index] * right[index]
        }
        return result
        #endif
    }
}
