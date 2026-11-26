import CoreAudio
import Foundation

/// Volume HUD in the folded island: speaker icon on the left of the notch, level ring on the right.
/// Event-driven: a CoreAudio property listener on the default output device, nothing runs while the volume is unchanged.
/// The level is published as a short-lived activity, so the island, its wings and its animations are reused as they are.
@MainActor
final class VolumeHUD {
    static let shared = VolumeHUD()
    static let enabledKey = "volumeHUD"
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey); newValue ? shared.start() : shared.stop() }
    }

    private weak var store: ActivityStore?
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var deviceBlock: AudioObjectPropertyListenerBlock?
    private var defaultBlock: AudioObjectPropertyListenerBlock?
    private var lastLevel: Float?
    private var lastMuted: Bool?
    private var running = false

    private static var defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    func attach(_ store: ActivityStore) {
        self.store = store
        if Self.enabled { start() }
    }

    func start() {
        guard !running else { return }
        running = true
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in Task { @MainActor in self?.rebind() } }
        defaultBlock = block
        var address = Self.defaultDeviceAddress
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        rebind()
    }

    func stop() {
        guard running else { return }
        running = false
        unbind()
        if let defaultBlock {
            var address = Self.defaultDeviceAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, defaultBlock)
        }
        defaultBlock = nil
        store?.remove("hud-volume")
    }

    // MARK: Listening

    private static func volumeAddresses() -> [AudioObjectPropertyAddress] {
        [0, 1, 2].map {
            AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                       mScope: kAudioDevicePropertyScopeOutput, mElement: AudioObjectPropertyElement($0))
        } + [AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)]
    }

    private func unbind() {
        guard device != kAudioObjectUnknown, let deviceBlock else { return }
        for var address in Self.volumeAddresses() where AudioObjectHasProperty(device, &address) {
            AudioObjectRemovePropertyListenerBlock(device, &address, .main, deviceBlock)
        }
        self.deviceBlock = nil
        device = AudioObjectID(kAudioObjectUnknown)
    }

    /// Follows the default output device (headphones plugged, AirPods connected…).
    private func rebind() {
        unbind()
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = Self.defaultDeviceAddress
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return }
        device = id
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in Task { @MainActor in self?.changed() } }
        deviceBlock = block
        for var a in Self.volumeAddresses() where AudioObjectHasProperty(device, &a) {
            AudioObjectAddPropertyListenerBlock(device, &a, .main, block)
        }
        // Reference reading: switching device must not flash the HUD.
        lastLevel = level()
        lastMuted = muted()
    }

    private func level() -> Float? {
        var values: [Float] = []
        for element in [0, 1, 2] as [UInt32] {
            var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                                     mScope: kAudioDevicePropertyScopeOutput, mElement: element)
            guard AudioObjectHasProperty(device, &address) else { continue }
            var value = Float32(0)
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr {
                values.append(value)
                if element == 0 { break }     // master channel: no need to average
            }
        }
        return values.isEmpty ? nil : values.reduce(0, +) / Float(values.count)
    }

    private func muted() -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                 mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(device, &address) else { return false }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    // MARK: Display

    private func changed() {
        guard let level = level() else { return }
        let muted = muted()
        guard level != lastLevel || muted != lastMuted else { return }
        lastLevel = level
        lastMuted = muted
        let shown = muted ? 0 : Double(level)
        var input = ActivityInput(title: L("Volume"))
        input.source = "hud"
        input.kind = "hud.volume"
        input.status = .info
        input.icon = muted || level <= 0 ? "speaker.slash.fill"
            : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        input.color = "gray"
        input.subtitle = "\(Int((shown * 100).rounded())) %"
        input.progress = shown
        input.priority = .high
        input.ttl = 1.8
        store?.upsert(id: "hud-volume", input)
    }
}
