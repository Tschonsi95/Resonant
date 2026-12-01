import Foundation
import ResonantCore

private func noise(_ count: Int = 16384) -> [Float] {
    var oscillator = SignalOscillator()
    return (0..<count).map { _ in oscillator.next(waveform: .whiteNoise, frequency: 1000, sampleRate: 48000) * 0.1 }
}

func checkTransfersAndTraces() throws {
    // Regression: the MacBook microphone uses 44.1 kHz while the previous/default device uses 48 kHz.
    var startup = InputFormatStabilizer()
    precondition(!startup.observe(nominalRate: 44100, hardwareRate: 44100, clientRate: 48000,
                                  hardwareChannels: 1, clientChannels: 1, floatNonInterleaved: true))
    for step in 1...3 {
        let ready = startup.observe(nominalRate: 44100, hardwareRate: 44100, clientRate: 44100,
                                    hardwareChannels: 1, clientChannels: 1, floatNonInterleaved: true)
        precondition(ready == (step == 3))
    }
    precondition(!startup.observe(nominalRate: 44100, hardwareRate: 44100, clientRate: 44100,
                                  hardwareChannels: 1, clientChannels: 2, floatNonInterleaved: true))
    precondition(!startup.observe(nominalRate: .nan, hardwareRate: 44100, clientRate: 44100,
                                  hardwareChannels: 1, clientChannels: 1, floatNonInterleaved: true))
    precondition(!startup.observe(nominalRate: 44100, hardwareRate: 44100, clientRate: 44100,
                                  hardwareChannels: 1, clientChannels: 1, floatNonInterleaved: false))
    print("Eingangsformat-Regressionsprüfung erfolgreich: 48 → 44,1 kHz, Stabilisierung und ungültige Formate.")
    let reference = noise()
    // Known broadband gain, polarity and phase. All bins must be finite and coherent.
    for gain: Float in [0.5, -0.5] {
        let result = TransferAnalysis.measure(reference: reference, measurement: reference.map { $0 * gain }, sampleRate: 48000)!
        precondition(result.averages == 7 && result.fftSize == 4096)
        for bin in result.bins {
            precondition(abs(bin.magnitudeDB + 6.0206) < 0.001)
            precondition(bin.coherence > 0.9999)
            precondition(gain > 0 ? abs(bin.phaseDegrees) < 0.001 : abs(abs(bin.phaseDegrees) - 180) < 0.001)
        }
    }
    // Check the sign of compensation for both positive and negative arrival differences.
    let delayed = Array(repeating: Float(0), count: 480) + Array(reference.dropLast(480))
    for (x, y, delay) in [(reference, delayed, 10.0), (delayed, reference, -10.0)] {
        let result = TransferAnalysis.measure(reference: x, measurement: y, sampleRate: 48000, compensationMS: delay)!
        precondition(result.compensationMS == delay)
        for bin in result.bins {
            precondition(abs(bin.magnitudeDB) < 0.001 && abs(bin.phaseDegrees) < 0.001 && bin.coherence > 0.9999)
        }
    }
    // An uncorrected one-sample delay has the expected negative phase slope.
    let oneSample = [Float(0)] + reference.dropLast()
    let uncorrected = TransferAnalysis.measure(reference: reference, measurement: Array(oneSample), sampleRate: 48000)!
    for bin in uncorrected.bins where bin.frequency > 100 && bin.frequency < 10000 {
        precondition(abs(bin.phaseDegrees + 360 * bin.frequency / 48000) < 0.5)
    }
    let halfSample = reference.indices.map { index in 0.5 * (reference[index] + (index > 0 ? reference[index - 1] : 0)) }
    let fractional = TransferAnalysis.measure(reference: reference, measurement: halfSample, sampleRate: 48000, compensationMS: 1000.0 / 96000)!
    for bin in fractional.bins where bin.frequency > 100 && bin.frequency < 10000 {
        precondition(abs(bin.phaseDegrees) < 0.5)
        let expected = 20 * log10(cos(.pi * bin.frequency / 48000))
        precondition(abs(bin.magnitudeDB - expected) < 0.1)
    }
    let other = Array(noise(32768).suffix(16384))
    let unrelated = TransferAnalysis.measure(reference: reference, measurement: other, sampleRate: 48000)!
    precondition(unrelated.bins.map(\.coherence).reduce(0,+) / Double(unrelated.bins.count) < 0.3,
                 "Unrelated inputs must not look coherent")
    let silent = Array(repeating: Float(0), count: 16384)
    precondition(TransferAnalysis.measure(reference: silent, measurement: reference, sampleRate: 48000) == nil)
    precondition(TransferAnalysis.measure(reference: reference, measurement: silent, sampleRate: 48000) == nil)
    precondition(TransferAnalysis.measure(reference: reference, measurement: reference, sampleRate: .nan) == nil)
    precondition(TransferAnalysis.measure(reference: reference, measurement: reference, sampleRate: 48000, compensationMS: .infinity) == nil)
    precondition(TransferAnalysis.measure(reference: Array(reference.prefix(4096)), measurement: reference, sampleRate: 48000) == nil)
    var invalid = reference; invalid[300] = .nan
    precondition(TransferAnalysis.measure(reference: invalid, measurement: reference, sampleRate: 48000) == nil)
    invalid = reference; invalid[300] = 1
    precondition(TransferAnalysis.measure(reference: reference, measurement: invalid, sampleRate: 48000) == nil)
    let tone = (0..<16384).map { Float(0.1 * sin(2 * .pi * 1000 * Double($0) / 48000)) }
    let narrowband = TransferAnalysis.measure(reference: tone, measurement: tone, sampleRate: 48000)!
    precondition(narrowband.bins.count < 20, "No full-band curve without full-band reference energy")
    let demo = TransferAnalysis.demo(compensationMS: 7.5)!
    precondition(demo.bins.allSatisfy { $0.coherence > 0.99 })

    let workspace = MeasurementWorkspace(categoryID: UUID(), name: "Main PA")
    let spectrum = AudioAnalysis.spectrum(samples: reference, sampleRate: 48000, timestamp: 1)!
    let trace = try SavedTrace(name: "Vorher", workspace: workspace, purpose: .system, mode: "simulation",
                              deviceName: "Test", sampleRate: 48000, spectrum: spectrum, transfer: demo)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("resonant-traces-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("curves.json")
    try TraceArchive(traces: [trace]).save(to: url)
    let restored = try TraceArchive.load(from: url).traces[0]
    precondition(restored.id == trace.id && restored.name == "Vorher" && restored.mode == "simulation")
    precondition(restored.transfer!.compensationMS == 7.5 && restored.spectrum.bins == spectrum.bins)
    var renamed = restored; renamed.name = "Nachher"
    try TraceArchive(traces: [renamed]).save(to: url)
    let renamedArchive = try TraceArchive.load(from: url)
    precondition(renamedArchive.traces[0].name == "Nachher")
    // Reject invalid archives without overwriting a previously valid file.
    let before = try Data(contentsOf: url)
    do { try TraceArchive(traces: [trace, trace]).save(to: url); preconditionFailure("Duplicate IDs must fail") }
    catch TraceError.invalid {}
    let after = try Data(contentsOf: url)
    precondition(after == before)
    var future = TraceArchive(traces: [trace]); future.schemaVersion = 99
    do { try future.save(to: url); preconditionFailure("Unknown schema must fail") }
    catch TraceError.version {}
    try Data("not-json".utf8).write(to: url)
    do { _ = try TraceArchive.load(from: url); preconditionFailure("Corrupt files must fail") }
    catch is DecodingError {}
    print("Transfer-/Kurvenprüfungen erfolgreich: Gain, Phase, Polarität, Delay-Vorzeichen, Kohärenz, Signalgates und persistente Archive.")
}
