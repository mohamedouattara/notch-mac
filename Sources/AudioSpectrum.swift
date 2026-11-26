import AppKit
import CoreAudio
import AudioToolbox
import Accelerate

/// Live audio spectrum of what the Mac is playing, for the visualizer.
///
/// A Core Audio process tap (macOS 14.2+) reads the system output, without a virtual driver and without changing
/// what you hear. macOS asks once for the "System Audio Recording" permission. The audio never leaves the process:
/// only band levels (0…1) are kept.
///
/// Energy: the tap runs only while the expanded player is visible and playing. Each audio buffer is mixed to mono
/// into a 1 024-sample window, and an FFT (Accelerate) runs at most 20 times per second.
final class AudioSpectrum: ObservableObject {
    static let shared = AudioSpectrum()
    static let bandCount = 24

    /// Band levels, 0…1, low to high frequencies.
    @Published private(set) var bands = [Float](repeating: 0, count: bandCount)
    /// True when real audio has been received recently (false: no permission, or silence).
    @Published private(set) var live = false
    @Published var enabled = UserDefaults.standard.object(forKey: "audioSpectrum") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "audioSpectrum"); updateCapture() }
    }
    private var visible = false
    private var capturing = false

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "notch.audio.spectrum", qos: .userInteractive)

    // FFT state (audio queue only)
    private let n = 1024
    private lazy var log2n = vDSP_Length(log2(Float(n)))
    private lazy var fft = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
    private lazy var window: [Float] = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
    private var samples = [Float]()
    private var smoothed = [Float](repeating: 0, count: bandCount)
    private var lastFFT: CFAbsoluteTime = 0
    private var lastSound: CFAbsoluteTime = 0
    private var sampleRate: Double = 48_000

    var running: Bool { procID != nil }

    func setVisible(_ value: Bool) {
        guard visible != value else { return }
        visible = value
        updateCapture()
    }

    private func updateCapture() {
        guard #available(macOS 14.2, *) else { return }
        let requested = visible && enabled
        guard requested != capturing else { return }
        capturing = requested
        if requested { queue.async { [weak self] in self?.startTap() } }
        else { stop() }
    }

    private func stop() {
        queue.async { [weak self] in
            self?.stopTap()
            DispatchQueue.main.async {
                self?.bands = [Float](repeating: 0, count: Self.bandCount)
                self?.live = false
            }
        }
    }

    @available(macOS 14.2, *)
    private func startTap() {
        guard procID == nil else { return }
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.name = "Notch visualizer"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return }
        tapID = tap

        guard let outputUID = Self.defaultOutputUID() else { return stopTap() }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Notch visualizer",
            kAudioAggregateDeviceUIDKey: "com.mohamedouattara.notch.tap." + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var agg = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &agg) == noErr else { return stopTap() }
        aggregateID = agg
        sampleRate = Self.nominalRate(agg) ?? 48_000

        var proc: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, agg, queue) { [weak self] _, input, _, _, _ in
            self?.process(input)
        }
        guard status == noErr, let proc else { return stopTap() }
        procID = proc
        if AudioDeviceStart(agg, proc) != noErr { stopTap() }
    }

    private func stopTap() {
        if let procID, aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = kAudioObjectUnknown
        if #available(macOS 14.2, *), tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = kAudioObjectUnknown
        samples.removeAll(keepingCapacity: true)
    }

    // MARK: Analysis (audio queue)

    private func process(_ input: UnsafePointer<AudioBufferList>) {
        let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let buffer = list.first, let data = buffer.mData else { return }
        let channels = max(Int(buffer.mNumberChannels), 1)
        let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels)
        let p = data.assumingMemoryBound(to: Float.self)
        for f in 0..<frames {
            var s: Float = 0
            for c in 0..<channels { s += p[f * channels + c] }
            samples.append(s / Float(channels))
        }
        if samples.count > n { samples.removeFirst(samples.count - n) }
        let now = CFAbsoluteTimeGetCurrent()
        guard samples.count == n, now - lastFFT >= 1.0 / 20 else { return }
        lastFFT = now
        analyze(now)
    }

    private func analyze(_ now: CFAbsoluteTime) {
        guard let fft else { return }
        var windowed = [Float](repeating: 0, count: n)
        vDSP.multiply(samples, window, result: &windowed)
        let half = n / 2
        var real = [Float](repeating: 0, count: half), imag = [Float](repeating: 0, count: half)
        var magnitudes = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(fft, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(half))
            }
        }
        // Log-spaced bands from 50 Hz to 14 kHz, in decibels, mapped to 0…1.
        let binHz = Float(sampleRate) / Float(n)
        let lo: Float = 50, hi: Float = 14_000
        var levels = [Float](repeating: 0, count: Self.bandCount)
        var loudest: Float = 0
        for b in 0..<Self.bandCount {
            let f0 = lo * powf(hi / lo, Float(b) / Float(Self.bandCount))
            let f1 = lo * powf(hi / lo, Float(b + 1) / Float(Self.bandCount))
            let i0 = max(1, Int(f0 / binHz)), i1 = min(half - 1, max(i0 + 1, Int(f1 / binHz)))
            var peak: Float = 0
            for i in i0..<i1 { peak = max(peak, magnitudes[i]) }
            loudest = max(loudest, peak)
            let db = 20 * log10f(peak / Float(n) + 1e-9)
            levels[b] = min(max((db + 70) / 60, 0), 1)
        }
        for b in 0..<Self.bandCount {
            // Fast attack, slower release: the bars "breathe" like Apple's.
            let k: Float = levels[b] > smoothed[b] ? 0.6 : 0.18
            smoothed[b] += (levels[b] - smoothed[b]) * k
        }
        if loudest > 1e-3 { lastSound = now }
        let out = smoothed, isLive = now - lastSound < 2
        DispatchQueue.main.async { [weak self] in
            guard let self, self.capturing else { return }
            self.bands = out
            if self.live != isLive { self.live = isLive }
        }
    }

    // MARK: Devices

    private static func defaultOutputUID() -> String? {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return nil }
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address.mSelector = kAudioDevicePropertyDeviceUID
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }

    private static func nominalRate(_ device: AudioObjectID) -> Double? {
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr && rate > 0 ? rate : nil
    }
}
