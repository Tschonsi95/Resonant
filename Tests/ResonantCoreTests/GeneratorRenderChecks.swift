import AVFoundation
import ResonantAudio
import ResonantCore

/// Build on the UI actor, pull on a worker thread as Core Audio does.
/// Manual rendering never opens a physical output or emits sound.
private final class OfflineGenerator: @unchecked Sendable {
    private let engine: AVAudioEngine
    private let renderer: GeneratorRenderer
    private let buffer: AVAudioPCMBuffer
    private let channel: Int
    private let amplitude: Float = 0.01

    @MainActor init(waveform: GeneratorWaveform, sampleRate: Double, channel: Int) throws {
        self.channel = channel
        engine = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        renderer = GeneratorRenderer(waveform: waveform, frequency: 1000, sampleRate: sampleRate,
                                     level: -40, channel: channel)
        let source = renderer.makeSource(format: format)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
        buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 1024)!
    }

    func run() throws {
        precondition(!Thread.isMainThread, "Regression must exercise a non-UI render thread")
        try engine.start()
        defer { engine.stop() }
        var peak: Float = 0
        for _ in 0..<8 {
            let status = try engine.renderOffline(1024, to: buffer)
            precondition(status == .success)
            for index in 0..<Int(buffer.frameLength) {
                let active = buffer.floatChannelData![channel - 1][index]
                let silent = buffer.floatChannelData![2 - channel][index]
                precondition(active.isFinite && abs(active) <= amplitude + 0.00001)
                precondition(abs(silent) < 0.000001, "Only the selected output may carry signal")
                peak = max(peak, abs(active))
            }
        }
        precondition(peak > 0.00001, "The generator must render audible data")
        renderer.fadeOut()
        for _ in 0..<4 {
            let status = try engine.renderOffline(1024, to: buffer)
            precondition(status == .success)
        }
        for index in 0..<Int(buffer.frameLength) {
            precondition(abs(buffer.floatChannelData![channel - 1][index]) < 0.000001,
                         "Fade-out must reach silence")
        }
    }
}

@MainActor func checkGeneratorRenderThread() async throws {
    for waveform in GeneratorWaveform.allCases {
        for rate in [44100.0, 48000.0] {
            for channel in [1, 2] {
                let check = try OfflineGenerator(waveform: waveform, sampleRate: rate, channel: channel)
                try await Task.detached { try check.run() }.value
            }
        }
    }
    print("12/12 Offline-Generatorprüfungen erfolgreich: Audiothread, Kanalwahl, Pegel und Ausblendung.")
}
