import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ModelUsageView: View {
    /// Agent in use: listed first.
    var selected: AIAgent = .claudeCode
    @ObservedObject private var usage = ModelUsage.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L("Model usage")).font(.headline)
                    Spacer()
                    if usage.refreshing { ProgressView().controlSize(.small) }
                    Button { usage.refreshNow() } label: { Label(L("Refresh"), systemImage: "arrow.clockwise") }
                        .controlSize(.small)
                        .help(L("Codex: read again from its logs. Claude: one tiny Haiku request returns the current windows."))
                }
                Text(L("Tokens used in Notch since launch. Codex updates after each turn."))
                    .font(.caption).foregroundStyle(.secondary)
                if usage.counts.isEmpty {
                    Text(L("Usage appears after the first model response.")).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(AIAgent.chatAgents.sorted { a, _ in a == selected }) { agent in
                    let models = usage.counts.keys.filter { $0.agent == agent }.sorted { $0.name < $1.name }
                    let limits = (usage.limits[agent] ?? [:]).values
                        .filter { $0.resetsAt.map { $0 > Date() } ?? true }
                        .sorted { $0.window.localizedStandardCompare($1.window) == .orderedAscending }
                    Divider()
                    HStack {
                        Text(agent.title).font(.subheadline.weight(.semibold))
                        if agent == selected {
                            Text(L("In use")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(.quaternary))
                        }
                    }
                    ForEach(models) { model in
                        if let counts = usage.counts[model] {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(model.name.isEmpty ? L("Default model") : model.name)
                                    .font(.caption.weight(.semibold)).textSelection(.enabled)
                                Text(String(format: L("%@ input · %@ output · %@ cached"),
                                            counts.input.formatted(), counts.output.formatted(), counts.cached.formatted()))
                                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                    resetInfo(agent)
                    if limits.isEmpty {
                        Text(L("No recent quota data from this provider.")).font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(L("Subscription usage")).font(.caption.weight(.semibold))
                        ForEach(limits, id: \.window) { limit in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(window(limit.window))
                                    Spacer()
                                    if let fraction = limit.fraction {
                                        Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                                    } else if limit.reached {
                                        Text(L("Limit reached"))
                                    }
                                }.font(.caption)
                                if let fraction = limit.fraction {
                                    ProgressView(value: fraction).progressViewStyle(.linear).tint(UsageGauge.color(fraction))
                                        .accessibilityLabel(window(limit.window))
                                }
                                if let reset = limit.resetsAt {
                                    Text(String(format: L("Resets in %@ · %@"), UsageGauge.countdown(to: reset),
                                                reset.formatted(date: .abbreviated, time: .shortened))
                                         + (limit.observedAt.map { " · " + String(format: L("updated %@"), $0.formatted(.relative(presentation: .named))) } ?? ""))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 340, height: 420)
        .onAppear { usage.refreshFromDisk() }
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
