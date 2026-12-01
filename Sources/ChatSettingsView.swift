import SwiftUI

/// Chat display settings in a panel that stays open while you change them (a menu closed after every choice).
/// Every change applies at once, behind the panel.
struct ChatSettingsView: View {
    @ObservedObject var chat: ChatSession
    let detached: Bool
    let onResize: (ChatResize) -> Void
    @AppStorage(ChatTypography.key) private var textSize = ChatTypography.standard
    @AppStorage(ChatTypography.fontKey) private var font = ChatFont.system
    @AppStorage(ChatTypography.widthKey) private var columnWidth = ChatWidth.standard
    @AppStorage(ChatTypography.bubbleKey) private var bubbleStyle = ChatBubbleStyle.neutral
    @AppStorage(IslandAppearance.key) private var appearance = IslandAppearance.system
    @AppStorage(UsageStyle.key) private var usageStyle = UsageStyle.bars
    @AppStorage("usageWindow.claudeCode") private var claudeWindow = UsageWindowChoice.both
    @AppStorage("usageWindow.codex") private var codexWindow = UsageWindowChoice.both

    @AppStorage(UIMode.key) private var mode = UIMode.simple
    @AppStorage(AssistantMode.enabledKey) private var assistantOn = false
    @AppStorage(AssistantMode.excludedKey) private var assistantExcluded = ""
    @AppStorage(AssistantMode.autonomyKey) private var autonomy = AssistantAutonomy.ask
    @AppStorage(Speech.voiceKey) private var speechVoice = Speech.systemVoice
    @ObservedObject private var rules = ApprovalRules.shared
    @AppStorage(AccentChoice.key) private var accent = AccentChoice.violet
    @AppStorage(ClipboardOffer.enabledKey) private var clipboardOffer = true
    @AppStorage(AnswerLanguage.key) private var answerLanguage = AnswerLanguage.auto
    @AppStorage(ClipboardOffer.secondsKey) private var clipboardSeconds = 10.0
    @AppStorage(KeepAwake.enabledKey) private var keepScreenOn = false
    @AppStorage(KeepAwake.powerOnlyKey) private var keepScreenOnPowerOnly = true
    /// The settings come in three tabs, so the panel stays short; the last one opened comes back.
    @AppStorage("chatSettingsTab") private var tab = SettingsTab.display
    @AppStorage(IslandScreen.key) private var islandScreen = IslandScreen.builtIn
    @AppStorage(Knowledge.enabledKey) private var knowledgeOn = true
    @AppStorage(Knowledge.memoryKey) private var memoryOn = true
    @AppStorage(AnswerStyle.key) private var answerStyle = AnswerStyle.standard
    @AppStorage(ClaudeAdvisor.key) private var advisor = ClaudeAdvisor.off

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("", selection: $tab) {
                ForEach(SettingsTab.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            switch tab {
            case .display:
                section(L("Mode"), "person.crop.circle") {
                    row(L("Display"), "eye") {
                        Picker("", selection: $mode) { ForEach(UIMode.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                    }
                    Text(mode == .simple ? L("The essentials, in plain words: fewer buttons and settings. Advanced shows every detail and every setting.")
                                         : L("Every detail and setting: usage windows, tokens, effort, all models, knowledge graph, formatting, voice, rules."))
                        .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 26).fixedSize(horizontal: false, vertical: true)
                }
                section(L("Text"), "textformat") {
                    row(L("Size"), "textformat.size") {
                        HStack(spacing: 8) {
                            Button { ChatTypography.step(-1) } label: { Image(systemName: "textformat.size.smaller") }
                                .help(L("Smaller text (⌘−)"))
                            Text("\(Int(ChatTypography.clamp(textSize))) pt").monospacedDigit().frame(width: 44)
                            Button { ChatTypography.step(1) } label: { Image(systemName: "textformat.size.larger") }
                                .help(L("Larger text (⌘+)"))
                            Button { ChatTypography.reset() } label: { Label(L("Default"), systemImage: "arrow.uturn.backward") }.disabled(textSize == ChatTypography.standard)
                        }
                    }
                    row(L("Font"), "character") {
                        Picker("", selection: $font) { ForEach(ChatFont.allCases) { Text($0.shortTitle).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden()
                    }.advanced(mode)
                    row(L("Reading width"), "arrow.left.and.right.text.vertical") {
                        Picker("", selection: $columnWidth) { ForEach(ChatWidth.allCases) { Text($0.shortTitle).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden()
                    }.advanced(mode)
                }
                section(L("Appearance"), "paintpalette") {
                    row(L("Color"), "paintbrush") {
                        HStack(spacing: 8) {
                            ForEach(AccentChoice.allCases) { choice in
                                Button { accent = choice } label: {
                                    Circle().fill(choice.color).frame(width: 18, height: 18)
                                        .overlay(Circle().strokeBorder(.white, lineWidth: accent == choice ? 2 : 0))
                                        .overlay(Circle().strokeBorder(choice.color, lineWidth: accent == choice ? 1 : 0).padding(-3))
                                }
                                .buttonStyle(.notch).help(choice.title).accessibilityLabel(choice.title)
                            }
                        }
                    }
                    row(L("Theme"), "circle.lefthalf.filled") {
                        Picker("", selection: $appearance) {
                            ForEach(IslandAppearance.allCases) { Label($0.shortTitle, systemImage: $0.symbol).tag($0) }
                        }
                            .pickerStyle(.segmented).labelsHidden()
                    }
                    row(L("Your messages"), "bubble.right") {
                        Picker("", selection: $bubbleStyle) { ForEach(ChatBubbleStyle.allCases) { Text($0.shortTitle).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden()
                    }.advanced(mode)
                }
            case .assistant:
                section(L("Assistant mode"), "waveform") {
                    row(L("Like Siri"), "mic.fill") {
                        Toggle(L("Hold ⌃⌥Space and speak"), isOn: $assistantOn).toggleStyle(.switch).controlSize(.mini)
                    }
                    if assistantOn {
                        row(L("Tools"), "wrench.and.screwdriver") {
                            HStack(spacing: 10) {
                                ForEach(AssistantTool.allCases) { tool in
                                    Toggle(isOn: Binding(get: { _ = assistantExcluded; return AssistantMode.uses(tool) },
                                                         set: { chat.setAssistantTool(tool, $0) })) {
                                        Label(tool.title.capitalized, systemImage: tool.symbol)
                                    }
                                    .toggleStyle(.checkbox)
                                }
                            }
                        }
                        Text(L("Turned on with assistant mode. Untick a tool to keep it out of the assistant's reach."))
                            .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 26).fixedSize(horizontal: false, vertical: true)
                        row(L("Autonomy"), "lock.shield") {
                            Picker("", selection: $autonomy) { ForEach(AssistantAutonomy.allCases) { Text($0.title).tag($0) } }
                                .pickerStyle(.segmented).labelsHidden().frame(width: 300)
                        }
                        Text(autonomy.detail).font(.system(size: 11))
                            .foregroundStyle(autonomy == .full ? Color.notchWarning : .secondary)
                            .fixedSize(horizontal: false, vertical: true).padding(.leading, 26)
                    }
                }
                section(L("Claude's advisor"), "person.2.wave.2") {
                    row(L("Advisor"), "sparkle.magnifyingglass") {
                        Picker("", selection: $advisor) { ForEach(ClaudeAdvisor.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 220)
                    }
                    Text(advisor == .off
                         ? L("A stronger Claude model can guide the one answering at key moments (planning, hard steps): better answers on complex work, more of your Claude usage.")
                         : String(format: L("%@ guides %@ at key moments. Each consultation uses more of your Claude usage. Codex has no advisor."),
                                  advisor.title, ListFormatter.localizedString(byJoining: advisor.appliesTo)))
                        .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 26).fixedSize(horizontal: false, vertical: true)
                }
                section(L("Answers"), "character.bubble") {
                    row(L("Knowledge"), "point.3.connected.trianglepath.dotted") {
                        Toggle(L("Build a glossary of each conversation"), isOn: $knowledgeOn).toggleStyle(.switch).controlSize(.mini)
                    }.advanced(mode)
                    row(L("Memory"), "brain") {
                        Toggle(L("Remind the agent of past conversations on the same subject"), isOn: $memoryOn)
                            .toggleStyle(.switch).controlSize(.mini)
                    }.advanced(mode)
                    row(L("Style"), "graduationcap") {
                        Picker("", selection: $answerStyle) { ForEach(AnswerStyle.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                    }
                    Text(answerStyle.summary)
                        .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 26).fixedSize(horizontal: false, vertical: true)
                    row(L("Language"), "globe") {
                        Picker("", selection: $answerLanguage) { ForEach(AnswerLanguage.allCases) { Text($0.title).tag($0) } }
                            .labelsHidden().frame(width: 200)
                    }
                }
                section(L("Reading aloud"), "speaker.wave.2") {
                    row(L("Voice"), "person.wave.2") {
                        Picker("", selection: $speechVoice) {
                            Text(L("macOS system voice (can be Siri)")).tag(Speech.systemVoice)
                            Text(L("Best installed voice")).tag("")
                            ForEach(Speech.goodVoices, id: \.identifier) { v in
                                Text("\(v.name) · \(v.language)" + (v.quality == .premium ? " · Premium" : "")).tag(v.identifier)
                            }
                        }
                        .labelsHidden().frame(width: 220)
                    }
                    HStack {
                        Spacer().frame(width: 26)
                        Text(L("The most natural: choose a Siri voice as macOS system voice (Accessibility › Spoken Content › System voice), or download a Premium voice there."))
                            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button(L("Open macOS settings")) {
                            let urls = ["x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent",
                                        "x-apple.systempreferences:com.apple.preference.universalaccess"]
                            for raw in urls { if let url = URL(string: raw), NSWorkspace.shared.open(url) { break } }
                        }
                    }
                }.advanced(mode)
                section(L("Approvals"), "checkmark.shield") {
                    if rules.rules.isEmpty {
                        Text(L("No command is always allowed. Use « Always allow » on an approval card."))
                            .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 26).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(rules.rules, id: \.self) { rule in
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.notchSuccess).frame(width: 18)
                            Text(rule.replacingOccurrences(of: "Bash: ", with: "")).font(.system(size: 12, design: .monospaced))
                            Spacer()
                            Button { rules.remove(rule) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.notch).foregroundStyle(.secondary).help(L("Ask again for this command"))
                        }
                    }
                }.advanced(mode)
            case .general:
                if mode == .advanced {
                    section(L("Usage in the header"), "gauge.with.dots.needle.33percent") {
                        row(L("Style"), "chart.bar.xaxis") {
                            Picker("", selection: $usageStyle) {
                                ForEach(UsageStyle.allCases) { Label($0.shortTitle, systemImage: $0.symbol).tag($0) }
                            }
                                .pickerStyle(.segmented).labelsHidden()
                        }
                        row("Claude Code", app: AIAgent.claudeCode.appBundle) {
                            Picker("", selection: $claudeWindow) { ForEach(UsageWindowChoice.allCases) { Text($0.shortTitle).tag($0) } }
                                .pickerStyle(.segmented).labelsHidden()
                        }
                        row("Codex", app: AIAgent.codex.appBundle) {
                            Picker("", selection: $codexWindow) { ForEach(UsageWindowChoice.allCases) { Text($0.shortTitle).tag($0) } }
                                .pickerStyle(.segmented).labelsHidden()
                        }
                    }
                }
                section(L("Clipboard"), "doc.on.clipboard") {
                    row(L("When I copy or take a screenshot"), "sparkles") {
                        Toggle(L("Offer actions in the notch"), isOn: $clipboardOffer).toggleStyle(.switch).controlSize(.mini)
                    }
                    if clipboardOffer, mode == .advanced {
                        row(L("Shown for"), "timer") {
                            Picker("", selection: $clipboardSeconds) {
                                Text("5 s").tag(5.0); Text("10 s").tag(10.0); Text("20 s").tag(20.0)
                            }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 180)
                        }
                    }
                }
                section(L("Screen"), "display") {
                    row(L("Stay on"), "sun.max") {
                        Toggle(L("While an answer is in progress"), isOn: $keepScreenOn).toggleStyle(.switch).controlSize(.mini)
                            .onChange(of: keepScreenOn) { _, _ in KeepAwake.refresh() }
                    }
                    if keepScreenOn {
                        row(L("Battery"), "powerplug") {
                            Toggle(L("Only on power adapter"), isOn: $keepScreenOnPowerOnly).toggleStyle(.switch).controlSize(.mini)
                                .onChange(of: keepScreenOnPowerOnly) { _, _ in KeepAwake.refresh() }
                        }
                        Text(L("The screen stays on until the answer ends, then sleeps as usual. Closing the lid still puts the Mac to sleep."))
                            .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 26)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                section(L("Screens"), "display.2") {
                    row(L("Show Notch on"), "macbook.and.display") {
                        Picker("", selection: $islandScreen) { ForEach(IslandScreen.allCases) { Text($0.title).tag($0) } }
                            .pickerStyle(.segmented).labelsHidden().frame(width: 230)
                    }
                    Text(islandScreen == .builtIn ? L("The Mac's screen, in its notch (the main screen when the lid is closed).")
                         : islandScreen == .main ? L("The screen with the menu bar. Without a notch, Notch is a pill at the top center.")
                         : L("Notch moves to the screen of the app you switch to. Without a notch, it is a pill at the top center."))
                        .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 26).fixedSize(horizontal: false, vertical: true)
                }
                section(L("Window"), "macwindow") {
                    HStack(spacing: 8) {
                        if !detached {
                            Button { onResize(.adjust(CGSize(width: -120, height: -80))) } label: { Label(L("Smaller"), systemImage: "arrow.down.right.and.arrow.up.left") }
                            Button { onResize(.adjust(CGSize(width: 120, height: 80))) } label: { Label(L("Larger"), systemImage: "arrow.up.left.and.arrow.down.right") }
                            Button { onResize(.maximize) } label: { Label(L("Maximize"), systemImage: "rectangle.inset.filled") }
                            Button { onResize(.reset) } label: { Label(L("Reset"), systemImage: "arrow.counterclockwise") }
                        }
                        Spacer()
                        Button { chat.detached.toggle() } label: {
                            Label(detached ? L("Attach") : L("Detach"), systemImage: detached ? "pip.enter" : "pip.exit")
                        }
                    }
                }
            }
        }
        .controlSize(.small)
        .padding(DS.gutter)
        .frame(width: 500, alignment: .top)
        // Opaque: through the translucent popover, a colored message behind made a blurred stain on the settings.
        .background(Color.islandBackground)
        .tint(Color.notchAccent)
    }

    private func section(_ title: String, _ symbol: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title, symbol: symbol)
            content()
        }
    }

    /// A setting: its icon (a symbol, or the agent's app icon), its name, then the control.
    private func row(_ title: String, _ symbol: String? = nil, app: String? = nil, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 8) {
            Group {
                if let app, let icon = AppIcons.icon(app) { Image(nsImage: icon).resizable().frame(width: 15, height: 15) }
                else if let symbol { Image(systemName: symbol).foregroundStyle(Color.notchAccent.opacity(0.85)) }
            }
            .frame(width: 18)
            Text(title).font(.system(size: 12)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .frame(width: 104, alignment: .leading)
            control()
            Spacer(minLength: 0)
        }
    }
}

extension ChatFont { var shortTitle: String { self == .system ? L("System") : self == .rounded ? L("Rounded") : L("Serif") } }
extension ChatWidth {
    var shortTitle: String {
        switch self { case .narrow: L("Narrow"); case .standard: L("Standard"); case .wide: L("Wide"); case .full: L("Full") }
    }
}
extension ChatBubbleStyle { var shortTitle: String { self == .accent ? L("Accent") : L("Gray") } }
extension IslandAppearance {
    // "Light" alone already means "light task" in the French table: the short theme names are spelled here.
    var shortTitle: String {
        let fr = AppLanguage.resolved == .fr
        switch self { case .system: return L("System"); case .light: return fr ? "Clair" : "Light"; case .dark: return fr ? "Sombre" : "Dark" }
    }
}
extension UsageStyle { var shortTitle: String { switch self { case .bars: L("Bars"); case .rings: L("Rings"); case .remaining: L("Remaining") } } }
extension UsageWindowChoice {
    var shortTitle: String {
        switch self { case .auto: L("Auto"); case .short: L("5 h"); case .weekly: L("Wk"); case .both: L("Both"); case .hidden: L("Off") }
    }
}

extension IslandAppearance { var symbol: String { switch self { case .system: "circle.lefthalf.filled"; case .light: "sun.max"; case .dark: "moon" } } }
extension UsageStyle { var symbol: String { switch self { case .bars: "chart.bar.fill"; case .rings: "circle.circle"; case .remaining: "hourglass" } } }

/// Tabs of the chat settings: how it looks, how the assistant behaves, and the rest.
enum SettingsTab: String, CaseIterable, Identifiable {
    case display, assistant, general
    var id: String { rawValue }
    var title: String {
        switch self { case .display: L("Display"); case .assistant: L("Assistant"); case .general: L("General") }
    }
    var symbol: String {
        switch self { case .display: "textformat"; case .assistant: "waveform"; case .general: "gearshape" }
    }
}

extension View {
    /// Shown in Advanced mode only (Simple keeps the essentials).
    @ViewBuilder func advanced(_ mode: UIMode) -> some View {
        if mode == .advanced { self }
    }
}
