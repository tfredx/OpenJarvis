import Foundation

struct MemoryFact {
    let key: String
    let value: String

    static func parse(_ text: String, explicitlyPersonal: Bool = false) -> Self? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if explicitlyPersonal && !value.lowercased().hasPrefix("my ") { return nil }
        guard let range = value.range(of: " is ", options: [.caseInsensitive]), range.lowerBound > value.startIndex else {
            return nil
        }
        let subject = String(value[..<range.lowerBound])
        let fact = String(value[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = key(for: subject)
        guard !normalized.isEmpty, !fact.isEmpty else { return nil }
        return Self(key: normalized, value: fact)
    }

    static func key(for text: String) -> String {
        let value = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return (value.first == "my" ? value.dropFirst() : value[...]).joined(separator: " ")
    }

    static func recallKey(_ request: String) -> String? {
        let question: String
        if let boundary = request.range(of: "? ") {
            let qualifier = String(request[boundary.upperBound...])
            guard RequestToolPolicy.deniesMemory(in: qualifier) || RequestToolPolicy.deniesTools(in: qualifier)
                    || RequestToolPolicy.deniesPriorDialogue(in: qualifier) || ContextSource.requested(in: qualifier) == .thread
            else { return nil }
            question = String(request[..<boundary.lowerBound])
        } else {
            question = request
        }
        let request = question.replacingOccurrences(
            of: #"\s+from\s+(?:my\s+|the\s+)?saved\s+(?:memory|memories|notes)[.?!]*$"#, with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        let prefix = "what is my "
        guard request.lowercased().hasPrefix(prefix), !request.dropFirst(prefix.count).contains("? ")
        else { return nil }
        let key = key(for: String(request.dropFirst(prefix.count)))
        return key.isEmpty ? nil : key
    }

    static func threadFact(_ statement: String) -> Self? {
        var text = statement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.hasSuffix("?") else { return nil }
        for prefix in ["actually, ", "correction: "] where text.lowercased().hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
            break
        }
        return parse(text, explicitlyPersonal: true)
    }

    static func explicitWrite(_ request: String) -> (text: String, replaces: String?)? {
        var request = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if request.lowercased().hasPrefix("please ") { request = String(request.dropFirst(7)) }
        for prefix in ["remember that ", "remember ", "save to memory: "] where request.lowercased().hasPrefix(prefix) {
            let fact = String(request.dropFirst(prefix.count))
            if parse(fact, explicitlyPersonal: true) != nil { return (fact, nil) }
        }
        let prefix = "update my "
        if request.lowercased().hasPrefix(prefix),
           let separator = request.range(of: " to ", options: [.caseInsensitive]),
           separator.lowerBound > request.index(request.startIndex, offsetBy: prefix.count) {
            let subject = String(request[request.index(request.startIndex, offsetBy: 7)..<separator.lowerBound])
            let value = String(request[separator.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return ("\(subject) is \(value)", key(for: subject)) }
        }
        return nil
    }
}

enum ExecutionObligation: String, Codable, Sendable {
    case reply, approvedWrite, authoritativeClock, personalEvidence

    init(_ route: ExecutionRoute) {
        switch route {
        case .nativeWrite: self = .approvedWrite
        case .nativeRead: self = .authoritativeClock
        case .personalRecall, .personalMemory: self = .personalEvidence
        default: self = .reply
        }
    }
}
