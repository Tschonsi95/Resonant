import Foundation
import CoreAudio
import AVFoundation
import AudioToolbox
import os
import ResonantCore
import ResonantAudio

struct MacAudioDevice: Identifiable, Equatable, Sendable {
    var id: String // persistent Core Audio UID
    var objectID: AudioDeviceID
    var name: String
    var inputChannels: Int
    var outputChannels: Int
    var sampleRate: Double
}

@MainActor @Observable
final class AudioHub {
    var timings: [UUID: SourceTiming] = [:]
    private(set) var devices: [MacAudioDevice] = []
    @ObservationIgnored private var sessions: [String: InputCapture] = [:]
    @ObservationIgnored private var opening: [String: Task<InputCapture, Error>] = [:]
    private(set) var interruptions: [String: String] = [:]
    @ObservationIgnored private var users: [String: Set<UUID>] = [:]
    @ObservationIgnored private var listener: AudioObjectPropertyListenerBlock?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    init() {
        refresh()
        let handler: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        listener = handler
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, handler)
        // Also catches channel-count and sample-rate changes on existing virtual devices.
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { break }
                guard let self else { break }; self.refresh()
            }
        }
    }
    func device(_ uid: String?) -> MacAudioDevice? { devices.first { $0.id == uid } }
    func refresh() {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return }
        var ids = Array(repeating: AudioDeviceID(0), count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        let status = ids.withUnsafeMutableBytes { AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, $0.baseAddress!) }
        guard status == noErr else { return }
        let found = ids.compactMap { id -> MacAudioDevice? in
            guard let uid = Self.string(id, kAudioDevicePropertyDeviceUID), let name = Self.string(id, kAudioObjectPropertyName) else { return nil }
            var rate = 0.0; var bytes = UInt32(MemoryLayout<Double>.size)
            var rateAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectGetPropertyData(id, &rateAddress, 0, nil, &bytes, &rate)
            return .init(id: uid, objectID: id, name: name, inputChannels: Self.channels(id, scope: kAudioDevicePropertyScopeInput),
                outputChannels: Self.channels(id, scope: kAudioDevicePropertyScopeOutput), sampleRate: rate)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for (uid, capture) in sessions {
            if !found.contains(where: { $0.id == uid && $0.objectID == capture.deviceID && $0.sampleRate == capture.sampleRate && $0.inputChannels == capture.channelCount }) {
                interruptions[uid] = "Das Eingangsgerät wurde getrennt oder sein Format geändert. Bitte die Messung neu starten."
                capture.stop(); sessions.removeValue(forKey: uid); users.removeValue(forKey: uid)
                timings = timings.filter { $0.value.deviceUID != uid }
            }
        }
        if found != devices { devices = found }
    }
    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let value = UnsafeMutablePointer<CFString?>.allocate(capacity: 1)
        value.initialize(to: nil)
        defer { value.deinitialize(count: 1); value.deallocate() }
        var size = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, value) == noErr else { return nil }
        return value.pointee as String?
    }
    private static func channels(_ id: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let memory = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { memory.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, memory) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(memory.assumingMemoryBound(to: AudioBufferList.self)).reduce(0) { $0 + Int($1.mNumberChannels) }
    }
    func acquire(uid: String, user: UUID) async throws {
        guard let device = device(uid), device.inputChannels > 0 else { throw AudioInputError.unavailable }
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        guard granted else { throw AudioInputError.permission }
        // Refresh after the permission await; hardware may have changed meanwhile.
        refresh()
        guard let current = self.device(uid), current.objectID == device.objectID else { throw AudioInputError.unavailable }
        if sessions[uid] == nil {
            let task: Task<InputCapture, Error>
            if let pending = opening[uid] { task = pending }
            else {
                task = Task { try await InputCapture.open(device: current) }
                opening[uid] = task
            }
            do {
                let capture = try await task.value
                opening[uid] = nil
                guard let latest = self.device(uid), latest.objectID == current.objectID,
                      capture.isRunning else { capture.stop(); throw AudioInputError.unavailable }
                if sessions[uid] == nil {
                    timings = timings.filter { $0.value.deviceUID != uid }
                    sessions[uid] = capture
                }
            } catch { opening[uid] = nil; throw error }
        }
        interruptions.removeValue(forKey: uid)
        users[uid, default: []].insert(user)
    }
    func release(uid: String?, user: UUID) {
        guard let uid else { return }
        users[uid]?.remove(user)
        if users[uid]?.isEmpty == true { sessions.removeValue(forKey: uid)?.stop(); users.removeValue(forKey: uid) }
    }
    func samples(uid: String, measurement: Int, reference: Int) -> CapturedPair? {
        sessions[uid]?.snapshot(measurement: measurement, reference: reference)
    }
    func isCapturing(_ uid: String) -> Bool { sessions[uid]?.isRunning == true }
}

enum AudioInputError: LocalizedError {
    case unavailable, permission, format, settling, noData, failed(Int32)
    var errorDescription: String? {
        switch self {
        case .unavailable: "Das Audiogerät ist nicht verfügbar. Bitte erneut auswählen."
        case .permission: "Audiozugriff fehlt. Bitte Resonant unter Systemeinstellungen → Datenschutz & Sicherheit → Mikrofon freigeben."
        case .format: "Das Eingangsformat dieses Geräts kann nicht gelesen werden."
        case .settling: "Das Eingangsformat hat sich nach der Geräteauswahl nicht stabilisiert. Bitte die Messung erneut starten."
        case .noData: "Der Eingang liefert nach dem Start keine Audiodaten. Bitte Mikrofonfreigabe und Gerätestatus prüfen."
        case .failed(let status): "Das Audiogerät konnte nicht geöffnet werden (Core Audio: \(status))."
        }
    }
}

@MainActor private final class InputCapture {
    private static let logger = Logger(subsystem: "local.resonant.audio", category: "InputCapture")
    let deviceID: AudioDeviceID
    let engine: AVAudioEngine
    let sampleRate: Double
    let channelCount: Int
    private let ring: InputCaptureBuffer
    private var stopped = false
    var isRunning: Bool { engine.isRunning && !stopped }

    static func open(device: MacAudioDevice) async throws -> InputCapture {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        guard let unit = input.audioUnit else { throw AudioInputError.format }
        var id = device.objectID
        let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else { throw AudioInputError.failed(status) }
        var stabilizer = InputFormatStabilizer()
        var format: AVAudioFormat?
        // CurrentDevice is asynchronous: do not install a tap using the previous device's rate.
        for attempt in 0..<60 {
            try await Task.sleep(for: .milliseconds(25))
            let hardware = input.inputFormat(forBus: 0)
            let client = input.outputFormat(forBus: 0)
            var currentID = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
            let status = AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &currentID, &size)
            if attempt == 0 {
                logger.notice("Input format: nominal \(device.sampleRate), hardware \(hardware.sampleRate), client \(client.sampleRate) Hz")
            }
            // The unconnected input bus can keep its previous 48-kHz client format indefinitely.
            // Select the native hardware format first, then explicitly connect the input-only sink.
            let ready = stabilizer.observe(nominalRate: device.sampleRate, hardwareRate: hardware.sampleRate,
                clientRate: hardware.sampleRate, hardwareChannels: Int(hardware.channelCount), clientChannels: Int(hardware.channelCount),
                floatNonInterleaved: hardware.commonFormat == .pcmFormatFloat32 && !hardware.isInterleaved && status == noErr && currentID == device.objectID)
            if ready { format = hardware; break }
        }
        guard let format else { engine.stop(); throw AudioInputError.settling }
        let capture = try InputCapture(engine: engine, deviceID: device.objectID, format: format)
        do {
            // Report success only once the chosen device has supplied a complete analysis block.
            for _ in 0..<80 {
                try await Task.sleep(for: .milliseconds(25))
                guard capture.isRunning else { throw AudioInputError.settling }
                if capture.ring.ready {
                    logger.notice("Input active: \(capture.sampleRate) Hz, \(capture.channelCount) channels")
                    return capture
                }
            }
            throw AudioInputError.noData
        } catch { capture.stop(); throw error }
    }
    private init(engine: AVAudioEngine, deviceID: AudioDeviceID, format: AVAudioFormat) throws {
        self.engine = engine; self.deviceID = deviceID
        sampleRate = format.sampleRate; channelCount = Int(format.channelCount)
        ring = InputCaptureBuffer(channels: channelCount, sampleRate: sampleRate)
        let input = engine.inputNode, sink = ring.makeSink()
        engine.attach(sink)
        engine.connect(input, to: sink, format: format)
        let client = input.outputFormat(forBus: 0)
        guard abs(client.sampleRate - format.sampleRate) < 1, client.channelCount == format.channelCount else { throw AudioInputError.settling }
        engine.prepare(); try engine.start()
    }
    func snapshot(measurement: Int, reference: Int) -> CapturedPair? { ring.pair(measurement: measurement, reference: reference) }
    func stop() {
        guard !stopped else { return }
        stopped = true; engine.stop()
    }
}

struct SourceTiming: Identifiable, Sendable {
    var id: UUID
    var name: String
    var deviceUID: String
    var referenceChannel: Int
    var sampleRate: Double
    var milliseconds: Double
    var correlation: Double
    var date = Date()
}
