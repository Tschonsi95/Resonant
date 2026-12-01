import Foundation

public struct SavedTrace: Identifiable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var date: Date
    public var workspaceName: String
    public var purpose: WorkspaceKind
    public var mode: String
    public var deviceName: String
    public var deviceUID: String?
    public var measurementChannel: Int
    public var referenceChannel: Int
    public var sampleRate: Double
    public var position: String
    public var output: String
    public var spectrum: SpectrumFrame
    public var transfer: TransferFrame?
    public init(name: String, workspace: MeasurementWorkspace, purpose: WorkspaceKind, mode: String,
                deviceName: String, sampleRate: Double, spectrum: SpectrumFrame, transfer: TransferFrame?) throws {
        id = UUID(); date = Date(); self.name = try WorkspaceCatalog.cleanName(name)
        workspaceName = workspace.name; self.purpose = purpose; self.mode = mode
        self.deviceName = deviceName; deviceUID = workspace.audioDeviceUID
        measurementChannel = workspace.measurementChannel ?? 1; referenceChannel = workspace.referenceChannel ?? 2
        self.sampleRate = sampleRate; position = workspace.position; output = workspace.output
        self.spectrum = spectrum; self.transfer = transfer
        guard valid else { throw TraceError.invalid }
    }
    public var valid: Bool {
        guard (try? WorkspaceCatalog.cleanName(name)) != nil, ["live", "simulation"].contains(mode),
              sampleRate.isFinite, sampleRate > 0, measurementChannel > 0, referenceChannel > 0,
              !spectrum.bins.isEmpty, spectrum.bins.count <= 8192,
              spectrum.timestamp.isFinite,
              spectrum.bins.allSatisfy({ $0.frequency.isFinite && $0.frequency > 0 && $0.level.isFinite }),
              zip(spectrum.bins, spectrum.bins.dropFirst()).allSatisfy({ $0.frequency < $1.frequency }) else { return false }
        if let transfer {
            guard transfer.sampleRate == sampleRate, transfer.fftSize == 4096,
                  transfer.averages >= 3, transfer.compensationMS.isFinite, abs(transfer.compensationMS) <= 100,
                  !transfer.bins.isEmpty, transfer.bins.count <= 2049,
                  transfer.bins.allSatisfy({ $0.frequency.isFinite && $0.frequency > 0 && $0.magnitudeDB.isFinite
                      && $0.phaseDegrees.isFinite && abs($0.phaseDegrees) <= 180 && $0.coherence.isFinite && (0...1).contains($0.coherence) }),
                  zip(transfer.bins, transfer.bins.dropFirst()).allSatisfy({ $0.frequency < $1.frequency }) else { return false }
        }
        return true
    }
}

public enum TraceError: LocalizedError {
    case invalid, version, full
    public var errorDescription: String? {
        switch self {
        case .invalid: "Die Messkurve enthält keine gültigen oder unvollständige Messdaten."
        case .version: "Die Messkurven-Datei hat eine nicht unterstützte Version."
        case .full: "Die Bibliothek enthält bereits 100 Messkurven."
        }
    }
}

public struct TraceArchive: Codable, Sendable {
    public var schemaVersion = 1
    public var traces: [SavedTrace]
    public init(traces: [SavedTrace] = []) { self.traces = traces }
    public static func load(from url: URL) throws -> Self {
        let data = try Data(contentsOf: url)
        guard data.count <= 50_000_000 else { throw TraceError.invalid }
        let result = try JSONDecoder().decode(Self.self, from: data)
        try result.validate()
        return result
    }
    public func save(to url: URL) throws {
        try validate()
        let data = try JSONEncoder().encode(self)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
    private func validate() throws {
        guard schemaVersion == 1 else { throw TraceError.version }
        guard traces.count <= 100 else { throw TraceError.full }
        guard Set(traces.map(\.id)).count == traces.count, traces.allSatisfy(\.valid) else { throw TraceError.invalid }
    }
}
