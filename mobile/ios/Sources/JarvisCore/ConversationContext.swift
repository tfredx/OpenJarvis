import Foundation

struct ConversationContext {
    let messages: [WireMessage]
    let omitted: Int
    let includedPrior: Int
    let encodedBytes: Int

    // Initial conservative proxy for token usage, calibrated on-device before
    // expansion. Count encoded bytes so escaped text also uses the budget.
    static let historyBudget = 5_000
    static let bridgeLimit = 32

    static func assemble(prior: ArraySlice<Message>, current: [Message],
                         mayReadPrior: Bool, bridge: any ConversationBridge) throws -> Self {
        let accessiblePrior = mayReadPrior ? prior.filter { $0.role == "user" || $0.role == "assistant" } : []
        let taskMessages = current.filter { $0.role == "user" || $0.role == "system" }
        let encoder = JSONEncoder()
        var selected: [WireMessage] = []
        var bytes = 0
        // Keep the current request intact. Use whole messages, starting with
        // the newest. Never silently cut a source statement in half.
        if let user = taskMessages.first(where: { $0.role == "user" }) {
            let item = WireMessage(role: .user, content: user.text)
            bytes += try encoder.encode(item).count + 1
            selected.append(item)
        }
        var newestFirst: [WireMessage] = []
        for message in (accessiblePrior + taskMessages.filter { $0.role != "user" }).reversed() {
            guard let role = WireMessage.Role(rawValue: message.role) else { throw BridgeError.invalidRole }
            let item = WireMessage(role: role, content: message.text)
            let cost = try encoder.encode(item).count + 1
            if bytes + cost > historyBudget || selected.count + newestFirst.count >= bridgeLimit {
                break
            }
            bytes += cost
            newestFirst.append(item)
        }
        let priorCount = newestFirst.count - newestFirst.prefix(while: { $0.role == .system }).count
        let ordered = Array(newestFirst.suffix(priorCount).reversed()) + selected
            + Array(newestFirst.dropLast(priorCount).reversed())
        let window = try verifiedWindow(WireConversation(messages: ordered, maxMessages: bridgeLimit), using: bridge)
        return Self(messages: window, omitted: accessiblePrior.count + taskMessages.count - window.count,
                    includedPrior: priorCount, encodedBytes: bytes)
    }
}
