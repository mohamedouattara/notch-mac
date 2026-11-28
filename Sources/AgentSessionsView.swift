import SwiftUI

/// Your Claude Code and Codex sessions in the terminals, at the top of the chat home: which one works, which one
/// waits for you, which one finished, and for how long. A click goes back to its terminal tab.
struct AgentSessionsView: View {
    @ObservedObject var store: ActivityStore
    /// Simple mode: one line ("2 agents · 1 needs you"), unfolded on click.
    var compact = false
    @State private var unfolded = false

    private var sessions: [Activity] {
        store.activities.filter { $0.source == "claude-code" || $0.source == "codex" }
            .sorted { ($0.status == .waiting ? 0 : $0.status == .working ? 1 : 2, $1.updated) < ($1.status == .waiting ? 0 : $1.status == .working ? 1 : 2, $0.updated) }
    }

    var body: some View {
        let list = sessions
        if compact && !unfolded && !list.isEmpty {
            let waiting = list.filter { $0.status == .waiting }.count
            Button { withAnimation(.easeOut(duration: 0.2)) { unfolded = true } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "terminal")
                    Text(String(format: L("%d agents in the terminal"), list.count))
                    if waiting > 0 {
                        Text(String(format: L("%d needs you"), waiting)).foregroundStyle(Color.notchWarning)
                    }
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.ink.opacity(0.6))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(.ink.opacity(0.06)))
            }
            .buttonStyle(.notch)
        } else if !list.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Label(String(format: L("Your agents in the terminal · %d"), list.count), systemImage: "terminal")
                    .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.ink.opacity(0.5))
                    .padding(.horizontal, 4)
                ForEach(list.prefix(4)) { session in row(session) }
                if list.count > 4 {
                    Text(String(format: L("and %d more"), list.count - 4)).font(.system(size: 10.5)).foregroundStyle(.ink.opacity(0.45))
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    private func row(_ a: Activity) -> some View {
        let (label, color): (String, Color) = switch a.status {
        case .waiting: (L("Needs you"), .notchWarning)
        case .working: (L("Working"), .notchAccent)
        case .done: (L("Done"), .notchSuccess)
        case .error, .warning: (L("Problem"), .notchDanger)
        case .info: (L("Idle"), .secondary)
        }
        return Button {
            if let url = a.defaultURL { Actions.open(url, store: store) }
        } label: {
            HStack(spacing: 8) {
                if let icon = AppIcons.icon(a.source == "codex" ? "com.openai.codex" : "com.anthropic.claudefordesktop") {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(a.title).font(.system(size: 12, weight: .medium)).foregroundStyle(.ink.opacity(0.9)).lineLimit(1)
                    if let subtitle = a.subtitle {
                        Text(subtitle).font(.system(size: 10.5)).foregroundStyle(.ink.opacity(0.5)).lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                Text(label).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(color)
                    .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(color.opacity(0.14)))
                TimelineView(.everyMinute) { context in
                    Text(Self.elapsed(since: a.since, now: context.date)).font(.system(size: 10.5)).monospacedDigit()
                        .foregroundStyle(.ink.opacity(0.4))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.ink.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.notch)
        .help(L("Go back to its terminal"))
    }

    static func elapsed(since: Date, now: Date) -> String {
        let m = max(0, Int(now.timeIntervalSince(since) / 60))
        return m < 1 ? L("now") : m < 60 ? "\(m) min" : "\(m / 60) h \(String(format: "%02d", m % 60))"
    }
}
