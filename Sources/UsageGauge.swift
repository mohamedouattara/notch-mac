import SwiftUI

/// Usage of the agent in use, in the chat header: the 5-hour window and the weekly one, as two short bars.
/// Green, then orange from 70 %, red from 90 %. A click opens the details for both agents.
/// Usage of both agents at a glance, in the chat header: for each one, its icon, a bar and the share of its most
/// constrained window. A click opens the stacked bars (5 hours and week for each agent) and the details.
struct UsageGauge: View {
    /// Agent answering in the chat.
    let agent: AIAgent
    @ObservedObject private var usage = ModelUsage.shared

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(AIAgent.chatAgents.enumerated()), id: \.element) { i, each in
                if i > 0 { Rectangle().fill(.ink.opacity(0.12)).frame(width: 1, height: 16) }
                AgentUsageBadge(agent: each, inUse: each == agent)
            }
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(Capsule().fill(.ink.opacity(0.07)))
        .fixedSize()
    }

    /// "47 min", "2 h 14", "3 d 4 h": time left before a usage window resets.
    static func countdown(to reset: Date, now: Date = Date()) -> String {
        let minutes = max(0, Int(reset.timeIntervalSince(now) / 60))
        if minutes < 1 { return L("< 1 min") }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        if hours < 24 { return String(format: "%d h %02d", hours, minutes % 60) }
        return String(format: L("%d d %d h"), hours / 24, hours % 24)
    }

    static func color(_ fraction: Double) -> Color {
        Color(nsColor: fraction >= 0.9 ? .systemRed : fraction >= 0.7 ? .systemOrange : .systemGreen)
    }

}

/// One agent in the header: icon, one thin bar and its share. The bar shows the agent's most constrained window
/// (the week when it is fuller than the 5-hour one, marked "W"); the agent closest to its limit stands out.
struct AgentUsageBadge: View {
    let agent: AIAgent
    let inUse: Bool
    @ObservedObject private var usage = ModelUsage.shared

    var body: some View {
        let windows = usage.windows(agent)
        let worst = UsageBars.mostConstrained(windows)
        HStack(spacing: 6) {
            if let icon = AppIcons.icon(agent.appBundle) {
                Image(nsImage: icon).resizable().frame(width: 14, height: 14)
            }
            if let worst {
                let fraction = UsageBars.share(worst)
                UsageBar(fraction: fraction, width: 46, height: 6)
                Text("\(Int((fraction * 100).rounded())) %")
                    .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(fraction >= 0.7 ? UsageGauge.color(fraction) : .ink.opacity(0.85))
                if worst.isWeekly {
                    Text(L("Wk")).font(.system(size: 9.5, weight: .bold)).foregroundStyle(.ink.opacity(0.45))
                }
            } else {
                Text("—").font(.system(size: 11, weight: .medium)).foregroundStyle(.ink.opacity(0.45))
            }
        }
        .lineLimit(1).fixedSize()
        .opacity(inUse ? 1 : 0.7)
        .help(UsageBars.help(agent, windows, inUse: inUse))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(UsageBars.help(agent, windows, inUse: inUse))
    }
}

/// Thin rounded bar in the color of the level.
struct UsageBar: View {
    let fraction: Double
    var width: CGFloat = 120
    var height: CGFloat = 7

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.ink.opacity(0.13))
            Capsule().fill(UsageGauge.color(fraction)).frame(width: max(height, width * min(max(fraction, 0), 1)))
                .animation(.easeOut(duration: 0.5), value: fraction)
        }
        .frame(width: width, height: height)
    }
}

/// The stacked view of both agents: for each, a 5-hour row and a weekly row with bar, share and time to reset.
struct UsageBars: View {
    var selected: AIAgent = .claudeCode
    @ObservedObject private var usage = ModelUsage.shared

    var body: some View {
        TimelineView(.everyMinute) { context in
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 7) {
                ForEach(Array(AIAgent.chatAgents.enumerated()), id: \.element) { index, agent in
                    if index > 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                    let windows = usage.windows(agent)
                    let rows: [(String, ModelUsage.Limit?)] = [(L("5 h"), windows.first(where: \.isShort)),
                                                               (L("Week"), windows.first(where: \.isWeekly))]
                    ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                        GridRow {
                            if r == 0 {
                                HStack(spacing: 6) {
                                    if let icon = AppIcons.icon(agent.appBundle) { Image(nsImage: icon).resizable().frame(width: 16, height: 16) }
                                    Text(agent == .claudeCode ? "Claude" : "Codex").font(.system(size: 12.5, weight: .semibold))
                                    if agent == selected {
                                        Circle().fill(Color.accentColor).frame(width: 6, height: 6).help(L("In use"))
                                    }
                                }
                            } else {
                                Color.clear.frame(width: 1, height: 1)
                            }
                            Text(row.0).font(.system(size: 11)).foregroundStyle(.secondary)
                            if let limit = row.1 {
                                let fraction = UsageBars.share(limit)
                                UsageBar(fraction: fraction, width: 150, height: 7)
                                Text(limit.fraction == nil && !limit.reached ? "—" : "\(Int((fraction * 100).rounded())) %")
                                    .font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                                    .foregroundStyle(fraction >= 0.7 ? UsageGauge.color(fraction) : .primary)
                                    .gridColumnAlignment(.trailing)
                                Text(limit.resetsAt.map { "↻ " + UsageGauge.countdown(to: $0, now: context.date) } ?? L("new window"))
                                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                                    .help(limit.resetsAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
                            } else {
                                Text(L("no data yet")).font(.system(size: 11)).foregroundStyle(.tertiary)
                                    .gridCellColumns(3)
                            }
                        }
                    }
                }
            }
        }
    }

    static func share(_ l: ModelUsage.Limit) -> Double { l.reached ? 1 : (l.fraction ?? 0) }

    static func mostConstrained(_ windows: [ModelUsage.Limit]) -> ModelUsage.Limit? {
        let main = windows.filter { $0.isShort || $0.isWeekly }
        return main.max { share($0) < share($1) || (share($0) == share($1) && $1.isShort) }
    }

    static func help(_ agent: AIAgent, _ windows: [ModelUsage.Limit], inUse: Bool) -> String {
        func row(_ name: String, _ l: ModelUsage.Limit?) -> String? {
            guard let l else { return nil }
            let value = l.reached ? L("Limit reached") : l.fraction.map { "\(Int(($0 * 100).rounded())) %" } ?? "—"
            let reset = l.resetsAt.map { " · " + String(format: L("resets in %@ (%@)"), UsageGauge.countdown(to: $0),
                                                                 $0.formatted(date: .abbreviated, time: .shortened)) } ?? ""
            return name + " : " + value + reset
        }
        let rows = [row(L("5-hour window"), windows.first(where: \.isShort)), row(L("Weekly window"), windows.first(where: \.isWeekly))]
            .compactMap { $0 }
        let head = agent.title + (inUse ? " · " + L("In use") : "")
        return rows.isEmpty ? head + "\n" + L("No recent quota data from this provider.") : head + "\n" + rows.joined(separator: "\n")
    }
}

/// Two concentric rings: outer for the 5-hour window, inner for the week, each in the color of its level.
struct UsageRings: View {
    let short: ModelUsage.Limit?
    let weekly: ModelUsage.Limit?
    var size: CGFloat = 22
    var width: CGFloat = 2.6

    var body: some View {
        ZStack {
            ring(short, diameter: size)
            ring(weekly, diameter: size - width * 2 - 3)
        }
        .frame(width: size, height: size)
    }

    private func ring(_ limit: ModelUsage.Limit?, diameter: CGFloat) -> some View {
        let fraction = limit.map { $0.reached ? 1 : ($0.fraction ?? 0) } ?? 0
        return ZStack {
            Circle().stroke(.ink.opacity(0.13), lineWidth: width)
            if limit != nil {
                Circle().trim(from: 0, to: max(0.02, fraction))
                    .stroke(UsageGauge.color(fraction), style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.5), value: fraction)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

/// Refresh beside the gauges: Codex is read again from its logs, Claude answers one tiny Haiku request.
struct UsageRefreshButton: View {
    @ObservedObject private var usage = ModelUsage.shared

    var body: some View {
        Button { usage.refreshNow() } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 14, weight: .semibold))
                .rotationEffect(.degrees(usage.refreshing ? 360 : 0))
                .animation(usage.refreshing && !Motion.reduced
                           ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: usage.refreshing)
                .foregroundStyle(.ink.opacity(usage.refreshing ? 0.4 : 0.65))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(usage.refreshing)
        .help(L("Refresh usage"))
        .accessibilityLabel(L("Refresh usage"))
    }
}
