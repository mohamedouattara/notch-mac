import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Usage of both subscriptions side by side: for each agent, its 5-hour and weekly windows (share, bar, time left
/// and reset time), its plan, credits or unused reset, and the page where resets are used. Tokens used in Notch
/// since launch are folded at the bottom.
struct ModelUsageView: View {
    /// Agent in use in the chat.
    var selected: AIAgent = .claudeCode
    @ObservedObject private var usage = ModelUsage.shared
    @State private var showTokens = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Subscription usage")).font(.system(size: 15, weight: .semibold))
                    Text(summary).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { usage.refreshNow() } label: {
                    Label(usage.refreshing ? L("Refreshing…") : L("Refresh"), systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .disabled(usage.refreshing)
                .help(L("Codex: read again from its logs. Claude: one tiny Haiku request returns the current windows."))
            }
            HStack(alignment: .top, spacing: 12) {
                ForEach(AIAgent.chatAgents) { agent in card(agent) }
            }
            DisclosureGroup(isExpanded: $showTokens) { tokens.padding(.top, 6) } label: {
                Text(L("Tokens used in Notch since launch")).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 560)
        .onAppear { usage.refreshFromDisk() }
    }

    /// "Claude 67 % · Codex 16 % of the 5-hour window": the overall state in one line.
    private var summary: String {
        AIAgent.chatAgents.compactMap { agent -> String? in
            guard let short = usage.windows(agent).first(where: \.isShort), let f = short.fraction else { return nil }
            return (agent == .claudeCode ? "Claude" : "Codex") + " \(Int((f * 100).rounded())) %"
        }.joined(separator: " · ") + " " + L("of the 5-hour window")
    }

    private func card(_ agent: AIAgent) -> some View {
        let windows = usage.windows(agent)
        let short = windows.first(where: \.isShort)
        let weekly = windows.first(where: \.isWeekly)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if let icon = AppIcons.icon(agent.appBundle) { Image(nsImage: icon).resizable().frame(width: 20, height: 20) }
                Text(agent.title).font(.system(size: 13, weight: .semibold))
                if agent == selected {
                    Text(L("In use")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(.quaternary))
                }
                Spacer()
                UsageRings(short: short, weekly: weekly, size: 34, width: 3.5)
            }
            if short == nil && weekly == nil {
                Text(L("No recent quota data from this provider.")).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let short { windowRow(L("5-hour window"), short) }
            if let weekly { windowRow(L("Weekly window"), weekly) }
            ForEach(windows.filter { !$0.isShort && !$0.isWeekly }, id: \.window) { windowRow(window($0.window), $0) }
            Divider()
            resetInfo(agent)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(agent == selected ? Color.accentColor.opacity(0.45) : .clear, lineWidth: 1.5))
    }

    private func windowRow(_ title: String, _ limit: ModelUsage.Limit) -> some View {
        let fraction = limit.reached ? 1 : (limit.fraction ?? 0)
        return TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    Text(limit.reached ? L("Limit reached") : limit.fraction == nil ? "—" : "\(Int((fraction * 100).rounded())) %")
                        .font(.system(size: 16, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(fraction >= 0.7 ? UsageGauge.color(fraction) : .primary)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule().fill(UsageGauge.color(fraction)).frame(width: max(4, geo.size.width * fraction))
                            .animation(.easeOut(duration: 0.5), value: fraction)
                    }
                }
                .frame(height: 6)
                if let reset = limit.resetsAt {
                    Text(String(format: L("Resets in %@ · %@"), UsageGauge.countdown(to: reset, now: context.date),
                                reset.formatted(date: .abbreviated, time: .shortened)))
                        .font(.system(size: 10.5)).foregroundStyle(.secondary)
                } else {
                    Text(L("New window: starts with the next request")).font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var tokens: some View {
        if usage.counts.isEmpty {
            Text(L("Usage appears after the first model response.")).font(.caption).foregroundStyle(.secondary)
        }
        ForEach(usage.counts.keys.sorted { ($0.agent.rawValue, $0.name) < ($1.agent.rawValue, $1.name) }) { model in
            if let counts = usage.counts[model] {
                HStack {
                    Text((model.agent == .claudeCode ? "Claude · " : "Codex · ") + (model.name.isEmpty ? L("Default model") : model.name))
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text(String(format: L("%@ input · %@ output · %@ cached"),
                                counts.input.formatted(), counts.output.formatted(), counts.cached.formatted()))
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Resets and credits: what the CLIs expose, and the provider page where a reset is used.
    @ViewBuilder private func resetInfo(_ agent: AIAgent) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if agent == .claudeCode {
                switch usage.claudeUnusedReset {
                case true?: Label(L("An unused limit reset is available"), systemImage: "gift").foregroundStyle(.green)
                case false?: Label(L("No unused limit reset"), systemImage: "gift")
                case nil: Label(L("Reset balance: not reported by Claude Code"), systemImage: "gift")
                }
            } else if let plan = usage.codexPlan {
                Label([plan.plan.map { L("Plan") + " " + $0.capitalized }, plan.credits.map { String(format: L("Credits: %@"), $0) }]
                        .compactMap { $0 }.joined(separator: " · "), systemImage: "creditcard")
            }
            Link(destination: URL(string: agent == .codex ? "https://chatgpt.com/codex/settings/usage" : "https://claude.ai/settings/usage")!) {
                Label(L("Manage usage and resets"), systemImage: "arrow.up.right.square")
            }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private func window(_ value: String) -> String {
        switch value {
        case "300", "five_hour": L("5-hour window")
        case "10080", "seven_day": L("Weekly window")
        case "seven_day_sonnet": L("Weekly · Sonnet")
        case "seven_day_opus": L("Weekly · Opus")
        case "":
            L("Current window")
        default:
            if let minutes = Int(value) { String(format: L("%d-minute window"), minutes) }
            else { value.replacingOccurrences(of: "_", with: " ") }
        }
    }
}

struct ChatImagePreview: View {
    let artifact: ChatImage
    @State private var saving = false
    @State private var saveError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ChatImageView(url: artifact.url)
                .frame(maxWidth: 480).frame(height: 210)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .accessibilityLabel(artifact.name)
            HStack(spacing: 12) {
                Button { NSWorkspace.shared.open(artifact.url) } label: {
                    Label(artifact.name, systemImage: "arrow.up.right.square").lineLimit(1)
                }
                Spacer(minLength: 4)
                Button(action: download) {
                    Label(L("Download"), systemImage: "arrow.down.to.line")
                }
                .disabled(saving)
            }
            .font(.caption).buttonStyle(.plain)
            .frame(maxWidth: 480)
            if saveError {
                Label(L("Could not save the generated image."), systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func download() {
        let source = artifact.url
        let panel = NSSavePanel()
        panel.nameFieldStringValue = artifact.name
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        if let type = UTType(filenameExtension: source.pathExtension) { panel.allowedContentTypes = [type] }
        saving = true
        saveError = false
        panel.begin { response in
            guard response == .OK, let destination = panel.url else { saving = false; return }
            Task {
                let saved = await Task.detached(priority: .userInitiated) {
                    do {
                        try Data(contentsOf: source).write(to: destination, options: .atomic)
                        return true
                    } catch {
                        return false
                    }
                }.value
                saving = false
                saveError = !saved
            }
        }
    }
}

private struct ChatImageView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSImageView {
        let image = NSImageView()
        // A vector image has a small nominal size: let it fill the frame.
        let vector = ChatImage.isSVG(url)
        image.imageScaling = vector ? .scaleProportionallyUpOrDown : .scaleProportionallyDown
        image.image = vector ? ChatImage.thumbnail(url, maxPixel: 1600, opaque: true).map { NSImage(cgImage: $0, size: .zero) }
                             : NSImage(contentsOf: url)
        if vector {
            image.wantsLayer = true
            image.layer?.backgroundColor = NSColor.white.cgColor   // SVG drawings assume a white page
        }
        image.animates = url.pathExtension.lowercased() == "gif" && !Motion.reduced
        return image
    }

    func updateNSView(_ view: NSImageView, context: Context) {}
    static func dismantleNSView(_ view: NSImageView, coordinator: ()) { view.animates = false }
}
