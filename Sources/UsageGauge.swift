import SwiftUI

/// Usage of the agent in use, in the chat header: the 5-hour window and the weekly one, as two short bars.
/// Green, then orange from 70 %, red from 90 %. A click opens the details for both agents.
/// Usage of both agents at a glance, in the chat header: for each one, its icon, a double ring (outer: 5-hour
/// window, inner: week) and the two shares with the time left before each reset. The agent in use stands out.
struct UsageGauge: View {
    /// Agent answering in the chat.
    let agent: AIAgent
    @ObservedObject private var usage = ModelUsage.shared

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(AIAgent.chatAgents.enumerated()), id: \.element) { i, each in
                if i > 0 { Rectangle().fill(.ink.opacity(0.12)).frame(width: 1, height: 20) }
                AgentUsageBadge(agent: each, inUse: each == agent)
            }
        }
        .padding(.horizontal, 10).frame(height: 34)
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

/// One agent in the header: icon, double ring, and "5 h 67 % ↻ 1 h 50" over "Week 44 % ↻ 4 d 2 h".
struct AgentUsageBadge: View {
    let agent: AIAgent
    let inUse: Bool
    @ObservedObject private var usage = ModelUsage.shared

    var body: some View {
        let windows = usage.windows(agent)
        let short = windows.first(where: \.isShort)
        let weekly = windows.first(where: \.isWeekly)
        HStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                UsageRings(short: short, weekly: weekly, size: 22, width: 2.6)
                if let icon = AppIcons.icon(agent.appBundle) {
                    Image(nsImage: icon).resizable().frame(width: 11, height: 11)
                        .clipShape(RoundedRectangle(cornerRadius: 2.5))
                        .offset(x: 3, y: 3)
                }
            }
            if short == nil && weekly == nil {
                Text("—").font(.system(size: 11, weight: .medium)).foregroundStyle(.ink.opacity(0.45))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    line(L("5 h"), short)
                    line(L("Week"), weekly)
                }
            }
        }
        .opacity(inUse ? 1 : 0.62)
        .help(help(short: short, weekly: weekly))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(help(short: short, weekly: weekly))
    }

    @ViewBuilder private func line(_ title: String, _ limit: ModelUsage.Limit?) -> some View {
        if let limit {
            let fraction = limit.reached ? 1 : (limit.fraction ?? 0)
            TimelineView(.everyMinute) { context in
                HStack(spacing: 4) {
                    Text(title).foregroundStyle(.ink.opacity(0.45)).frame(width: 30, alignment: .leading)
                    Text(limit.fraction == nil && !limit.reached ? "—" : "\(Int((fraction * 100).rounded())) %")
                        .fontWeight(.semibold).monospacedDigit()
                        .foregroundStyle(fraction >= 0.7 ? UsageGauge.color(fraction) : .ink.opacity(0.85))
                        .frame(width: 34, alignment: .trailing)
                    if let reset = limit.resetsAt {
                        Text("↻ " + UsageGauge.countdown(to: reset, now: context.date)).monospacedDigit()
                            .foregroundStyle(.ink.opacity(0.42))
                    }
                }
            }
            .font(.system(size: 10.5))
            .lineLimit(1).fixedSize()
        }
    }

    private func help(short: ModelUsage.Limit?, weekly: ModelUsage.Limit?) -> String {
        func row(_ name: String, _ l: ModelUsage.Limit?) -> String? {
            guard let l else { return nil }
            let share = l.reached ? L("Limit reached") : l.fraction.map { "\(Int(($0 * 100).rounded())) %" } ?? "—"
            let reset = l.resetsAt.map { " · " + String(format: L("resets in %@ (%@)"), UsageGauge.countdown(to: $0),
                                                                 $0.formatted(date: .abbreviated, time: .shortened)) } ?? ""
            return name + " : " + share + reset
        }
        let rows = [row(L("5-hour window"), short), row(L("Weekly window"), weekly)].compactMap { $0 }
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
