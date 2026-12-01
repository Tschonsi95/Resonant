import Foundation

public struct SpectrumBin: Sendable, Codable, Equatable {
    public var frequency: Double
    public var level: Double
    public init(frequency: Double, level: Double) {
        self.frequency = frequency; self.level = level
    }
}

public struct SpectrumFrame: Sendable, Codable {
    public var timestamp: TimeInterval
    public var bins: [SpectrumBin]
    public init(timestamp: TimeInterval, bins: [SpectrumBin]) {
        self.timestamp = timestamp; self.bins = bins
    }
}

public struct EQFilter: Identifiable, Sendable, Codable, Equatable {
    public var id: UUID
    public var frequency: Double
    public var gain: Double
    public var q: Double
    public init(id: UUID = UUID(), frequency: Double, gain: Double, q: Double) {
        self.id = id; self.frequency = frequency; self.gain = gain; self.q = q
    }
}

public struct SignalRoute: Identifiable, Sendable, Codable, Equatable {
    public let id: String
    public var name: String
    public var detail: String
    public init(id: String, name: String, detail: String) {
        self.id = id; self.name = name; self.detail = detail
    }
    public static let demo: [Self] = [
        .init(id: "speech", name: "Sprache", detail: "Sprechermikrofon → Main"),
        .init(id: "frontfill", name: "Frontfill", detail: "Sprechermikrofon → Frontfill"),
        .init(id: "monitor", name: "Monitor", detail: "Sprechermikrofon → Bühnenmonitor")
    ]
}

/// Nominal third-octave centers for the demo's 31-band graphic equalizer.
/// Hardware adapters may supply a different fixed-frequency layout.
public enum GraphicEQ31 {
    public static let frequencies: [Double] = [
        20, 25, 31.5, 40, 50, 63, 80, 100, 125, 160, 200,
        250, 315, 400, 500, 630, 800, 1000, 1250, 1600,
        2000, 2500, 3150, 4000, 5000, 6300, 8000, 10000, 12500, 16000, 20000
    ]
    // Used only for the simulated response approximation; no adjustable Q in the UI.
    public static let q = 1 / (pow(2, 1.0 / 6) - pow(2, -1.0 / 6))
    public static func nearest(to frequency: Double) -> Double? {
        guard frequency.isFinite, frequency > 0 else { return nil }
        return frequencies.min { abs(log2($0 / frequency)) < abs(log2($1 / frequency)) }
    }
    public static func label(_ frequency: Double) -> String {
        let value = frequency >= 1000 ? frequency / 1000 : frequency
        let formatted = value == value.rounded() ? String(Int(value)) : String(value).replacingOccurrences(of: ".", with: ",")
        return formatted + (frequency >= 1000 ? "k" : "")
    }
}

public struct DeviceCapabilities: Sendable {
    public var maximumFilters: Int
    public var frequencyRange: ClosedRange<Double>
    public var gainRange: ClosedRange<Double>
    public var qRange: ClosedRange<Double>
    public var fixedFrequencies: [Double]?
    public init(maximumFilters: Int, frequencyRange: ClosedRange<Double>, gainRange: ClosedRange<Double>, qRange: ClosedRange<Double>, fixedFrequencies: [Double]? = nil) {
        self.maximumFilters = maximumFilters; self.frequencyRange = frequencyRange
        self.gainRange = gainRange; self.qRange = qRange; self.fixedFrequencies = fixedFrequencies
    }
    public static let demo = Self(maximumFilters: 31, frequencyRange: 20...20_000, gainRange: -6...0,
        qRange: GraphicEQ31.q...GraphicEQ31.q, fixedFrequencies: GraphicEQ31.frequencies)
    public func accepts(_ filter: EQFilter) -> Bool {
        frequencyRange.contains(filter.frequency) && gainRange.contains(filter.gain)
            && qRange.contains(filter.q) && filter.gain < 0
            && (fixedFrequencies?.contains(filter.frequency) ?? true)
    }
}

public struct FilterProposal: Identifiable, Sendable {
    public let id = UUID()
    public var routeID: String
    public var filter: EQFilter
    public var reason: String
    public init(routeID: String, filter: EQFilter, reason: String) {
        self.routeID = routeID; self.filter = filter; self.reason = reason
    }
}

public struct ChangeRecord: Identifiable, Sendable, Codable {
    public var id = UUID()
    public var date = Date()
    public var routeID: String
    public var filter: EQFilter
    public var undone = false
    public init(routeID: String, filter: EQFilter) { self.routeID = routeID; self.filter = filter }
}

public struct MeasurementExport: Sendable, Codable {
    public var schemaVersion = 5
    public var audioDeviceUID: String?
    public var measurementChannel: Int?
    public var referenceChannel: Int?
    public var measuredDelay: DelayEstimate?
    public var plannedDelayMS: Double?
    public var transfer: TransferFrame?
    public var purpose: String
    public var equalizerType = "graphic-31-band"
    public var bandFrequencies = GraphicEQ31.frequencies
    public var bandGains: [Double]
    public var mode = "simulation"
    public var createdAt = Date()
    public var route: SignalRoute
    public var frame: SpectrumFrame
    public var filters: [EQFilter]
    public var history: [ChangeRecord]
    public init(route: SignalRoute, frame: SpectrumFrame, filters: [EQFilter], history: [ChangeRecord], purpose: String = "feedback", mode: String = "simulation", audioDeviceUID: String? = nil,
                measurementChannel: Int? = nil, referenceChannel: Int? = nil,
                measuredDelay: DelayEstimate? = nil, plannedDelayMS: Double? = nil, transfer: TransferFrame? = nil) {
        self.transfer = transfer
        self.mode = mode; self.audioDeviceUID = audioDeviceUID; self.measurementChannel = measurementChannel
        self.referenceChannel = referenceChannel; self.measuredDelay = measuredDelay; self.plannedDelayMS = plannedDelayMS
        self.purpose = purpose
        self.route = route; self.frame = frame; self.filters = filters; self.history = history
        self.bandGains = GraphicEQ31.frequencies.map { frequency in filters.first { $0.frequency == frequency }?.gain ?? 0 }
    }
}
