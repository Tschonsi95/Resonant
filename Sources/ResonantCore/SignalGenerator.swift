import Foundation

public enum GeneratorWaveform: String, CaseIterable, Sendable {
    case sine, pinkNoise, whiteNoise
    public var title: String {
        switch self { case .sine: "Sinus"; case .pinkNoise: "Rosa Rauschen"; case .whiteNoise: "Weißes Rauschen" }
    }
}

/// Streaming oscillator. Pink noise uses a 16-row Voss-McCartney approximation.
public struct SignalOscillator: Sendable {
    private var phase = 0.0
    private var seed: UInt64 = 0x123456789abcdef
    private var counter: UInt32 = 0
    private var rows = Array(repeating: 0.0, count: 16)
    private var pinkSum = 0.0
    public init() {}
    private mutating func random() -> Double {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
        return Double(seed & 0xFFFFFF) / 8388608 - 1
    }
    public mutating func next(waveform: GeneratorWaveform, frequency: Double, sampleRate: Double) -> Float {
        guard sampleRate.isFinite, sampleRate > 0, frequency.isFinite, frequency >= 0,
              (waveform != .sine || frequency < sampleRate / 2) else { return 0 }
        switch waveform {
        case .sine:
            let sample = sin(phase)
            phase += 2 * .pi * frequency / sampleRate
            if phase >= 2 * .pi { phase -= 2 * .pi }
            return Float(sample)
        case .whiteNoise: return Float(random())
        case .pinkNoise:
            counter &+= 1
            let row = counter.trailingZeroBitCount
            if row < rows.count {
                pinkSum -= rows[row]; rows[row] = random(); pinkSum += rows[row]
            }
            return Float((pinkSum + random()) / 17)
        }
    }
}
