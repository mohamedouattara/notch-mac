import Foundation
import SwiftUI

/// What the agent's command is really doing, seen by macOS: neither Codex nor Claude Code report a command's output
/// until it ends, so a long script only showed "Working… 2 min 52 s". Notch launched the agent, so it can watch the
/// processes under it: the command, its children (python, curl…), the processor time they use and their memory.
/// A command that uses no processor for a while is waiting (network, a lock, an input) — or stuck.
///
/// Sampled every 2 s, only while the progress is shown (Advanced mode, an answer running); nothing runs otherwise.
struct RunningProcess: Identifiable, Equatable {
    let id: Int32
    let parent: Int32
    let command: String
    var cpu: Double
    var memoryMB: Int
    var seconds: Int
    var depth = 0
}

@MainActor
final class CommandMonitor: ObservableObject {
    @Published private(set) var processes: [RunningProcess] = []
    /// Processor use of the whole command, one value per sample (the last minute).
    @Published private(set) var history: [Double] = []
    /// Seconds in a row without processor use.
    @Published private(set) var idleSeconds = 0

    private var root: (() -> Int32?)?
    private var timer: Timer?
    static let interval: TimeInterval = 2

    var totalCPU: Double { processes.reduce(0) { $0 + $1.cpu } }
    var memoryMB: Int { processes.reduce(0) { $0 + $1.memoryMB } }
    /// The command that started it all (the shell's first child, or the shell itself).
    var main: RunningProcess? { processes.first { $0.depth == 1 } ?? processes.first }

    /// Starts sampling the processes under the agent (`root` gives its pid, which changes from turn to turn).
    func watch(_ root: @escaping () -> Int32?) {
        stop()
        self.root = root
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        root = nil
        processes = []; history = []; idleSeconds = 0
    }

    private func sample() {
        guard let root = root?() else { processes = []; return }
        Task.detached(priority: .utility) {
            let table = Self.table()
            await MainActor.run { [weak self] in self?.update(table, root: root) }
        }
    }

    private func update(_ table: [RunningProcess], root: Int32) {
        // The agent's own helpers (MCP servers, the browser bridge) are not the command.
        let helpers = ["node ", "mcp", "playwright", "codex-approval", "codex app-server"]
        var children: [Int32: [RunningProcess]] = [:]
        for p in table { children[p.parent, default: []].append(p) }
        var found: [RunningProcess] = []
        func walk(_ pid: Int32, depth: Int) {
            for var child in children[pid] ?? [] {
                if child.command.contains("<defunct>") { continue }   // finished, not yet collected
                if depth == 0, helpers.contains(where: { child.command.contains($0) }) { continue }
                child.depth = depth
                found.append(child)
                walk(child.id, depth: depth + 1)
            }
        }
        walk(root, depth: 0)
        // Depth 0 is the agent's shell (zsh -lc …); its descendants are the command and what it starts.
        processes = found
        let cpu = found.reduce(0) { $0 + $1.cpu }
        history = Array((history + [cpu]).suffix(30))
        idleSeconds = found.isEmpty ? 0 : (cpu < 0.5 ? idleSeconds + Int(Self.interval) : 0)
    }

    /// Every process of the Mac: pid, parent, processor %, memory, running time, command.
    nonisolated static func table() -> [RunningProcess] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-A", "-o", "pid=,ppid=,pcpu=,rss=,etime=,command="]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
            let f = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard f.count == 6, let pid = Int32(f[0]), let ppid = Int32(f[1]) else { return nil }
            return RunningProcess(id: pid, parent: ppid, command: String(f[5]), cpu: Double(f[2]) ?? 0,
                                  memoryMB: (Int(f[3]) ?? 0) / 1024, seconds: seconds(String(f[4])))
        }
    }

    /// "1-02:03:04", "02:03:04" or "03:04" → seconds.
    nonisolated static func seconds(_ etime: String) -> Int {
        let dayParts = etime.split(separator: "-")
        let days = dayParts.count == 2 ? Int(dayParts[0]) ?? 0 : 0
        let clock = (dayParts.last ?? "").split(separator: ":").compactMap { Int($0) }
        let s = clock.reversed().enumerated().reduce(0) { $0 + $1.element * [1, 60, 3600][min($1.offset, 2)] }
        return days * 86_400 + s
    }

    /// The command as people read it: the shell wrapper (`/bin/zsh -lc …`) taken off.
    static func readable(_ command: String) -> String {
        var c = command
        for prefix in ["/bin/zsh -lc ", "/bin/bash -lc ", "/bin/zsh -c ", "/bin/bash -c ", "bash -lc ", "zsh -lc "] where c.hasPrefix(prefix) {
            c = String(c.dropFirst(prefix.count))
        }
        c = c.trimmingCharacters(in: CharacterSet(charactersIn: "'\" "))
        // A program given by its full path reads by its name: "/…/Python.app/Contents/MacOS/Python -c …" → "Python -c …".
        if c.hasPrefix("/"), let space = c.firstIndex(of: " ") ?? Optional(c.endIndex) {
            c = URL(fileURLWithPath: String(c[..<space])).lastPathComponent + c[space...]
        }
        return c
    }
}

/// Under the working line, in Advanced mode: the command running now, whether it is active, and its processes.
struct CommandProgressView: View {
    @ObservedObject var monitor: CommandMonitor
    @State private var expanded = false

    var body: some View {
        if let main = monitor.main {
            let idle = monitor.idleSeconds >= 20
            VStack(alignment: .leading, spacing: 6) {
                Button { withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                        Image(systemName: "terminal").foregroundStyle(ToolTint.terminal)
                        Text(CommandMonitor.readable(main.command)).font(.system(size: 12, design: .monospaced))
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 6)
                        Sparkline(values: monitor.history).frame(width: 60, height: 16)
                        Text(idle ? String(format: L("waiting %@"), Self.duration(monitor.idleSeconds))
                                  : String(format: L("active · CPU %d %%"), Int(monitor.totalCPU.rounded())))
                            .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(idle ? Color.notchWarning : Color.notchSuccess)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(idle ? L("No processor use for a while: the command is waiting (network, a lock, an input) or stuck.")
                           : L("The command is using the processor: it is working."))
                if expanded {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(monitor.processes) { p in
                            HStack(spacing: 8) {
                                Text(String(repeating: "  ", count: p.depth) + CommandMonitor.readable(p.command))
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 6)
                                Text("\(Int(p.cpu.rounded())) %").frame(width: 42, alignment: .trailing)
                                Text("\(p.memoryMB) Mo").frame(width: 60, alignment: .trailing)
                                Text(Self.duration(p.seconds)).frame(width: 64, alignment: .trailing)
                            }
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(.ink.opacity(0.75))
                        }
                    }
                    .padding(8)
                    .card(radius: DS.rowRadius)
                }
            }
            .padding(.top, 2)
        }
    }

    static func duration(_ s: Int) -> String {
        s < 60 ? "\(s) s" : s < 3600 ? "\(s / 60) min \(s % 60) s" : "\(s / 3600) h \(s % 3600 / 60) min"
    }
}

/// Processor use over the last minute, as a small line.
struct Sparkline: View {
    let values: [Double]
    var body: some View {
        GeometryReader { g in
            let top = max(values.max() ?? 1, 10)
            Path { path in
                for (i, v) in values.enumerated() {
                    let x = values.count > 1 ? g.size.width * CGFloat(i) / CGFloat(values.count - 1) : 0
                    let y = g.size.height * (1 - CGFloat(v / top))
                    i == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
                }
            }
            .stroke(ToolTint.terminal, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
