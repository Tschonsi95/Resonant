import SwiftUI
import ResonantCore

private enum WorkspacePage: Hashable {
    case overview, generator, measurement(UUID)
}

struct WorkspaceShell: View {
    @Bindable var store: WorkspaceStore
    @State private var page = WorkspacePage.overview
    @State private var sidebarVisible = true
    @State private var compactSidebarVisible = false

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 760
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    if !compact && sidebarVisible {
                        sidebar(compact: false).frame(width: 224)
                        Divider()
                    }
                    detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if compact && compactSidebarVisible {
                    Color.black.opacity(0.45).ignoresSafeArea()
                        .onTapGesture { compactSidebarVisible = false }
                    sidebar(compact: true).frame(width: min(280, geometry.size.width - 32))
                        .background(ResonantPalette.background)
                        .overlay(alignment: .trailing) { Divider() }
                }
            }
            .toolbar {
                if store.generator.running {
                    ToolbarItem(placement: .primaryAction) {
                        Button { store.generator.stop() } label: {
                            Label("Generator stoppen", systemImage: "stop.fill")
                        }.tint(.red).help("Aktive Signalausgabe stoppen")
                    }
                }
                ToolbarItem(placement: .navigation) {
                    Button {
                        if compact { compactSidebarVisible.toggle() }
                        else { sidebarVisible.toggle() }
                    } label: { Label("Seitenleiste", systemImage: "sidebar.left") }
                    .help("Seitenleiste ein- oder ausblenden")
                }
            }
        }
        .navigationTitle(title)
        .onChange(of: store.audio.devices) { _, devices in store.generator.devicesChanged(devices) }
        .onDisappear { store.stopAll() }
    }

    private var title: String {
        switch page {
        case .overview: "Resonant"
        case .generator: "Signalgenerator"
        case .measurement(let id): store.catalog.workspaces.first { $0.id == id }?.name ?? "Messseite"
        }
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .overview:
            WorkspaceOverview(store: store,
                openWorkspace: { select(.measurement($0)) }, openGenerator: { select(.generator) })
        case .generator:
            GeneratorView(hub: store.audio, generator: store.generator)
        case .measurement(let id):
            if let model = store.model(for: id) {
                MeasurementPage(store: store, model: model, openGenerator: { select(.generator) })
                    .id(id)
            } else {
                ContentUnavailableView("Messseite nicht verfügbar", systemImage: "waveform.path")
            }
        }
    }

    private func select(_ destination: WorkspacePage) {
        page = destination
        compactSidebarVisible = false
    }

    private func sidebar(compact: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    BrandLogo(size: 144).blendMode(.screen)
                    Spacer(minLength: 0)
                    if compact {
                        Button { compactSidebarVisible = false } label: { Image(systemName: "xmark") }
                            .help("Seitenleiste schließen")
                    }
                }
                pageButton("Übersicht", icon: "square.grid.2x2", destination: .overview)
                pageButton("Signalgenerator", icon: "waveform.path", destination: .generator)
                Divider()
                ForEach(WorkspaceKind.allCases, id: \.self) { kind in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(kind.title).font(.headline).foregroundStyle(ResonantPalette.orange)
                        ForEach(store.catalog.categories.filter { $0.kind == kind }) { category in
                            let items = store.catalog.workspaces.filter { $0.categoryID == category.id }
                            if !items.isEmpty {
                                Text(category.name).font(.caption).foregroundStyle(ResonantPalette.secondary)
                                    .padding(.top, 4)
                                ForEach(items) { item in
                                    pageButton(item.name, icon: kind == .feedback ? "mic" : "speaker.wave.2",
                                               destination: .measurement(item.id))
                                }
                            }
                        }
                        if !store.catalog.workspaces.contains(where: { item in
                            store.catalog.categories.contains { $0.id == item.categoryID && $0.kind == kind }
                        }) {
                            Text("Messseiten in der Übersicht anlegen.")
                                .font(.caption).foregroundStyle(ResonantPalette.secondary)
                        }
                    }
                }
            }.padding(14)
        }
        .background(ResonantPalette.background)
        .accessibilityElement(children: .contain).accessibilityLabel("Seitenleiste")
    }

    private func active(_ destination: WorkspacePage) -> Bool {
        switch destination {
        case .overview: false
        case .generator: store.generator.running
        case .measurement(let id): store.isRunning(id)
        }
    }

    private func pageButton(_ name: String, icon: String, destination: WorkspacePage) -> some View {
        Button { select(destination) } label: {
            HStack(spacing: 8) {
                Label(name, systemImage: icon)
                Spacer(minLength: 0)
                if active(destination) {
                    Circle().fill(destination == .generator ? Color.red : ResonantPalette.orange)
                        .frame(width: 7, height: 7).accessibilityLabel("Aktiv")
                }
            }
                .font(.system(size: 13, weight: .medium))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 10)
                .background(page == destination ? ResonantPalette.blue : .clear,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(page == destination ? "Ausgewählt" : "")
    }
}
