import Foundation

public struct Message: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID; public let role: String; public let text: String
    public init(_ role: String, _ text: String) { id = UUID(); self.role = role; self.text = text }
}
public struct Note: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID; public let text: String
    public init(_ text: String) { id = UUID(); self.text = text }
}
public struct Decision: Codable, Sendable, Equatable {
    public let action: String; public let value: String
    public init(_ action: String, _ value: String) { self.action = action; self.value = value }
}
public protocol Intelligence: Sendable { func decide(prompt: String) async throws -> Decision }
public enum Status: String, Codable, Sendable { case idle, running, approval, complete, failed, cancelled, responded, refused }
public struct Snapshot: Codable, Sendable, Equatable {
    public var messages: [Message] = []; public var notes: [Note] = []
    public var status: Status = .idle; public var pending: Decision?; public var steps = 0
    public var memoryWriteDenied: Bool? = false
    public var toolUseDenied: Bool? = false
    public var memoryAccessDenied: Bool? = false
    var taskReads: [TaskRead]?
    var pendingReplacementKey: String?
    public init() {}
}
public enum AgentError: Error, LocalizedError, Equatable {
    case busy, empty, invalidDecision, invalidContext, stepLimit, noApproval, tooLong
    public var errorDescription: String? { switch self { case .busy: "A task is already active."; case .empty: "Enter a request."; case .invalidDecision: "The model requested an unsupported action."; case .invalidContext: "The supplied agent context does not match the active local session."; case .stepLimit: "Agent step limit reached."; case .noApproval: "No action is awaiting approval."; case .tooLong: "Input exceeds the local limit." } }
}
public actor Agent: OpenJarvisAgentRuntime {
    private let engine: any Intelligence; private let file: URL; private var state: Snapshot
    private var active = false
    private var trace: AgentExecutionTrace?
    private let maxSteps: Int
    private let bridge: any ConversationBridge
    private let authorization: any ToolAuthorization
    private let memoryMatcher: any MemorySemanticMatcher
    public nonisolated let agentID = "ios-foundation-models"
    public init(engine: any Intelligence, file: URL, maxSteps: Int = 6, bridge: any ConversationBridge = SwiftConversationBridge(), authorization: any ToolAuthorization = LocalToolAuthorization(), memoryMatcher: any MemorySemanticMatcher = OnDeviceMemorySemanticMatcher()) throws {
        self.engine = engine; self.file = file; self.maxSteps = max(1, maxSteps); self.bridge = bridge; self.authorization = authorization; self.memoryMatcher = memoryMatcher
        if FileManager.default.fileExists(atPath: file.path) { state = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: file)) } else { state = Snapshot() }
    }
    public func snapshot() -> Snapshot { state }
    public func executionTrace() -> AgentExecutionTrace? { trace }
    public nonisolated func acceptsTools() -> Bool { true }

    /// Trusted task input supplied to the upstream-compatible `OjAgent` boundary.
    /// Memory results are retrieved only inside `run`, and model output cannot add tools.
    public func upstreamContext(for input: String) throws -> UpstreamAgentContext {
        let source = ContextSource.requested(in: input)
        let allowsPrior = source.allowsPriorDialogue(for: input, toolsDenied: RequestToolPolicy.deniesTools(in: input))
        let history = allowsPrior ? priorDialogue(state.messages[...], for: input) : []
        let messages = try history.map { message -> UpstreamConversationMessage in
            guard let role = WireMessage.Role(rawValue: message.role) else { throw BridgeError.invalidRole }
            return UpstreamConversationMessage(role: role, content: message.text)
        }
        let route = ExecutionRoute.classify(input, hasDialogue: history.contains { $0.role == "assistant" })
        let candidateActions = route.actions(for: input)
        return UpstreamAgentContext(
            conversation: UpstreamConversation(messages: messages),
            tools: candidateActions.filter(permits),
            metadata: [
                "default_deny": .bool(true),
                "inference_provider": .string("apple_foundation_models"),
                "memory_write_requires_human_approval": .bool(true)
            ]
        )
    }

    /// Swift-native implementation of the pinned upstream `OjAgent` call shape.
    /// Context is only accepted when it exactly matches trusted session state and
    /// locally derived permissions; this adapter never trusts model-provided grants.
    public func run(input: String, context: UpstreamAgentContext?) async throws -> UpstreamAgentResult {
        let trustedContext = try upstreamContext(for: input)
        if let context, context != trustedContext { throw AgentError.invalidContext }
        try prepareTask(input)
        let (result, toolResults) = try await run()
        let reply: String
        switch result.status {
        case .complete, .responded:
            reply = result.messages.last(where: { $0.role == "assistant" })?.text ?? ""
        case .refused:
            reply = result.messages.last?.text ?? ""
        default:
            reply = ""
        }
        return UpstreamAgentResult(
            content: reply,
            toolResults: toolResults,
            turns: result.steps,
            metadata: [
                "status": .string(result.status.rawValue),
                "pending_approval": .bool(result.status == .approval && result.pending != nil)
            ]
        )
    }
    private func permits(_ action: String) -> Bool {
        LocalToolAuthorization().permits(action) && authorization.permits(action)
    }
    private func save() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: file, options: .atomic)
    }
    public func start(_ text: String) async throws -> Snapshot {
        try prepareTask(text)
        return try await run().snapshot
    }
    private func prepareTask(_ text: String) throws {
        guard !active, state.status != .approval, state.status != .running else { throw AgentError.busy }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AgentError.empty }; guard text.count <= 2000 else { throw AgentError.tooLong }
        state.messages.append(Message("user", text)); state.steps = 0; state.pending = nil; state.memoryWriteDenied = false
        state.toolUseDenied = RequestToolPolicy.deniesTools(in: text)
        state.memoryAccessDenied = RequestToolPolicy.deniesMemory(in: text)
        state.taskReads = []
        state.pendingReplacementKey = nil
        state.status = .running
    }
    public func resume() async throws -> Snapshot {
        guard !active, state.status == .running else { throw AgentError.busy }; return try await run().snapshot
    }
    public func approve(_ allow: Bool) async throws -> Snapshot {
        guard !active, state.status == .approval, let pending = state.pending, pending.action == "save_memory" else { throw AgentError.noApproval }
        if allow {
            guard permits("save_memory"), state.memoryWriteDenied != true,
                  state.toolUseDenied != true, state.memoryAccessDenied != true,
                  !pending.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  pending.value.count <= 2000 else { throw AgentError.invalidDecision }
        }
        let prior = state
        if allow {
            if let key = state.pendingReplacementKey {
                state.notes.removeAll { MemoryFact.parse($0.text)?.key == key }
            }
            state.notes.append(Note(pending.value))
            state.messages.append(Message("tool", "Memory saved by explicit user approval."))
        }
        state.memoryWriteDenied = !allow
        state.pending = nil
        state.pendingReplacementKey = nil
        state.taskReads = nil
        state.messages.append(Message("assistant", allow ? "Memory saved with your approval." : "Memory was not saved."))
        state.status = allow ? .complete : .cancelled
        do { try save() }
        catch { state = prior; throw error }
        trace?.approvalOutcome = allow ? "approved" : "denied"
        trace?.finalProvenance = "approvalOutcome"
        if allow { trace?.fulfilledObligation = ExecutionObligation.approvedWrite.rawValue }
        return state
    }
    public func cancel() throws -> Snapshot {
        guard !active else { throw AgentError.busy }
        state.pending = nil; state.pendingReplacementKey = nil; state.taskReads = nil; state.status = .cancelled; try save(); return state
    }
    public func deleteMemory(_ id: UUID) throws -> Snapshot {
        guard !active, state.status != .running, state.status != .approval else { throw AgentError.busy }
        state.notes.removeAll { $0.id == id }; try save(); return state
    }
    public func eraseAll() throws -> Snapshot {
        guard !active else { throw AgentError.busy }; state = Snapshot(); try save(); return state
    }
    private func run() async throws -> (snapshot: Snapshot, toolResults: [UpstreamToolResult]) {
        var toolResults: [UpstreamToolResult] = []
        active = true; defer { active = false }
        let userIndex = state.messages.lastIndex { $0.role == "user" }
        let latest = userIndex.map { state.messages[$0].text } ?? ""
        let beforeTask = userIndex.map { state.messages.prefix($0) } ?? state.messages.prefix(0)
        let source = ContextSource.requested(in: latest)
        let toolsDenied = RequestToolPolicy.deniesTools(in: latest) || state.toolUseDenied == true
        let memoryDenied = RequestToolPolicy.deniesMemory(in: latest) || state.memoryAccessDenied == true
        let mayReadPrior = source.allowsPriorDialogue(for: latest, toolsDenied: toolsDenied)
        let history = mayReadPrior ? priorDialogue(beforeTask, for: latest) : []
        let mayReadSaved = !toolsDenied && !memoryDenied && source != .thread && permits("search_memory")
        let route = ExecutionRoute.classify(latest, hasDialogue: history.contains { $0.role == "assistant" })
        trace = AgentExecutionTrace(route: route)
        let obligation = ExecutionObligation(route)
        trace?.requiredObligation = obligation.rawValue
        do {
            try save()
            try Task.checkCancellation()
            if obligation == .approvedWrite {
                guard !toolsDenied, !memoryDenied, permits("save_memory"), state.memoryWriteDenied != true else {
                    try finish("Memory was not saved because this request cannot use memory writes.",
                               provenance: "permissionDenial", status: .cancelled)
                    return (state, toolResults)
                }
                if let write = MemoryFact.explicitWrite(latest) {
                    state.pending = Decision("save_memory", write.text)
                    state.pendingReplacementKey = write.replaces
                    state.status = .approval
                    trace?.approvalOutcome = "pending"
                    try save()
                    return (state, toolResults)
                }
            }
            if route == .personalMemory {
                guard mayReadSaved else {
                    try finish("Saved-memory access is unavailable for this request.", provenance: "permissionDenial")
                    return (state, toolResults)
                }
                if let key = MemoryFact.recallKey(latest) {
                    if let value = approvedMemoryValue(for: key) {
                        trace?.fulfilledObligation = obligation.rawValue
                        try finish(value, provenance: "approvedMemoryFact")
                    } else {
                        try finish("I couldn’t establish that from your saved memories.", provenance: "noMemoryFallback")
                    }
                    return (state, toolResults)
                }
            }
            while state.steps < maxSteps {
                try Task.checkCancellation()
                let reads = (state.taskReads ?? []).filter { read in
                    permits(read.toolName) && route.actions(for: latest).contains(read.toolName)
                    && state.toolUseDenied != true
                    && (read.toolName != "search_memory" || state.memoryAccessDenied != true)
                }
                let actions = route.actions(for: latest).filter { action in
                    permits(action) && !reads.contains { $0.toolName == action }
                    && (action == "reply" || state.toolUseDenied != true)
                    && (!["save_memory", "search_memory"].contains(action) || state.memoryAccessDenied != true)
                    && (action != "save_memory" || state.memoryWriteDenied != true)
                }
                let current = userIndex.map { Array(state.messages[$0...]) } ?? []
                let contextStart = ContinuousClock.now
                let context = try ConversationContext.assemble(prior: history[...], current: current,
                                                              mayReadPrior: mayReadPrior, bridge: bridge)
                trace?.contextMessages.append(context.messages.count)
                trace?.contextOmissions.append(context.omitted)
                trace?.contextBytes.append(context.encodedBytes)
                trace?.contextIncludesPriorDialogue = context.includedPrior > 0
                let elapsed = contextStart.duration(to: .now).components
                trace?.modelContextAssemblyMilliseconds.append(Int(elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000))
                trace?.offeredActions.append(actions)
                let window = Array(context.messages.prefix(context.includedPrior))
                if route == .personalRecall, actions == ["reply"] {
                    try await resolvePersonalRecall(latest, history: window, mayReadSaved: mayReadSaved)
                    return (state, toolResults)
                }
                if obligation == .reply, actions == ["reply"],
                   let conversational = engine as? any ConversationalInference {
                    trace?.modelCalls += 1
                    let reply: String
                    do {
                        reply = try await conversational.converse(history: window, request: latest)
                    } catch let failure as InferenceFailure where failure == .modelRefusal || failure == .modelGuardrail {
                        try Task.checkCancellation()
                        state.steps += 1
                        try finish(failure.localizedDescription, provenance: failure.rawValue, status: .refused, role: "system")
                        return (state, toolResults)
                    }
                    try Task.checkCancellation()
                    let checked = reply.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !checked.isEmpty else { throw InferenceFailure.emptyReply }
                    guard reply.count <= 16_000 else { throw AgentError.tooLong }
                    if Self.isToolEcho(checked, history: current) {
                        trace?.toolOutputEchoesRejected += 1
                        throw InferenceFailure.rejectedDecision
                    }
                    state.steps += 1
                    // Generation is an observation. Functional correctness is evaluated separately.
                    try finish(reply, provenance: "conversationModel", status: .responded)
                    return (state, toolResults)
                }
                let prompt = try AgentDecisionPrompt.render(
                    input: latest, messages: context.messages, actions: actions,
                    toolResults: reads.map { $0.payload }, personalMemory: route == .personalMemory
                )
                trace?.modelCalls += 1
                let d = try await engine.decide(prompt: prompt)
                try Task.checkCancellation(); state.steps += 1
                trace?.modelActions.append(AgentExecutionTrace.sanitizedAction(d.action))
                guard d.value.count <= 16000 else { throw AgentError.tooLong }
                guard permits(d.action) else { throw AgentError.invalidDecision }
                guard actions.contains(d.action) else {
                    state.messages.append(Message("system", "Tool action blocked. Use only actions allowed for the current request."))
                    try save()
                    continue
                }
                switch d.action {
                case "reply":
                    let reply = d.value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if reply.isEmpty { throw InferenceFailure.emptyReply }
                    if Self.isToolEcho(reply, history: current) {
                        trace?.toolOutputEchoesRejected += 1
                        state.messages.append(Message("system", "Reply blocked. Answer the user’s request without printing tool status."))
                        try save()
                        continue
                    }
                    switch obligation {
                    case .approvedWrite:
                        try finish("What exact fact would you like me to save?", provenance: "clarification", status: .cancelled)
                    case .authoritativeClock:
                        guard route.actions(for: latest).contains("current_time"), permits("current_time"),
                              state.toolUseDenied != true else {
                            try finish("I can’t read the device clock for this request.", provenance: "permissionDenial")
                            return (state, toolResults)
                        }
                        let currentDate: Date
                        if let read = reads.first, case .time(let raw) = read,
                           let readDate = ISO8601DateFormatter().date(from: raw) {
                            currentDate = readDate
                        } else {
                            currentDate = Date()
                            let value = ISO8601DateFormatter().string(from: currentDate)
                            let read = TaskRead.time(value)
                            trace?.reads.append(.init(tool: read.toolName, count: read.count))
                            toolResults.append(UpstreamToolResult(toolName: read.toolName, content: value,
                                                                  metadata: ["result": read.payload]))
                            state.messages.append(Message("tool", value))
                        }
                        trace?.fulfilledObligation = obligation.rawValue
                        try finish("The local time is \(currentDate.formatted(date: .omitted, time: .shortened)).",
                                   provenance: "deviceClock")
                    case .personalEvidence:
                        let supplied = reads.contains { read in
                            guard case .memory(let matches) = read else { return false }
                            return matches.contains(reply)
                        }
                        if supplied { trace?.fulfilledObligation = obligation.rawValue }
                        try finish(supplied ? reply : "I couldn’t establish that from the available memory evidence.",
                                   provenance: supplied ? "approvedMemoryFact" : "noMemoryFallback")
                    case .reply:
                        trace?.fulfilledObligation = obligation.rawValue
                        try finish(d.value, provenance: "model")
                    }
                    return (state, toolResults)
                case "search_memory":
                    let matches = search(d.value).prefix(5).map { String($0.text.prefix(500)) }
                    let read = TaskRead.memory(matches)
                    state.taskReads = reads + [read]
                    trace?.reads.append(.init(tool: read.toolName, count: read.count))
                    let summary = matches.isEmpty ? "No relevant memories found." : "Memory search found \(matches.count) candidate notes."
                    state.messages.append(Message("tool", summary))
                    toolResults.append(UpstreamToolResult(toolName: read.toolName, content: matches.joined(separator: "\n"),
                                                          metadata: ["result": read.payload]))
                    if matches.isEmpty {
                        trace?.finalProvenance = "noMemoryFallback"
                        state.messages.append(Message("assistant", "I couldn’t find a saved memory that answers that."))
                        state.taskReads = nil
                        state.status = .complete
                        try save(); return (state, toolResults)
                    }
                case "current_time":
                    let value = ISO8601DateFormatter().string(from: Date())
                    let read = TaskRead.time(value)
                    state.taskReads = reads + [read]
                    trace?.reads.append(.init(tool: read.toolName, count: read.count))
                    toolResults.append(UpstreamToolResult(toolName: read.toolName, content: value,
                                                          metadata: ["result": read.payload]))
                    state.messages.append(Message("tool", value))
                case "save_memory":
                    if state.memoryWriteDenied == true { state.messages.append(Message("tool", "Memory write blocked: user previously declined.")); try save(); continue }
                    guard !d.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, d.value.count <= 2000 else { throw AgentError.invalidDecision }
                    state.pending = d; state.status = .approval; trace?.approvalOutcome = "pending"; try save(); return (state, toolResults)
                default: throw AgentError.invalidDecision
                }
                try save()
            }
            throw AgentError.stepLimit
        } catch {
            state.status = error is CancellationError ? .cancelled : .failed; state.pending = nil; state.taskReads = nil
            state.messages.append(Message("system", error.localizedDescription)); try save(); throw error
        }
    }
    private func priorDialogue(_ prior: ArraySlice<Message>, for request: String) -> [Message] {
        // Old assistant replies may contain saved-memory results without provenance.
        // A saved-memory denial therefore admits only user statements from this thread.
        guard RequestToolPolicy.deniesSavedMemory(in: request) else { return Array(prior) }
        return prior.filter {
            $0.role == "user" && ExecutionRoute.classify($0.text, hasDialogue: true) != .nativeWrite
        }
    }

    private func resolvePersonalRecall(_ question: String, history: [WireMessage], mayReadSaved: Bool) async throws {
        let recall = ThreadRecall(history: history)
        let key = MemoryFact.recallKey(question)
        let conversational = engine as? any ConversationalInference
        let literalStatements = conversational == nil ? recall.statements.reversed().map(\.content)
            : recall.statements.last.map { [$0.content] } ?? []
        if let key, let fact = literalStatements.lazy.compactMap(MemoryFact.threadFact).first(where: { $0.key == key }) {
            trace?.fulfilledObligation = ExecutionObligation.personalEvidence.rawValue
            try finish(fact.value, provenance: "threadFact")
            return
        }
        if let conversational, !recall.statements.isEmpty {
            let prompt = try recall.prompt(for: question)
            trace?.modelCalls += 1
            let output: String
            do {
                output = try await conversational.converse(history: recall.numberedHistory, request: prompt)
            } catch let failure as InferenceFailure where failure == .modelRefusal || failure == .modelGuardrail {
                try Task.checkCancellation()
                state.steps += 1
                try finish(failure.localizedDescription, provenance: failure.rawValue, status: .refused, role: "system")
                return
            }
            try Task.checkCancellation()
            state.steps += 1
            let excerpts = recall.excerpts(from: output)
            if !excerpts.isEmpty {
                trace?.fulfilledObligation = ExecutionObligation.personalEvidence.rawValue
                let quoted = excerpts.map { "“\($0)”" }.joined(separator: "\n")
                try finish("From this conversation:\n" + quoted, provenance: "threadExcerpts", status: .responded)
                return
            }
        }
        if mayReadSaved, let key, let value = approvedMemoryValue(for: key) {
            trace?.fulfilledObligation = ExecutionObligation.personalEvidence.rawValue
            try finish(value, provenance: "approvedMemoryFact")
            return
        }
        try finish("I couldn’t establish that from the available information.", provenance: "noContextEvidence")
    }

    private func approvedMemoryValue(for key: String) -> String? {
        let matches = state.notes.compactMap { MemoryFact.parse($0.text) }.filter { $0.key == key }
        trace?.reads.append(.init(tool: "search_memory", count: matches.count))
        let values = Set(matches.map { $0.value.trimmingCharacters(in: .punctuationCharacters).lowercased() })
        return values.count == 1 ? matches.last?.value : nil
    }

    private func search(_ q: String) -> [Note] {
        MemoryRetrieval.rank(query: q, notes: Array(state.notes.reversed())) { [memoryMatcher] query, note in
            memoryMatcher.distance(query: query, note: note)
        }
    }

    private func finish(_ text: String, provenance: String, status: Status = .complete, role: String = "assistant") throws {
        state.taskReads = nil
        state.messages.append(Message(role, text))
        state.status = status
        try save()
        trace?.finalProvenance = provenance
    }

    private static func isToolEcho(_ reply: String, history: [Message]) -> Bool {
        let normalized = reply.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.hasPrefix("memory matches:") || normalized.hasPrefix("memory search found ")
            || normalized == "no relevant memories found." { return true }
        return history.contains {
            $0.role == "system" && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalized
        }
    }
}
