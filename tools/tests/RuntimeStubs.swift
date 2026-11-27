import Foundation

func L(_ value: String) -> String { value }

// External side effects for the standalone test: the production store, parser and policies are compiled unchanged.
enum AIAgent: String {
    case claudeCode = "claude-code"
    case codex
}

final class CLIRunner {
    static func executable(_ tool: String) -> String? { nil }
    func run(agent: AIAgent, model: String, instructions: String, input: String,
             onText: (String) -> Void, onFinish: (String?) -> Void) {
        preconditionFailure("Runtime checks must never call a model")
    }
}

struct ActivityStyle {
    static func of(_ activity: Activity) -> Self { .init() }
}

@MainActor
final class LockScreen {
    static let shared = LockScreen()
    let locked = false
    func relay(_ activity: Activity) {}
    func dismissAgentRequest(_ id: String) {}
}
