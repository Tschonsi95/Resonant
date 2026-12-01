import SwiftUI
import AppKit

@main
struct ResonantApp: App {
    @State private var store = WorkspaceStore()
    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        if let image = BrandAssets.appIcon { NSApplication.shared.applicationIconImage = image }
    }
    var body: some Scene {
        Window("Resonant", id: "main") {
            WorkspaceShell(store: store)
                .frame(minWidth: 420, minHeight: 420)
                .resonantTheme()
                .onAppear { NSApplication.shared.activate(ignoringOtherApps: true) }
        }.defaultSize(width: 1180, height: 860)
    }
}
