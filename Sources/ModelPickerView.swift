import SwiftUI

/// Model picker, as in the ChatGPT and Claude apps: Auto first, then each agent's models with a short description,
/// then the reasoning effort (and the demand level in Auto) as segmented controls. It stays open: model, then
/// effort, in one go (a click outside closes it).
struct ModelPickerView: View {
    @ObservedObject var chat: ChatSession
    @Environment(\.dismiss) private var dismiss
    /// Agents whose whole model list is unfolded (Codex lists a dozen).
    @State private var showAll: Set<AIAgent> = []
    @AppStorage(UIMode.key) private var mode = UIMode.simple

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            option(icon: AnyView(Image(systemName: "sparkles").foregroundStyle(Color.notchAccent)),
                   title: L("Auto"), detail: L("Picks the fastest model fit for each message"), selected: chat.auto, enabled: true) {
                chat.selectAutomatic()
            }
            if chat.auto && mode == .advanced {
                HStack {
                    Text(L("Demand level")).font(.system(size: 11)).foregroundStyle(.secondary)
                    Picker("", selection: $chat.forcedTier) {
                        Text(L("Auto")).tag(TaskTier?.none)
                        ForEach(TaskTier.allCases) { Text($0.title).tag(TaskTier?.some($0)) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
                .padding(.leading, 34)
            }
            ForEach(AIAgent.chatAgents) { agent in
                Divider()
                let reason = chat.missingAgents.contains(agent) ? L("Not installed")
                    : chat.limitedAgents.contains(agent) ? L("Usage limit reached") : nil
                HStack(spacing: 6) {
                    if let icon = AppIcons.icon(agent.appBundle) { Image(nsImage: icon).resizable().frame(width: 14, height: 14) }
                    Text(agent.title.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    if let reason { Text("· " + reason).font(.system(size: 10)).foregroundStyle(Color.notchWarning) }
                }
                let all = chat.modelChoices[agent] ?? []
                let current = !chat.auto && chat.agent == agent ? chat.model : nil
                // Simple: the main models only (no "default", Codex's newest); Advanced: four, then the rest on demand.
                let main = mode == .simple ? Array(all.filter { !$0.id.isEmpty }.prefix(agent == .codex ? 1 : 3)) : Array(all.prefix(4))
                let shown = showAll.contains(agent) ? all : main + all.filter { $0.id == current && !main.map(\.id).contains($0.id) }
                ForEach(shown, id: \.id) { model in
                    option(icon: AnyView(Color.clear), title: model.title, detail: Self.describe(agent, model.id),
                           selected: !chat.auto && chat.agent == agent && chat.model == model.id, enabled: reason == nil) {
                        chat.selectModel(agent: agent, model: model.id)
                    }
                }
                if mode == .advanced && (all.count > shown.count || showAll.contains(agent) && all.count > 4) {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) {
                            if showAll.contains(agent) { showAll.remove(agent) } else { showAll.insert(agent) }
                        }
                    } label: {
                        Label(showAll.contains(agent) ? L("Fewer models") : String(format: L("More models (%d)"), all.count - shown.count),
                              systemImage: showAll.contains(agent) ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.notch)
                    .padding(.leading, 38)
                }
            }
            if mode == .advanced {
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Label(L("Reasoning effort"), systemImage: "brain").font(.system(size: 11)).foregroundStyle(.secondary)
                Picker("", selection: Binding(get: { chat.effort }, set: { chat.selectEffort($0) })) {
                    ForEach(ChatEffort.allCases) { Text($0.shortTitle).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            }
            if chat.multiAgentUnavailable != nil {
                Button { chat.retryMultiAgentModes() } label: { Label(L("Retry two-agent modes"), systemImage: "arrow.clockwise") }
                    .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 360)
        .tint(Color.notchAccent)
    }

    private func option(icon: AnyView, title: String, detail: String?, selected: Bool, enabled: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon.frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                Spacer()
                if selected { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.notchAccent) }
            }
            .padding(.vertical, 4).padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.notchAccent.opacity(0.10) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.notch)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }

    static func describe(_ agent: AIAgent, _ id: String) -> String? {
        switch (agent, id) {
        case (.claudeCode, "opus"): L("Most capable, for demanding work")
        case (.claudeCode, "sonnet"): L("Fast and capable, for everyday work")
        case (.claudeCode, "haiku"): L("Fastest, for quick questions")
        case (_, ""): L("The CLI's own default")
        default: nil
        }
    }
}

extension ChatEffort {
    var shortTitle: String {
        switch self {
        case .automatic: L("Auto")
        case .low: L("Low")
        case .medium: L("Medium")
        case .high: L("High")
        case .xhigh: L("Max")
        }
    }
}
