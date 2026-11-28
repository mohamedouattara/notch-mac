import SwiftUI

/// Simple (default): plain words and the essentials. Advanced: windows, tokens, cache, effort, every model.
enum UIMode: String, CaseIterable, Identifiable {
    case simple, advanced
    var id: String { rawValue }
    static let key = "uiMode"
    static var current: UIMode { UIMode(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .simple }
    var title: String { self == .simple ? L("Simple") : L("Advanced") }
}

/// Simple mode, in the header: one short phrase per agent, "Claude 41 % left", in the color of the level.
struct SimpleUsageBadge: View {
    let agent: AIAgent
    let inUse: Bool
    @ObservedObject private var usage = ModelUsage.shared

    var body: some View {
        let limit = UsageBars.mostConstrained(usage.windows(agent))
        HStack(spacing: 5) {
            if let icon = AppIcons.icon(agent.appBundle) { Image(nsImage: icon).resizable().frame(width: 14, height: 14) }
            if let limit {
                let left = max(0, 1 - UsageBars.share(limit))
                Circle().fill(UsageGauge.color(1 - left)).frame(width: 7, height: 7)
                Text(String(format: L("%d %% left"), Int((left * 100).rounded())))
                    .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(left <= 0.3 ? UsageGauge.color(1 - left) : .ink.opacity(0.85))
                // Which window the number is about: the scarcer one, named, so it matches what each app shows.
                Text(limit.isWeekly ? L("this week") : L("this session"))
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.ink.opacity(0.5))
            } else {
                Text("—").font(.system(size: 11, weight: .medium)).foregroundStyle(.ink.opacity(0.45))
            }
        }
        .lineLimit(1).fixedSize()
        .opacity(inUse ? 1 : 0.7)
        .help(SimpleUsage.sentence(agent, limit))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SimpleUsage.sentence(agent, limit))
    }
}

enum SimpleUsage {
    /// "Plenty left", "Running low", "Limit reached": the state in words.
    static func status(_ limit: ModelUsage.Limit?) -> (text: String, symbol: String, color: Color) {
        guard let limit else { return (L("No data yet"), "questionmark.circle", .secondary) }
        let used = UsageBars.share(limit)
        if limit.reached || used >= 1 { return (L("Limit reached"), "pause.circle.fill", Color.notchDanger) }
        if used >= 0.9 { return (L("Almost out"), "exclamationmark.circle.fill", Color.notchDanger) }
        if used >= 0.7 { return (L("Running low"), "exclamationmark.circle.fill", Color.notchWarning) }
        return (L("All good"), "checkmark.circle.fill", Color.notchSuccess)
    }

    static func sentence(_ agent: AIAgent, _ limit: ModelUsage.Limit?) -> String {
        let name = agent == .claudeCode ? "Claude" : "Codex"
        guard let limit else { return name + " · " + L("No data yet") }
        let left = Int(((1 - UsageBars.share(limit)) * 100).rounded())
        let window = limit.isWeekly ? L("this week") : L("this session")
        let back = limit.resetsAt.map { " · " + String(format: L("full again in %@"), UsageGauge.countdown(to: $0)) } ?? ""
        return name + " · " + String(format: L("%d %% left"), left) + " " + window + back
    }
}

/// Simple mode, the usage panel: for each agent, how much is left in plain words and when it comes back.
struct SimpleUsageView: View {
    var selected: AIAgent
    @Binding var details: Bool
    @ObservedObject private var usage = ModelUsage.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Your usage")).font(.system(size: 16, weight: .semibold))
            ForEach(AIAgent.chatAgents) { agent in card(agent) }
            Label(L("When one agent runs out, the other takes over automatically, with your conversation."),
                  systemImage: "arrow.triangle.2.circlepath")
                .font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button { usage.refreshNow() } label: { Label(L("Refresh"), systemImage: "arrow.clockwise") }
                    .disabled(usage.refreshing)
                Spacer()
                Button { withAnimation { details = true } } label: { Label(L("Technical details"), systemImage: "slider.horizontal.3") }
            }
            .controlSize(.small)
        }
        .padding(18)
        .frame(width: 400)
        .tint(Color.notchAccent)
        .onAppear { usage.refreshFromDisk() }
    }

    private func card(_ agent: AIAgent) -> some View {
        let windows = usage.windows(agent)
        let worst = UsageBars.mostConstrained(windows)
        let status = SimpleUsage.status(worst)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let icon = AppIcons.icon(agent.appBundle) { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
                Text(agent == .claudeCode ? "Claude" : "Codex").font(.system(size: 14, weight: .semibold))
                if agent == selected {
                    Text(L("In use")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(.quaternary))
                }
                Spacer()
                Label(status.text, systemImage: status.symbol).font(.system(size: 11.5, weight: .medium)).foregroundStyle(status.color)
            }
            if windows.isEmpty {
                Text(L("No data yet")).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            // Both windows in plain words: the session (5 hours) and the week, each with what is left and when it is back.
            if let short = windows.first(where: \.isShort) { line(L("This session (5 h)"), short) }
            if let weekly = windows.first(where: \.isWeekly) { line(L("This week"), weekly) }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.quaternary.opacity(0.5)))
    }

    private func line(_ title: String, _ limit: ModelUsage.Limit) -> some View {
        let left = max(0, 1 - UsageBars.share(limit))
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: L("%d %% left"), Int((left * 100).rounded())))
                    .font(.system(size: 15, weight: .bold)).monospacedDigit()
                    .foregroundStyle(left <= 0.3 ? UsageGauge.color(1 - left) : .primary)
            }
            UsageBar(fraction: 1 - left, width: 340, height: 6)
            if let reset = limit.resetsAt {
                Text(String(format: L("Full again in %@"), UsageGauge.countdown(to: reset)))
                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
        }
    }
}
