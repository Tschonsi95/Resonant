import SwiftUI
import ResonantCore

@MainActor @Observable
final class WorkspaceStore {
    let audio = AudioHub()
    let generator = SignalGenerator()
    let traces = TraceStore()
    private(set) var catalog: WorkspaceCatalog
    var errorMessage: String?
    @ObservationIgnored private var sessions: [UUID: AppModel] = [:]
    private static let key = "resonant.workspace-catalog.v1"
    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(WorkspaceCatalog.self, from: data) {
            catalog = saved
        } else { catalog = WorkspaceCatalog() }
    }
    private func save() {
        do { UserDefaults.standard.set(try JSONEncoder().encode(catalog), forKey: Self.key) }
        catch { errorMessage = error.localizedDescription }
    }
    func addCategory(kind: WorkspaceKind, name: String) {
        do { try catalog.addCategory(kind: kind, name: name); save() }
        catch { errorMessage = error.localizedDescription }
    }
    func renameCategory(id: UUID, name: String) {
        do { try catalog.renameCategory(id: id, name: name); save() }
        catch { errorMessage = error.localizedDescription }
    }
    func addWorkspace(categoryID: UUID, name: String) -> MeasurementWorkspace? {
        do { let item = try catalog.addWorkspace(categoryID: categoryID, name: name); save(); return item }
        catch { errorMessage = error.localizedDescription; return nil }
    }
    func stopAll() {
        generator.stop()
        for session in sessions.values { session.pause() }
    }
    func isRunning(_ id: UUID) -> Bool { sessions[id]?.running == true }
    func update(_ item: MeasurementWorkspace) {
        do { try catalog.update(item); save() }
        catch { errorMessage = error.localizedDescription }
    }
    func model(for id: UUID) -> AppModel? {
        if let session = sessions[id] { return session }
        guard let workspace = catalog.workspaces.first(where: { $0.id == id }),
              let category = catalog.categories.first(where: { $0.id == workspace.categoryID }) else { return nil }
        let session = AppModel(workspace: workspace, kind: category.kind, audio: audio)
        sessions[id] = session; return session
    }
}
