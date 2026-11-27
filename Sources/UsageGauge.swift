import SwiftUI

/// Usage of the agent in use, in the chat header: the 5-hour window and the weekly one, as two short bars.
/// Green, then orange from 70 %, red from 90 %. A click opens the details for both agents.
struct UsageGauge: View {
    let agent: AIAgent
    @ObservedObject private var usage = ModelUsage.shared

    var body: some View {
        let windows = usage.windows(agent)
        let short = windows.first(where: \.isShort)
        let weekly = windows.first(where: \.isWeekly)
        HStack(spacing: 8) {
            if short == nil && weekly == nil {
                Image(systemName: "chart.bar.xaxis").font(.system(size: 14, weight: .semibold))
            } else {
                if let short { bar(L("5 h"), short) }
                if let weekly { bar(L("Week"), weekly) }
            }
        }
        .foregroundStyle(.ink.opacity(0.75))
        .padding(.horizontal, 10).frame(height: 30)
        .background(Capsule().fill(.ink.opacity(0.07)))
        .help(help(short: short, weekly: weekly))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(help(short: short, weekly: weekly))
    }

    private func bar(_ title: String, _ limit: ModelUsage.Limit) -> some View {
        let fraction = limit.reached ? 1 : (limit.fraction ?? 0)
        return HStack(spacing: 4) {
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.ink.opacity(0.55))
            ZStack(alignment: .leading) {
                Capsule().fill(.ink.opacity(0.15))
                Capsule().fill(Self.color(fraction)).frame(width: max(3, 30 * fraction))
            }
            .frame(width: 30, height: 6)
            Text(limit.fraction == nil && !limit.reached ? "—" : "\(Int((fraction * 100).rounded())) %")
                .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
        }
    }

    static func color(_ fraction: Double) -> Color {
        Color(nsColor: fraction >= 0.9 ? .systemRed : fraction >= 0.7 ? .systemOrange : .systemGreen)
    }

    private func help(short: ModelUsage.Limit?, weekly: ModelUsage.Limit?) -> String {
        func line(_ name: String, _ l: ModelUsage.Limit?) -> String? {
            guard let l else { return nil }
            let share = l.reached ? L("Limit reached") : l.fraction.map { "\(Int(($0 * 100).rounded())) %" } ?? "—"
            let reset = l.resetsAt.map { " · " + String(format: L("Resets %@"), $0.formatted(date: .abbreviated, time: .shortened)) } ?? ""
            return name + " : " + share + reset
        }
        let lines = [line(L("5-hour window"), short), line(L("Weekly window"), weekly)].compactMap { $0 }
        return lines.isEmpty ? L("Model usage") : agent.title + "\n" + lines.joined(separator: "\n") + "\n" + L("Click for details")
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
