import Foundation
import AVFoundation
import CoreAudio
import AudioToolbox

struct AudioInputDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let uid: String
    let name: String
}

enum AudioDevices {
    static func inputDevices() -> [AudioInputDevice] { AudioDeviceList.shared.devices }
    static func defaultInput() -> AudioInputDevice? { AudioDeviceList.shared.defaultInput }

    fileprivate static func queryInputDevices() -> [AudioInputDevice] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard inputChannels(id) > 0 else { return nil }
            return AudioInputDevice(id: id, uid: string(id, kAudioDevicePropertyDeviceUID) ?? "\(id)",
                                    name: string(id, kAudioObjectPropertyName) ?? "Unknown")
        }
    }

    fileprivate static func queryDefaultInput(in devices: [AudioInputDevice]) -> AudioInputDevice? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr else { return nil }
        return devices.first { $0.id == id }
    }

    static func device(uid: String) -> AudioInputDevice? {
        uid.isEmpty ? nil : inputDevices().first { $0.uid == uid }
    }

    private static func inputChannels(_ id: AudioDeviceID) -> Int {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                              mScope: kAudioDevicePropertyScopeInput,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr, let v = value else { return nil }
        return v.takeRetainedValue() as String
    }
}

/// The current input devices. Asking CoreAudio takes most of a millisecond, so the answer is kept
/// and refreshed only when macOS reports that a device or the default input changed. Main thread only.
final class AudioDeviceList: ObservableObject {
    static let shared = AudioDeviceList()
    @Published private(set) var devices: [AudioInputDevice] = []
    @Published private(set) var defaultInput: AudioInputDevice?

    private init() {
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                  mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
                self?.refresh()
            }
        }
        refresh()
    }

    func refresh() {
        let list = AudioDevices.queryInputDevices()
        let current = AudioDevices.queryDefaultInput(in: list)
        if list != devices { devices = list }
        if current != defaultInput { defaultInput = current }
    }
}

/// The live input level, separate from AudioInput so ~47 updates a second redraw only the meter itself.
final class AudioMeter: ObservableObject {
    @Published private(set) var level: Float = 0
    func show(_ new: Float) { if abs(new - level) > 0.005 || (new == 0 && level != 0) { level = new } }
}

/// Owns an AVAudioEngine, publishes the input level and forwards buffers to a consumer (speech recognition).
final class AudioInput: ObservableObject {
    private(set) var level: Float = 0 { didSet { meter.show(level) } }   // 0...1
    let meter = AudioMeter()
    @Published private(set) var isRunning = false
    @Published private(set) var lastError: String?

    var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    /// Called after the engine was rebuilt (route / device / format change), so consumers can restart.
    var onRestart: (() -> Void)?
    private var engine: AVAudioEngine?
    private var deviceUID = ""
    private var configObserver: NSObjectProtocol?
    private var watchdog: Timer?
    private var lastBuffer = Date()
    private var restartAttempts = 0
    private var startedAt = Date()
    private var defaultListenerInstalled = false
    private let bufferLock = NSLock()

    func start(deviceUID: String) {
        stop()
        self.deviceUID = deviceUID
        restartAttempts = 0
        installDefaultDeviceListener()
        startEngine()
    }

    private func startEngine() {
        teardown()
        AudioDeviceList.shared.refresh()   // never bind to a stale device
        let engine = AVAudioEngine()
        let input = engine.inputNode
        // Always bind an explicit device: the chosen one, or whatever is the system default right now.
        let device = AudioDevices.device(uid: deviceUID) ?? AudioDevices.defaultInput()
        if let dev = device, let unit = input.audioUnit {
            var id = dev.id
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                 &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            scheduleRestart(after: 0.8)
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            self.bufferLock.lock(); self.lastBuffer = Date(); self.bufferLock.unlock()
            self.onBuffer?(buffer)
            let lvl = Self.rmsLevel(buffer)
            DispatchQueue.main.async {
                // fast attack, slower release
                self.level = lvl > self.level ? lvl : self.level * 0.8 + lvl * 0.2
            }
        }
        // Bluetooth headsets switch from A2DP to the hands-free profile once the mic opens, which
        // changes the engine's configuration and silently stops it. Rebuild when that happens.
        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                                object: engine, queue: .main) { [weak self, weak engine] _ in
            guard let self, let engine else { return }
            // Opening a mic often posts a configuration change by itself; only rebuild if audio actually stopped.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard self.engine === engine else { return }
                if !engine.isRunning || self.secondsSinceLastBuffer > 1.0 { self.scheduleRestart(after: 0) }
            }
        }
        engine.prepare()
        do {
            try engine.start()
            self.engine = engine
            isRunning = true
            startedAt = Date()
            bufferLock.lock(); lastBuffer = Date(); bufferLock.unlock()
            startWatchdog()
        } catch {
            input.removeTap(onBus: 0)
            scheduleRestart(after: 0.8)
        }
    }

    private var restartWork: DispatchWorkItem?
    private func scheduleRestart(after delay: TimeInterval) {
        guard restartWork == nil else { return }   // one pending restart at a time
        restartAttempts += 1
        // After several failures, tell the user but keep retrying with a gentle backoff.
        if restartAttempts >= 4 {
            lastError = "\(currentDeviceName) has gone quiet. Check the connection or pick another microphone below."
        }
        let wait = restartAttempts <= 3 ? delay : min(4, Double(restartAttempts - 2))
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.restartWork = nil
            self.startEngine()
            if self.isRunning { self.onRestart?() }
        }
        restartWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: w)
    }

    private var secondsSinceLastBuffer: TimeInterval {
        bufferLock.lock(); defer { bufferLock.unlock() }
        return Date().timeIntervalSince(lastBuffer)
    }

    /// Restarts the engine only if no buffers arrive for a while; clears any error once audio flows.
    private func startWatchdog() {
        watchdog?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, self.isRunning else { return }
            let since = self.secondsSinceLastBuffer
            if since < 0.5 {
                self.restartAttempts = 0
                if self.lastError != nil { self.lastError = nil }
            } else if since > 3.0 && Date().timeIntervalSince(self.startedAt) > 3.0 {
                self.scheduleRestart(after: 0)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        watchdog = t
    }

    func clearError() { lastError = nil }

    private func installDefaultDeviceListener() {
        guard !defaultListenerInstalled else { return }
        defaultListenerInstalled = true
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            guard let self, self.isRunning || self.restartWork != nil, self.deviceUID.isEmpty else { return }
            self.restartAttempts = 0
            self.restartWork?.cancel(); self.restartWork = nil
            self.scheduleRestart(after: 0.4)
        }
    }

    var currentDeviceName: String {
        (AudioDevices.device(uid: deviceUID) ?? AudioDevices.defaultInput())?.name ?? "the microphone"
    }

    private func teardown() {
        watchdog?.invalidate(); watchdog = nil
        if let o = configObserver { NotificationCenter.default.removeObserver(o); configObserver = nil }
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        isRunning = false
    }

    func stop() {
        restartWork?.cancel(); restartWork = nil
        teardown()
        level = 0
        lastError = nil
    }

    private static func rmsLevel(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData else { return 0 }
        let n = Int(buffer.frameLength)
        guard n > 0 else { return 0 }
        // Use the loudest channel (handles mics on a single channel of a stereo interface)
        var best: Float = 0
        for ch in 0..<Int(buffer.format.channelCount) {
            var sum: Float = 0
            let p = data[ch]
            for i in 0..<n { sum += p[i] * p[i] }
            best = max(best, sqrt(sum / Float(n)))
        }
        let db = 20 * log10(max(best, 1e-7))
        return min(1, max(0, (db + 55) / 50))
    }
}
