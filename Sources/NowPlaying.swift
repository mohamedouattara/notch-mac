import AppKit
import Combine

/// What is playing on the Mac (Music, Spotify, a browser tab, a podcast…), as shown by Control Center.
struct NowPlayingInfo: Equatable {
    var title: String
    var artist: String
    var album: String
    var app: String            // bundle identifier of the player
    var playing: Bool
    var duration: Double
    var elapsed: Double        // at `receivedAt`
    var receivedAt: Date
    var artwork: NSImage?

    /// Elapsed time now, extrapolated while playing.
    func elapsed(at date: Date) -> Double {
        let e = playing ? elapsed + date.timeIntervalSince(receivedAt) : elapsed
        return duration > 0 ? min(max(e, 0), duration) : max(e, 0)
    }

    static func == (a: Self, b: Self) -> Bool {
        a.title == b.title && a.artist == b.artist && a.album == b.album && a.app == b.app && a.playing == b.playing
            && a.duration == b.duration && a.elapsed == b.elapsed && a.artwork === b.artwork
    }
}

/// Now playing, read from the system media session.
///
/// Since macOS 15.4, MediaRemote only answers Apple-signed processes. A small JavaScript for Automation script,
/// run by `/usr/bin/osascript` (an Apple binary), reads it and writes one JSON line on stdout **only when something
/// changes** (track, play/pause, seek). It checks once per second during playback, every 3 s otherwise;
/// one check costs well under a millisecond. Notch extrapolates the elapsed time itself, without polling.
/// Commands (play/pause, next, previous) go through the same framework, in a one-shot `osascript`.
@MainActor
final class NowPlayingService: ObservableObject {
    static let shared = NowPlayingService()
    @Published private(set) var info: NowPlayingInfo?
    /// Feature switch (menu > Media).
    @Published var enabled = UserDefaults.standard.object(forKey: "mediaEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "mediaEnabled"); enabled ? start() : stop() }
    }

    private var watcherPID: pid_t = 0
    private var suspended = false
    private var retry: DispatchWorkItem?
    private var exitSource: DispatchSourceProcess?
    private var pipe: Pipe?   // kept alive: its read end delivers the watcher's lines
    private var buffer = Data()

    private static let watcher = #"""
    ObjC.import('Foundation');
    $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
    const R = $.NSClassFromString('MRNowPlayingRequest');
    const out = $.NSFileHandle.fileHandleWithStandardOutput;
    ObjC.bindFunction('getppid', ['int', []]);
    const K = k => 'kMRMediaRemoteNowPlayingInfo' + k;
    let last = '', lastTitle = null, lastPredicted = 0, lastAt = 0;
    while ($.getppid() === \#(getpid())) {
      let s = {loaded: false};
      try {
        const item = R.localNowPlayingItem;
        if (item && !item.isNil()) {
          const info = item.nowPlayingInfo;
          const get = k => { const v = info.objectForKey(K(k)); return (v && !v.isNil()) ? ObjC.unwrap(v) : null; };
          const player = R.localNowPlayingPlayerPath;
          s = {loaded: true, title: get('Title') || '', artist: get('Artist') || '', album: get('Album') || '',
               duration: get('Duration') || 0, elapsed: get('ElapsedTime') || 0, rate: get('PlaybackRate') || 0,
               playing: !!R.localIsPlaying,
               app: (player && !player.isNil()) ? (ObjC.unwrap(player.client.bundleIdentifier) || '') : ''};
          const ts = info.objectForKey(K('Timestamp'));
          if (s.playing && ts && !ts.isNil()) s.elapsed += Math.max(0, -ts.timeIntervalSinceNow) * (s.rate || 1);
          if (s.title !== lastTitle) {
            const art = info.objectForKey(K('ArtworkData'));
            if (art && !art.isNil() && art.length > 0) s.art = ObjC.unwrap(art.base64EncodedStringWithOptions(0));
          }
        }
      } catch (e) { s = {loaded: false}; }
      const now = Date.now() / 1000;
      const key = JSON.stringify([s.loaded, s.title, s.artist, s.app, s.playing, s.duration]);
      const predicted = lastPredicted + (s.playing ? now - lastAt : 0);
      if (key !== last || s.art || (s.loaded && Math.abs(predicted - s.elapsed) > 2)) {
        out.writeData($(JSON.stringify(s) + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
        last = key; lastTitle = s.title;
      }
      lastPredicted = s.elapsed || 0; lastAt = now;
      $.NSThread.sleepForTimeInterval(s.playing ? 1 : 3);
    }
    """#

    enum Command: Int { case play = 0, pause = 1, toggle = 2, next = 4, previous = 5 }

    private init() {}

    func setSuspended(_ value: Bool) {
        guard suspended != value else { return }
        suspended = value
        if value { stop() } else { start() }
    }

    func start() {
        guard enabled, !suspended, watcherPID == 0 else { return }
        retry?.cancel()
        retry = nil
        let pipe = Pipe()
        guard let pid = DisclaimedSpawn.run("/usr/bin/osascript", ["-l", "JavaScript", "-e", Self.watcher],
                                            stdout: pipe.fileHandleForWriting.fileDescriptor) else { return }
        try? pipe.fileHandleForWriting.close()
        watcherPID = pid
        self.pipe = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard !data.isEmpty else { h.readabilityHandler = nil; return }
            DispatchQueue.main.async {
                guard let self, self.watcherPID == pid else { return }
                self.consume(data)
            }
        }
        let exit = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        exit.setEventHandler { [weak self] in
            var status: Int32 = 0
            waitpid(pid, &status, 0)
            exit.cancel()
            guard let self, self.watcherPID == pid else { return }
            // Unexpected exit: restart after a pause (never in a tight loop).
            self.watcherPID = 0
            self.stop()
            let work = DispatchWorkItem { [weak self] in self?.start() }
            self.retry = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
        }
        exit.resume()
        exitSource = exit
    }

    func stop() {
        retry?.cancel()
        retry = nil
        let pid = watcherPID
        watcherPID = 0
        if pid > 0 { kill(pid, SIGTERM) }
        pipe?.fileHandleForReading.readabilityHandler = nil
        pipe = nil
        buffer.removeAll(keepingCapacity: true)
        if info != nil { info = nil }
    }

    /// Media command. osascript is spawned as its own "responsible process": macOS then sees an Apple binary
    /// and accepts the command (attributed to Notch, unsigned by Apple, it would be silently ignored).
    func send(_ command: Command) {
        let script = """
        ObjC.import('Foundation');
        $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
        ObjC.bindFunction('MRMediaRemoteSendCommand', ['bool', ['int', 'id']]);
        $.MRMediaRemoteSendCommand(\(command.rawValue), $());
        """
        if let pid = DisclaimedSpawn.run("/usr/bin/osascript", ["-l", "JavaScript", "-e", script], stdout: nil) {
            DispatchQueue.global(qos: .utility).async { var s: Int32 = 0; waitpid(pid, &s, 0) }
        }
        // Immediate feedback; the watcher confirms within a second.
        if var i = info, command == .toggle || command == .play || command == .pause {
            i.elapsed = i.elapsed(at: Date())
            i.receivedAt = Date()
            i.playing = command == .toggle ? !i.playing : command == .play
            info = i
        }
    }

    /// Opens the player app (for a browser, brings it to the front).
    func openPlayer() {
        guard let app = info?.app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let s = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            guard s["loaded"] as? Bool == true, let title = s["title"] as? String, !title.isEmpty else {
                if info != nil { info = nil }
                continue
            }
            var artwork = info?.title == title ? info?.artwork : nil
            if let b64 = s["art"] as? String, let d = Data(base64Encoded: b64), let img = NSImage(data: d) { artwork = img }
            info = NowPlayingInfo(title: title, artist: s["artist"] as? String ?? "", album: s["album"] as? String ?? "",
                                  app: s["app"] as? String ?? "", playing: s["playing"] as? Bool ?? false,
                                  duration: s["duration"] as? Double ?? 0, elapsed: s["elapsed"] as? Double ?? 0,
                                  receivedAt: Date(), artwork: artwork)
        }
    }
}

/// posix_spawn with `responsibility_spawnattrs_setdisclaim`: the child becomes its own responsible process
/// for macOS privacy checks (as when launched from Terminal), instead of inheriting Notch.
enum DisclaimedSpawn {
    private typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
    private static let disclaim: Disclaim? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim") else { return nil }
        return unsafeBitCast(sym, to: Disclaim.self)
    }()

    static func run(_ path: String, _ args: [String], stdout: Int32?) -> pid_t? {
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        _ = disclaim?(&attr, 1)
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        if let stdout { posix_spawn_file_actions_adddup2(&actions, stdout, 1) }
        else { posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0) }
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        let argv = ([path] + args).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        let rc = posix_spawn(&pid, path, &actions, &attr, argv, environ)
        return rc == 0 ? pid : nil
    }
}
