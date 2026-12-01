import Foundation

public enum WorkspaceKind: String, Codable, CaseIterable, Sendable {
    case feedback, system
    public var title: String { self == .feedback ? "Feedback Destroyer" : "Systemtuning" }
}
public struct WorkspaceCategory: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: WorkspaceKind
    public var name: String
    public init(id: UUID = UUID(), kind: WorkspaceKind, name: String) {
        self.id = id; self.kind = kind; self.name = name
    }
}
public struct MeasurementWorkspace: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var categoryID: UUID
    public var name: String
    public var output = ""
    public var position = ""
    public var audioDeviceUID: String?
    public var measurementChannel: Int?
    public var referenceChannel: Int?
    public var plannedDelayMS: Double?
    public var referenceDelayMS: Double?
    public var spectrumUpdatesPerSecond: Int?
    public var spectrogramDepthSeconds: Int?
    public init(id: UUID = UUID(), categoryID: UUID, name: String) {
        self.id = id; self.categoryID = categoryID; self.name = name
    }
    public var route: SignalRoute {
        .init(id: id.uuidString, name: name, detail: output.isEmpty ? "Noch kein Ausspielweg zugeordnet" : output)
    }
}
public enum CatalogError: LocalizedError {
    case invalidName, unknownCategory
    public var errorDescription: String? {
        switch self {
        case .invalidName: "Bitte einen Namen mit 1 bis 80 Zeichen eingeben."
        case .unknownCategory: "Diese Kategorie ist nicht vorhanden."
        }
    }
}
public struct WorkspaceCatalog: Codable, Sendable {
    public private(set) var categories: [WorkspaceCategory]
    public private(set) var workspaces: [MeasurementWorkspace]
    public init() {
        categories = [
            .init(kind: .feedback, name: "Headsets"),
            .init(kind: .feedback, name: "Handmikrofone"),
            .init(kind: .feedback, name: "Lavalier"),
            .init(kind: .system, name: "Main PA"),
            .init(kind: .system, name: "Fills"),
            .init(kind: .system, name: "Delaylines"),
            .init(kind: .system, name: "Monitore")
        ]
        workspaces = []
    }
    public static func cleanName(_ value: String) throws -> String {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 80 else { throw CatalogError.invalidName }
        return value
    }
    @discardableResult public mutating func addCategory(kind: WorkspaceKind, name: String) throws -> WorkspaceCategory {
        let category = WorkspaceCategory(kind: kind, name: try Self.cleanName(name))
        categories.append(category); return category
    }
    public mutating func renameCategory(id: UUID, name: String) throws {
        guard let index = categories.firstIndex(where: { $0.id == id }) else { throw CatalogError.unknownCategory }
        categories[index].name = try Self.cleanName(name)
    }
    @discardableResult public mutating func addWorkspace(categoryID: UUID, name: String) throws -> MeasurementWorkspace {
        guard categories.contains(where: { $0.id == categoryID }) else { throw CatalogError.unknownCategory }
        let workspace = MeasurementWorkspace(categoryID: categoryID, name: try Self.cleanName(name))
        workspaces.append(workspace); return workspace
    }
    public mutating func update(_ workspace: MeasurementWorkspace) throws {
        guard let index = workspaces.firstIndex(where: { $0.id == workspace.id }),
              categories.contains(where: { $0.id == workspace.categoryID }) else { throw CatalogError.unknownCategory }
        var updated = workspace; updated.name = try Self.cleanName(updated.name)
        workspaces[index] = updated
    }
}
