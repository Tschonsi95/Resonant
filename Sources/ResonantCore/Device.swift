import Foundation

public enum DeviceError: LocalizedError {
    case unknownRoute, unsupportedFilter, noFreeBand, stateChanged
    public var errorDescription: String? {
        switch self {
        case .unknownRoute: "Der Signalweg ist nicht verfügbar."
        case .unsupportedFilter: "Der Filter liegt außerhalb der zulässigen Grenzen."
        case .noFreeBand: "Auf diesem Signalweg ist kein Filterplatz mehr frei."
        case .stateChanged: "Der Gerätezustand hat sich geändert. Bitte erneut prüfen."
        }
    }
}

/// Real adapters must read state, check capabilities and return acknowledged device state.
/// Network adapters should implement async I/O without blocking the main actor.
@MainActor public protocol ConsoleDevice: AnyObject {
    var name: String { get }
    var capabilities: DeviceCapabilities { get }
    func filters(on routeID: String) throws -> [EQFilter]
    func apply(_ filter: EQFilter, to routeID: String, expected: [EQFilter]) async throws -> [EQFilter]
    func remove(_ filter: EQFilter, from routeID: String) async throws -> [EQFilter]
}

@MainActor public final class SimulatedConsole: ConsoleDevice {
    public let name = "Simuliertes Pult"
    public let capabilities = DeviceCapabilities.demo
    private var state: [String: [EQFilter]]
    public init(routes: [SignalRoute] = SignalRoute.demo) {
        state = Dictionary(uniqueKeysWithValues: routes.map { ($0.id, []) })
    }
    public func filters(on routeID: String) throws -> [EQFilter] {
        guard let filters = state[routeID] else { throw DeviceError.unknownRoute }
        return filters
    }
    public func apply(_ filter: EQFilter, to routeID: String, expected: [EQFilter]) async throws -> [EQFilter] {
        let current = try filters(on: routeID)
        guard current == expected else { throw DeviceError.stateChanged }
        guard capabilities.accepts(filter), !current.contains(where: { $0.id == filter.id || $0.frequency == filter.frequency }) else { throw DeviceError.unsupportedFilter }
        guard current.count < capabilities.maximumFilters else { throw DeviceError.noFreeBand }
        state[routeID] = current + [filter]
        return state[routeID]!
    }
    public func remove(_ filter: EQFilter, from routeID: String) async throws -> [EQFilter] {
        let current = try filters(on: routeID)
        // Refuse to undo a filter that has been modified by another operator.
        guard current.contains(filter) else { throw DeviceError.stateChanged }
        state[routeID] = current.filter { $0.id != filter.id }
        return state[routeID]!
    }
}
