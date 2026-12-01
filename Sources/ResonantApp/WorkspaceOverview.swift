import SwiftUI
import ResonantCore

struct WorkspaceOverview: View {
    @Bindable var store: WorkspaceStore
    var openWorkspace: (UUID) -> Void
    var openGenerator: () -> Void
    @State private var kind: WorkspaceKind = .feedback
    @State private var editor: EditorRequest?
    private var categories: [WorkspaceCategory] { store.catalog.categories.filter { $0.kind == kind } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Audioanalyse").font(.system(size: 23, weight: .semibold, design: .rounded))
                        Text("Dein Messplatz").font(.caption).foregroundStyle(ResonantPalette.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Spacer()
                    Button { openGenerator() } label: { Image(systemName: "waveform.path") }.help("Signalgenerator öffnen")
                }
                HStack(spacing: 4) {
                    ForEach(WorkspaceKind.allCases, id: \.self) { value in
                        Button { kind = value } label: {
                            Text(value.title).font(.system(size: 13, weight: .medium))
                                .foregroundStyle(ResonantPalette.white)
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                                .background(kind == value ? ResonantPalette.blue : .clear,
                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }.buttonStyle(.plain)
                            .accessibilityValue(kind == value ? "Ausgewählt" : "")
                    }
                }.padding(4)
                    .background(ResonantPalette.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(ResonantPalette.border, lineWidth: 1))
                    .accessibilityElement(children: .contain).accessibilityLabel("Arbeitsbereich")
                Text(kind == .feedback
                     ? "Mikrofontyp wählen, Mikrofone anlegen und auf eigenen Messseiten auf Rückkopplungen prüfen."
                     : "Lautsprecherwege organisieren und auf eigenen Messseiten EQ und Laufzeiten vorbereiten.")
                    .font(.callout).foregroundStyle(ResonantPalette.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(kind == .feedback ? "Mikrofontypen" : "Systemkategorien").font(.title2.bold())
                    Spacer()
                    Button { editor = .init(title: kind == .feedback ? "Mikrofontyp anlegen" : "Kategorie anlegen", action: .category(kind)) } label: {
                        Label("Hinzufügen", systemImage: "plus")
                    }.buttonStyle(BrandPrimaryButtonStyle())
                }
                ForEach(categories) { category in
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text(category.name).font(.headline).foregroundStyle(ResonantPalette.orange).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button { editor = .init(title: "Kategorie umbenennen", name: category.name, action: .renameCategory(category.id)) } label: {
                                Image(systemName: "pencil")
                            }.help("Kategorie umbenennen")
                            Button { editor = .init(title: kind == .feedback ? "Mikrofon anlegen" : "Messseite anlegen", action: .workspace(category.id)) } label: {
                                Label(kind == .feedback ? "Mikrofon" : "Messseite", systemImage: "plus")
                            }.buttonStyle(BrandPrimaryButtonStyle())
                        }
                        let items = store.catalog.workspaces.filter { $0.categoryID == category.id }
                        if items.isEmpty {
                            Text(kind == .feedback ? "Noch keine Mikrofone dieses Typs." : "Noch keine Messseite in dieser Kategorie.")
                                .font(.callout).foregroundStyle(ResonantPalette.secondary)
                        }
                        ForEach(items) { item in
                            HStack {
                                Button { openWorkspace(item.id) } label: {
                                    HStack {
                                        Image(systemName: kind == .feedback ? "mic" : "speaker.wave.2")
                                        Text(item.name).multilineTextAlignment(.leading)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                    }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
                                }.buttonStyle(BrandSecondaryButtonStyle())
                                Button { editor = .init(title: "Messseite umbenennen", name: item.name, action: .renameWorkspace(item.id)) } label: {
                                    Image(systemName: "pencil")
                                }.help("Messseite umbenennen")
                            }
                        }
                    }.brandCard()
                }
                Text("Audioquellen werden direkt von macOS übernommen. Namen und Zuordnungen werden lokal gespeichert; Messungen und Demo-EQs bleiben je Messseite im Arbeitsspeicher.")
                    .font(.caption).foregroundStyle(ResonantPalette.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(22).frame(maxWidth: 1000, alignment: .leading).frame(maxWidth: .infinity)
        }
        .background(ResonantPalette.background)
        .sheet(item: $editor) { request in
            NameEditor(title: request.title, initialName: request.name) { name in
                switch request.action {
                case .category(let kind): store.addCategory(kind: kind, name: name)
                case .renameCategory(let id): store.renameCategory(id: id, name: name)
                case .workspace(let categoryID):
                    if let item = store.addWorkspace(categoryID: categoryID, name: name) { openWorkspace(item.id) }
                case .renameWorkspace(let id):
                    if var item = store.catalog.workspaces.first(where: { $0.id == id }) {
                        item.name = name; store.update(item)
                        if let model = store.model(for: id) { model.workspace.name = name }
                    }
                }
            }
        }
        .alert("Aktion nicht möglich", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }
}

private struct EditorRequest: Identifiable {
    enum Action { case category(WorkspaceKind), renameCategory(UUID), workspace(UUID), renameWorkspace(UUID) }
    let id = UUID()
    var title: String
    var name = ""
    var action: Action
}

struct NameEditor: View {
    let title: String
    let initialName: String
    var save: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.headline)
            TextField("Name", text: $name).textFieldStyle(.roundedBorder).onSubmit { submit() }
            Text("1 bis 80 Zeichen").font(.caption).foregroundStyle(ResonantPalette.secondary)
            HStack {
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Speichern") { submit() }.keyboardShortcut(.defaultAction)
                    .disabled((try? WorkspaceCatalog.cleanName(name)) == nil)
                    .buttonStyle(BrandPrimaryButtonStyle())
            }
        }.padding(24).frame(width: 330).onAppear { name = initialName }.resonantTheme()
    }
    private func submit() {
        guard let clean = try? WorkspaceCatalog.cleanName(name) else { return }
        save(clean); dismiss()
    }
}

struct MeasurementPage: View {
    let store: WorkspaceStore
    @State var model: AppModel
    @State private var renaming = false
    var openGenerator: () -> Void
    var body: some View {
        ContentView(model: model, traces: store.traces)
            .navigationTitle(model.workspace.name)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 8) {
                        ToolbarIconButton(title: "Generator", symbol: "waveform.path", action: openGenerator)
                        ToolbarIconButton(title: "Umbenennen", symbol: "pencil") { renaming = true }
                    }.fixedSize().padding(.horizontal, 4)
                }.resonantSeparateBackgrounds()
            }
            .sheet(isPresented: $renaming) {
                NameEditor(title: "Messseite umbenennen", initialName: model.workspace.name) { model.workspace.name = $0 }
            }
            .onChange(of: model.workspace) { previous, workspace in
                if previous.audioDeviceUID != workspace.audioDeviceUID || previous.measurementChannel != workspace.measurementChannel || previous.referenceChannel != workspace.referenceChannel {
                    model.audioConfigurationChanged()
                }
                store.update(workspace)
            }
    }
}

private struct ToolbarIconButton: View {
    let title: String
    let symbol: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 32, height: 32)
                .background(ResonantPalette.filter.opacity(0.28),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(ResonantPalette.border, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
    }
}
