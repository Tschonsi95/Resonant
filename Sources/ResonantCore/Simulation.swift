import Foundation

/// Audio backends deliver calibrated spectra here. This demo does not capture or output audio.
public protocol SpectrumSource: Sendable {
    func frame(at time: TimeInterval, routeID: String, filters: [EQFilter], excitation: Bool) -> SpectrumFrame
}

public struct DemoSpectrumSource: SpectrumSource {
    public init() {}
    public func frame(at time: TimeInterval, routeID: String, filters: [EQFilter], excitation: Bool) -> SpectrumFrame {
        let center: Double = routeID == "monitor" ? 1250 : (routeID == "frontfill" ? 3150 : 2500)
        let bins = (0..<240).map { index -> SpectrumBin in
            let frequency = 20 * pow(1000, Double(index) / 239)
            let x = log2(frequency)
            var level = -65 + 4 * sin(x * 2.1) + 1.5 * sin(Double(index) * 1.7 + time * 3)
            level += 8 * exp(-pow((x - log2(300)) / 1.0, 2))
            if excitation {
                level += 31 * exp(-pow((x - log2(center)) / 0.065, 2))
            }
            for filter in filters {
                // Visual approximation only; this is not a biquad or a feedback-loop model.
                let width = max(0.06, 1 / filter.q)
                level += filter.gain * exp(-pow((x - log2(filter.frequency)) / width, 2))
            }
            return SpectrumBin(frequency: frequency, level: level)
        }
        return .init(timestamp: time, bins: bins)
    }
}
