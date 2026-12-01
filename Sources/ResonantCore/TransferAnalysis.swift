import Foundation

public struct TransferBin: Codable, Sendable {
    public var frequency: Double
    public var magnitudeDB: Double
    public var phaseDegrees: Double
    public var coherence: Double // magnitude-squared coherence
}

public struct TransferFrame: Codable, Sendable {
    public var bins: [TransferBin]
    public var sampleRate: Double
    public var fftSize: Int
    public var averages: Int
    public var compensationMS: Double
}

public enum TransferAnalysis {
    /// H1 = mean(conj(X)Y) / mean(conj(X)X), using Hann-windowed Welch segments.
    /// Positive compensation aligns a measurement that arrives later than the reference.
    /// Delay is removed before windowing; the fractional remainder is corrected in phase.
    public static func measure(reference: [Float], measurement: [Float], sampleRate: Double,
                               compensationMS: Double = 0) -> TransferFrame? {
        let n = 4096, hop = 2048
        let count = min(reference.count, measurement.count)
        guard sampleRate.isFinite, sampleRate >= 8000, sampleRate <= 384000,
              compensationMS.isFinite, abs(compensationMS) <= 100,
              count >= n * 2,
              reference.allSatisfy({ $0.isFinite && abs($0) < 0.999 }),
              measurement.allSatisfy({ $0.isFinite && abs($0) < 0.999 }),
              AudioAnalysis.rmsDBFS(reference) > -70,
              AudioAnalysis.rmsDBFS(measurement) > -100 else { return nil }
        let shift = compensationMS * sampleRate / 1000
        let lag = Int(shift.rounded()), fraction = shift - Double(lag)
        let xStart = max(0, -lag), yStart = max(0, lag)
        let available = count - abs(lag)
        guard available >= n + hop * 2 else { return nil }
        let windows = 1 + (available - n) / hop
        let hann = (0..<n).map { 0.5 - 0.5 * cos(2 * .pi * Double($0) / Double(n - 1)) }
        var xx = Array(repeating: 0.0, count: n / 2 + 1), yy = xx, xyReal = xx, xyImag = xx
        for segment in 0..<windows {
            let offset = segment * hop
            var x = (0..<n).map { Double(reference[xStart + offset + $0]) }
            var y = (0..<n).map { Double(measurement[yStart + offset + $0]) }
            let xm = x.reduce(0, +) / Double(n), ym = y.reduce(0, +) / Double(n)
            for i in 0..<n { x[i] = (x[i] - xm) * hann[i]; y[i] = (y[i] - ym) * hann[i] }
            let a = AudioAnalysis.transform(x, size: n), b = AudioAnalysis.transform(y, size: n)
            guard a.real.count == n, b.real.count == n else { return nil }
            for k in 1...n / 2 {
                xx[k] += a.real[k] * a.real[k] + a.imag[k] * a.imag[k]
                yy[k] += b.real[k] * b.real[k] + b.imag[k] * b.imag[k]
                xyReal[k] += a.real[k] * b.real[k] + a.imag[k] * b.imag[k]
                xyImag[k] += a.real[k] * b.imag[k] - a.imag[k] * b.real[k]
            }
        }
        // Exclude frequencies without meaningful reference energy (60 dB below its maximum).
        let floor = max(1e-20, (xx.max() ?? 0) * 1e-6)
        var bins: [TransferBin] = []
        for k in 1...n / 2 {
            let frequency = Double(k) * sampleRate / Double(n)
            guard frequency >= 20, frequency <= min(20000, sampleRate / 2), xx[k] > floor, yy[k] > 1e-20 else { continue }
            let crossPower = xyReal[k] * xyReal[k] + xyImag[k] * xyImag[k]
            let magnitude = 20 * log10(max(1e-12, sqrt(crossPower) / xx[k]))
            let rawPhase = atan2(xyImag[k], xyReal[k]) + 2 * .pi * Double(k) * fraction / Double(n)
            let phase = atan2(sin(rawPhase), cos(rawPhase)) * 180 / .pi
            let coherence = max(0, min(1, crossPower / (xx[k] * yy[k])))
            guard magnitude.isFinite, phase.isFinite, coherence.isFinite else { continue }
            bins.append(.init(frequency: frequency, magnitudeDB: magnitude, phaseDegrees: phase, coherence: coherence))
        }
        guard !bins.isEmpty else { return nil }
        return .init(bins: bins, sampleRate: sampleRate, fftSize: n, averages: windows, compensationMS: compensationMS)
    }

    /// Deterministic example through the same analyzer. Never uses or emits physical audio.
    public static func demoSignals() -> (reference: [Float], measurement: [Float]) {
        var oscillator = SignalOscillator()
        let reference = (0..<16384).map { _ in oscillator.next(waveform: .whiteNoise, frequency: 1000, sampleRate: 48000) * 0.1 }
        var measurement = Array(repeating: Float(0), count: reference.count)
        var state: Float = 0
        for i in 360..<measurement.count {
            state = 0.6 * reference[i - 360] + 0.4 * state
            measurement[i] = state * 0.708
        }
        return (reference, measurement)
    }
    public static func demo(compensationMS: Double = 0) -> TransferFrame? {
        let signals = demoSignals()
        return measure(reference: signals.reference, measurement: signals.measurement, sampleRate: 48000, compensationMS: compensationMS)
    }
}
