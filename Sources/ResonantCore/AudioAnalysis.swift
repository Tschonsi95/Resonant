import Foundation
import Accelerate

/// CPU-side analysis, never called from the audio render callback.
public enum AudioAnalysis {
    static func transform(_ values: [Double], size: Int, inverse: Bool = false,
                          imaginary: [Double]? = nil) -> (real: [Double], imag: [Double]) {
        let exponent = vDSP_Length(log2(Double(size)))
        guard let setup = vDSP_create_fftsetupD(exponent, FFTRadix(kFFTRadix2)) else { return ([], []) }
        defer { vDSP_destroy_fftsetupD(setup) }
        var real = Array(values.prefix(size))
        if real.count < size { real += Array(repeating: 0, count: size - real.count) }
        var imag = imaginary ?? Array(repeating: 0.0, count: size)
        real.withUnsafeMutableBufferPointer { r in
            imag.withUnsafeMutableBufferPointer { i in
                var split = DSPDoubleSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                vDSP_fft_zipD(setup, &split, 1, exponent, inverse ? FFTDirection(FFT_INVERSE) : FFTDirection(FFT_FORWARD))
            }
        }
        if inverse { for index in 0..<size { real[index] /= Double(size); imag[index] /= Double(size) } }
        return (real, imag)
    }
    public static func spectrum(samples: [Float], sampleRate: Double, timestamp: Double) -> SpectrumFrame? {
        let n = 4096
        guard samples.count >= n, sampleRate.isFinite, sampleRate > 0 else { return nil }
        let input = samples.suffix(n).map(Double.init)
        guard input.allSatisfy(\.isFinite) else { return nil }
        let window = (0..<n).map { 0.5 - 0.5 * cos(2 * .pi * Double($0) / Double(n - 1)) }
        let transformed = transform(zip(input, window).map(*), size: n)
        guard transformed.real.count == n else { return nil }
        let scale = 2 / window.reduce(0, +)
        let upper = min(20_000, sampleRate / 2)
        guard upper > 20 else { return nil }
        var bins: [SpectrumBin] = []
        for index in 0..<240 {
            let f = 20 * pow(upper / 20, Double(index) / 239)
            // Preserve narrow peaks when several FFT bins fall inside a logarithmic display bin.
            let ratio = pow(upper / 20, 1.0 / 239)
            let low = max(1, Int(ceil(f / sqrt(ratio) / sampleRate * Double(n))))
            let high = min(n / 2 - 1, Int(floor(f * sqrt(ratio) / sampleRate * Double(n))))
            let nearest = max(1, min(n / 2 - 1, Int((f / sampleRate * Double(n)).rounded())))
            let indices = low <= high ? low...high : nearest...nearest
            let amplitude = (indices.map { hypot(transformed.real[$0], transformed.imag[$0]) }.max() ?? 0) * scale
            bins.append(.init(frequency: f, level: max(-120, 20 * log10(max(1e-12, amplitude)))))
        }
        return .init(timestamp: timestamp, bins: bins)
    }
    public static func rmsDBFS(_ samples: [Float]) -> Double {
        guard !samples.isEmpty else { return -120 }
        let energy = samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count)
        return max(-120, 10 * log10(max(1e-12, energy)))
    }
    /// Positive lag: measurement arrives after the reference. Same-device, same-clock channels only.
    /// Broadband correlation estimate, not a transfer function or an acoustic-only time-of-flight.
    public static func delay(reference: [Float], measurement: [Float], sampleRate: Double) -> DelayEstimate? {
        let n = min(16384, min(reference.count, measurement.count))
        guard n >= 4096, sampleRate.isFinite, sampleRate >= 8000 else { return nil }
        var r = reference.suffix(n).map(Double.init), m = measurement.suffix(n).map(Double.init)
        guard r.allSatisfy(\.isFinite), m.allSatisfy(\.isFinite),
              AudioAnalysis.rmsDBFS(reference) > -70, AudioAnalysis.rmsDBFS(measurement) > -70 else { return nil }
        let rm = r.reduce(0, +) / Double(n), mm = m.reduce(0, +) / Double(n)
        for i in 0..<n { r[i] -= rm; m[i] -= mm }
        var fftSize = 1; while fftSize < n * 2 { fftSize *= 2 }
        let a = transform(r, size: fftSize), b = transform(m, size: fftSize)
        guard a.real.count == fftSize, b.real.count == fftSize else { return nil }
        var cr = Array(repeating: 0.0, count: fftSize), ci = cr
        for i in 0..<fftSize {
            cr[i] = a.real[i] * b.real[i] + a.imag[i] * b.imag[i]
            ci[i] = a.real[i] * b.imag[i] - a.imag[i] * b.real[i]
        }
        let correlation = transform(cr, size: fftSize, inverse: true, imaginary: ci).real
        var re = [0.0], me = [0.0]
        for i in 0..<n { re.append(re[i] + r[i] * r[i]); me.append(me[i] + m[i] * m[i]) }
        let maxLag = min(Int(sampleRate * 0.1), n / 3)
        var scores: [(lag: Int, score: Double)] = []
        for lag in (-maxLag)...maxLag {
            let rs = max(0, -lag), ms = max(0, lag), length = n - abs(lag)
            let energy = sqrt((re[rs + length] - re[rs]) * (me[ms + length] - me[ms]))
            let index = lag >= 0 ? lag : fftSize + lag
            let score = energy > 1e-12 ? correlation[index] / energy : 0
            scores.append((lag, score))
        }
        guard let best = scores.max(by: { abs($0.score) < abs($1.score) }), abs(best.score) >= 0.55,
              abs(best.lag) < maxLag else { return nil }
        let alternate = scores.filter { abs($0.lag - best.lag) > 8 }.map { abs($0.score) }.max() ?? 0
        guard alternate < abs(best.score) * 0.9 else { return nil } // reject ambiguous periodic signals
        return .init(milliseconds: Double(best.lag) * 1000 / sampleRate,
                     correlation: min(1, abs(best.score)), inverted: best.score < 0)
    }
}

public struct DelayEstimate: Codable, Equatable, Sendable {
    public var milliseconds: Double
    public var correlation: Double
    public var inverted: Bool
    public init(milliseconds: Double, correlation: Double, inverted: Bool) {
        self.milliseconds = milliseconds; self.correlation = correlation; self.inverted = inverted
    }
}

public enum DelayAlignment {
    /// Adds delay only to the earlier source. Never suggests a negative device delay.
    public static func additionalDelay(earlier: Double, target: Double) -> Double? {
        guard earlier.isFinite, target.isFinite, target >= earlier else { return nil }
        return target - earlier
    }
}
