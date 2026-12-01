import SwiftUI
import ResonantCore

@MainActor @Observable
final class TraceStore {
    private(set) var traces: [SavedTrace] = []
    var visibleIDs: Set<UUID> = []
    var error: String?
    @ObservationIgnored private let url: URL
    @ObservationIgnored private var writable = true
    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.resonant.development", isDirectory: true)
        url = directory.appendingPathComponent("MeasurementCurves.json")
        if FileManager.default.fileExists(atPath: url.path) {
            do { traces = try TraceArchive.load(from: url).traces; visibleIDs = Set(traces.suffix(6).map(\.id)) }
            catch { writable = false; self.error = "Messkurven konnten nicht geladen werden. Die Datei bleibt unverändert: \(error.localizedDescription)" }
        }
    }
    func add(_ trace: SavedTrace) {
        if commit(traces + [trace]) {
            visibleIDs.insert(trace.id)
            let group = traces.filter { $0.mode == trace.mode && $0.purpose == trace.purpose && visibleIDs.contains($0.id) }
            if group.count > 6, let first = group.first(where: { $0.id != trace.id }) { visibleIDs.remove(first.id) }
        }
    }
    func rename(id: UUID, name: String) {
        guard let index = traces.firstIndex(where: { $0.id == id }), let name = try? WorkspaceCatalog.cleanName(name) else { return }
        var updated = traces; updated[index].name = name; _ = commit(updated)
    }
    func toggle(_ id: UUID) {
        if visibleIDs.contains(id) { visibleIDs.remove(id) }
        else if let target = traces.first(where: { $0.id == id }),
                traces.filter({ $0.mode == target.mode && $0.purpose == target.purpose && visibleIDs.contains($0.id) }).count < 6 {
            visibleIDs.insert(id)
        }
        else { error = "Bis zu sechs gespeicherte Kurven gleichzeitig einblenden. Bitte zuerst eine andere ausblenden." }
    }
    private func commit(_ updated: [SavedTrace]) -> Bool {
        guard writable else { error = "Die vorhandene Messkurven-Datei konnte nicht gelesen werden und wird nicht überschrieben."; return false }
        do { try TraceArchive(traces: updated).save(to: url); traces = updated; return true }
        catch { self.error = error.localizedDescription; return false }
    }
    func matching(_ model: AppModel) -> [SavedTrace] {
        traces.filter { $0.purpose == model.kind && $0.mode == (model.isLive ? "live" : "simulation") }
    }
    func visible(_ model: AppModel) -> [SavedTrace] { matching(model).filter { visibleIDs.contains($0.id) } }
}
