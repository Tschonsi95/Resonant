import Foundation

/// Demo-only persistent peak detector. It cannot distinguish real feedback from musical tones.
/// Production feedback analysis must replace this implementation and be validated with real recordings.
public struct PersistentPeakAnalyzer: Sendable {
    private var previousFrequency: Double?
    private var previousTimestamp: TimeInterval?
    private var stableFrames = 0
    public init() {}
    public mutating func reset() {
        previousFrequency = nil; previousTimestamp = nil; stableFrames = 0
    }
    public mutating func analyze(_ frame: SpectrumFrame, routeID: String, existing: [EQFilter]) -> FilterProposal? {
        guard frame.timestamp.isFinite, frame.bins.count >= 15,
              frame.bins.allSatisfy({ $0.frequency.isFinite && $0.frequency > 0 && $0.level.isFinite }),
              zip(frame.bins, frame.bins.dropFirst()).allSatisfy({ $0.frequency < $1.frequency }) else {
            reset(); return nil
        }
        if let previousTimestamp, frame.timestamp <= previousTimestamp { reset() }
        previousTimestamp = frame.timestamp
        var best: (bin: SpectrumBin, prominence: Double)?
        for i in 6..<(frame.bins.count - 6) {
            let bin = frame.bins[i]
            guard bin.frequency > 150, bin.frequency < 12_000, bin.level > -48 else { continue }
            let neighbors = Array(frame.bins[(i-6)...(i-3)]) + Array(frame.bins[(i+3)...(i+6)])
            let baseline = neighbors.map(\.level).reduce(0, +) / Double(neighbors.count)
            let prominence = bin.level - baseline
            if prominence > 12, prominence > (best?.prominence ?? 0) { best = (bin, prominence) }
        }
        guard let best else { reset(); return nil }
        if let previousFrequency, abs(log2(best.bin.frequency / previousFrequency)) < 0.08 {
            stableFrames += 1
        } else { stableFrames = 1 }
        previousFrequency = best.bin.frequency
        guard stableFrames >= 12, let band = GraphicEQ31.nearest(to: best.bin.frequency),
              !existing.contains(where: { $0.frequency == band }) else { return nil }
        return FilterProposal(routeID: routeID,
            filter: .init(frequency: band, gain: -3, q: GraphicEQ31.q),
            reason: "Beständiger Demo-Peak, dem nächsten Terzband zugeordnet. Kein Nachweis einer echten Rückkopplung.")
    }
}
