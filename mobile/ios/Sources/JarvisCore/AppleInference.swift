#if canImport(FoundationModels)
import Foundation
import FoundationModels

@available(iOS 26.0, macOS 26.0, *)
public struct AppleAgentInference: Intelligence {
    public init() {}

    public func decide(prompt: String) async throws -> Decision {
        let text = try await Self.generate(prompt: prompt, instructions: AgentDecisionPrompt.instructions)
        return try AgentDecisionPrompt.decode(text)
    }

    public func directReply(prompt: String) async throws -> String {
        try await Self.generate(prompt: prompt, instructions: "Answer the user's request directly in plain text.")
    }

    public func conversationalReply(history: [WireMessage], request: String) async throws -> String {
        let prompt = try ConversationPrompt.render(history: history, request: request)
        return try await Self.generate(prompt: prompt, instructions: ConversationPrompt.instructions)
    }

    public func compareConversations(environment: InferenceDiagnosticEnvironment,
                                     bridge: any ConversationBridge,
                                     includeSyntheticReplies: Bool,
                                     progress: @Sendable (Int, Int) async -> Void) async -> ConversationComparisonReport {
        await ConversationComparison.run(environment: environment, bridge: bridge,
                                         includeSyntheticReplies: includeSyntheticReplies, progress: progress) { input in
            switch input {
            case .plain(let prompt):
                try await Self.generate(prompt: prompt, instructions: ConversationPrompt.instructions)
            case .transcript(let history, let request):
                try await Self.rehydrate(history: history, request: request)
            case .structured(let prompt):
                try await Self.generate(prompt: prompt, instructions: AgentDecisionPrompt.instructions)
            }
        }
    }

    private static func generate(prompt: String, instructions: String) async throws -> String {
        try requireModel()
        return try await respond(to: prompt, in: LanguageModelSession(instructions: instructions))
    }

    private static func rehydrate(history: [WireMessage], request: String) async throws -> String {
        try requireModel()
        var entries: [Transcript.Entry] = [
            .instructions(Transcript.Instructions(
                segments: [.text(Transcript.TextSegment(content: ConversationPrompt.instructions))],
                toolDefinitions: []
            ))
        ]
        for message in history {
            let segments: [Transcript.Segment] = [.text(Transcript.TextSegment(content: message.content))]
            switch message.role {
            case .user:
                let initializer = Transcript.Prompt.init(id:segments:options:responseFormat:)
                entries.append(.prompt(initializer(UUID().uuidString, segments, GenerationOptions(), nil)))
            case .assistant:
                entries.append(.response(Transcript.Response(assetIDs: [], segments: segments)))
            default:
                throw InferenceFailure.contextAssembly
            }
        }
        let session = LanguageModelSession(model: .default, tools: [], transcript: Transcript(entries: entries))
        return try await respond(to: request, in: session)
    }

    private static func requireModel() throws {
        try Task.checkCancellation()
        guard SystemLanguageModel.default.isAvailable else { throw InferenceFailure.modelUnavailable }
    }

    private static func respond(to prompt: String, in session: LanguageModelSession) async throws -> String {
        do { return try await session.respond(to: prompt).content }
        catch is CancellationError { throw CancellationError() }
        catch {
            try Task.checkCancellation()
            #if compiler(>=6.4)
            if #available(iOS 27.0, macOS 27.0, *), let failure = error as? LanguageModelError {
                switch failure {
                case .refusal: throw InferenceFailure.modelRefusal
                case .guardrailViolation: throw InferenceFailure.modelGuardrail
                case .contextSizeExceeded: throw InferenceFailure.contextLimit
                case .rateLimited: throw InferenceFailure.rateLimited
                default: throw InferenceFailure.generation
                }
            }
            #endif
            if let failure = error as? LanguageModelSession.GenerationError {
                switch failure {
                case .refusal: throw InferenceFailure.modelRefusal
                case .guardrailViolation: throw InferenceFailure.modelGuardrail
                case .exceededContextWindowSize: throw InferenceFailure.contextLimit
                case .rateLimited: throw InferenceFailure.rateLimited
                default: throw InferenceFailure.generation
                }
            }
            throw InferenceFailure.generation
        }
    }
}
#endif
