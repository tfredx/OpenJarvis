import Foundation

public enum ExecutionRoute: String, Codable, Sendable {
    case direct, continuation, personalRecall, personalMemory, nativeRead, nativeWrite, multiStep, clarification

    static func classify(_ input: String, hasDialogue: Bool) -> Self {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ pattern: String) -> Bool {
            value.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
        if matches(#"^(?:please\s+)?(?:remember\b(?!\s+what\b)|save (?:this|a note|to memory)\b|update my\b)"#) {
            return .nativeWrite
        }
        if ContextSource.requested(in: value) == .savedMemory { return .personalMemory }
        if matches(#"^(?:(?:based on|from|using)\s+(?:this|the current)\s+(?:thread|conversation|chat),?\s+)?(?:do you remember\b|what (?:is|are|was|were) my\b|when is my\b)"#) {
            return .personalRecall
        }
        if matches(#"^(?:time[.?!]*$|(?:what(?:'s| is) the (?:current|local) time|what time is it|tell me the (?:current|local) time)\b)"#) {
            return .nativeRead
        }
        if hasDialogue && matches(#"^(?:and\b|why\??$|what about\b|how about\b|(?:explain|expand on|summarize) (?:that|it|your (?:last|previous) answer)\b)"#) {
            return .continuation
        }
        if !hasDialogue && matches(#"^(?:why|explain (?:that|it))[.?!]*$"#) { return .clarification }
        if matches(#"^(?:plan|outline|break down)\b"#) { return .multiStep }
        return .direct
    }

    func actions(for input: String) -> [String] {
        guard !RequestToolPolicy.deniesTools(in: input) else { return ["reply"] }
        switch self {
        case .personalMemory where !RequestToolPolicy.deniesMemory(in: input): return ["reply", "search_memory"]
        case .nativeRead: return ["reply", "current_time"]
        case .nativeWrite where !RequestToolPolicy.deniesMemory(in: input): return ["reply", "save_memory"]
        default: return ["reply"]
        }
    }
}

enum TaskRead: Codable, Sendable, Equatable {
    case memory([String])
    case time(String)

    var toolName: String {
        switch self {
        case .memory: "search_memory"
        case .time: "current_time"
        }
    }

    var payload: UpstreamJSONValue {
        switch self {
        case .memory(let matches):
            .object(["tool": .string(toolName), "status": .string(matches.isEmpty ? "no_matches" : "matches"),
                     "items": .array(matches.map { .string($0) })])
        case .time(let value):
            .object(["tool": .string(toolName), "status": .string("success"), "value": .string(value)])
        }
    }

    var count: Int {
        switch self {
        case .memory(let matches): matches.count
        case .time: 1
        }
    }
}

public struct AgentExecutionTrace: Codable, Sendable, Equatable {
    public struct Read: Codable, Sendable, Equatable {
        public let tool: String
        public let count: Int
    }

    public let route: ExecutionRoute
    public var modelActions: [String] = []
    public var offeredActions: [[String]] = []
    public var reads: [Read] = []
    public var modelCalls: Int = 0
    public var toolOutputEchoesRejected: Int = 0
    public var finalProvenance: String?
    public var contextMessages: [Int] = []
    public var contextOmissions: [Int] = []
    public var contextBytes: [Int] = []
    public var contextIncludesPriorDialogue = false
    public var modelContextAssemblyMilliseconds: [Int] = []
    public var requiredObligation: String?
    public var fulfilledObligation: String?
    public var approvalOutcome: String?

    static func sanitizedAction(_ action: String) -> String {
        switch action {
        case "reply", "search_memory", "current_time", "save_memory": action
        default: "unknown"
        }
    }
}
